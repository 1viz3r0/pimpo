//! Adaptive outbox flush engine for the iOS BackgroundTasks sync bridge.
//!
//! `SyncEngine` uses an atomic cancellation flag so the Swift expiration
//! handler (`cancel_flush`) can abort a running flush immediately, including
//! while the engine is waiting in exponential backoff.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Condvar, Mutex};
use std::time::{Duration, Instant};

/// Batch size used on normal, unconstrained connections.
pub const NORMAL_BATCH_SIZE: usize = 25;
/// Batch size used on constrained or offline connections.
pub const CONSTRAINED_BATCH_SIZE: usize = 5;
/// Initial attempts allowed per entry before giving up (1 try + 3 retries).
pub const MAX_ATTEMPTS: u32 = 4;
/// First retry delay; doubles on every subsequent transient failure.
pub const BASE_BACKOFF_MS: u64 = 500;
/// Upper bound for a single backoff wait.
pub const MAX_BACKOFF_MS: u64 = 30_000;

/// Connectivity hint used to choose the adaptive batch size.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NetworkHint {
    Normal,
    Constrained,
}

impl NetworkHint {
    /// 5 entries on constrained networks, 25 otherwise.
    #[inline]
    pub fn batch_size(self) -> usize {
        match self {
            NetworkHint::Normal => NORMAL_BATCH_SIZE,
            NetworkHint::Constrained => CONSTRAINED_BATCH_SIZE,
        }
    }
}

/// Result of a single fetch/send/ack operation.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FlushError {
    /// The OS expired the background task (or `cancel_flush` arrived).
    Cancelled,
    /// Retryable network or server failure.
    Transient,
    /// Non-retryable failure (auth, malformed payload, ...).
    Fatal,
}

/// Outcome of one `flush_batch` pass.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FlushOutcome {
    /// The outbox had nothing to send.
    Empty,
    /// Every queued entry was sent and acknowledged.
    Drained { sent: usize },
    /// A full batch was sent and more entries may remain.
    BatchFull { sent: usize },
    /// The OS cancelled the task; `sent` entries were still acknowledged.
    Cancelled { sent: usize },
    /// An entry failed permanently or exhausted its retries.
    Failed { sent: usize, attempts: u32 },
}

/// Outbox flush engine shared between background task launches.
pub struct SyncEngine {
    cancelled: AtomicBool,
    wake_lock: Mutex<()>,
    wake: Condvar,
}

impl Default for SyncEngine {
    fn default() -> Self {
        Self::new()
    }
}

impl SyncEngine {
    pub fn new() -> Self {
        Self {
            cancelled: AtomicBool::new(false),
            wake_lock: Mutex::new(()),
            wake: Condvar::new(),
        }
    }

    /// Requests immediate cancellation; wakes any thread in backoff.
    pub fn cancel(&self) {
        let _guard = self.wake_lock.lock().unwrap_or_else(|e| e.into_inner());
        self.cancelled.store(true, Ordering::SeqCst);
        self.wake.notify_all();
    }

    /// Clears the cancellation flag before a new background task starts.
    pub fn reset(&self) {
        let _guard = self.wake_lock.lock().unwrap_or_else(|e| e.into_inner());
        self.cancelled.store(false, Ordering::SeqCst);
    }

    #[inline]
    pub fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::SeqCst)
    }

    /// Exponential backoff for retry number `retry` (0-based).
    #[inline]
    pub fn backoff(retry: u32) -> Duration {
        let shift = retry.min(16);
        let millis = BASE_BACKOFF_MS
            .saturating_mul(1u64 << shift)
            .min(MAX_BACKOFF_MS);
        Duration::from_millis(millis)
    }

    /// Waits for `delay` unless cancellation arrives first.
    /// Returns `false` when cancelled.
    fn sleep_or_cancel(&self, delay: Duration) -> bool {
        if delay.is_zero() {
            return !self.is_cancelled();
        }
        let deadline = Instant::now() + delay;
        let mut guard = self.wake_lock.lock().unwrap_or_else(|e| e.into_inner());
        loop {
            if self.cancelled.load(Ordering::SeqCst) {
                return false;
            }
            let now = Instant::now();
            if now >= deadline {
                return true;
            }
            let (next_guard, _) = self
                .wake
                .wait_timeout(guard, deadline - now)
                .unwrap_or_else(|e| e.into_inner());
            guard = next_guard;
        }
    }

    /// Flushes one adaptive batch from the outbox.
    ///
    /// * `fetch(limit)` loads up to `limit` pending entries as raw payloads.
    /// * `send(&payload)` delivers one entry; `Transient` errors retry with
    ///   exponential backoff, `Fatal` errors stop immediately.
    /// * `ack(sent)` removes the first `sent` entries from the local outbox.
    ///
    /// Cancellation is checked before fetching, before every attempt, and
    /// during every backoff wait, so OS expiration aborts immediately.
    pub fn flush_batch<F, S, A>(
        &self,
        hint: NetworkHint,
        fetch: F,
        mut send: S,
        ack: A,
    ) -> FlushOutcome
    where
        F: FnOnce(usize) -> Result<Vec<Vec<u8>>, FlushError>,
        S: FnMut(&[u8]) -> Result<(), FlushError>,
        A: FnOnce(usize) -> Result<(), FlushError>,
    {
        if self.is_cancelled() {
            return FlushOutcome::Cancelled { sent: 0 };
        }

        let batch_size = hint.batch_size();
        let items = match fetch(batch_size) {
            Ok(items) => items,
            Err(FlushError::Cancelled) => return FlushOutcome::Cancelled { sent: 0 },
            Err(_) => return FlushOutcome::Failed { sent: 0, attempts: 1 },
        };
        if items.is_empty() {
            return FlushOutcome::Empty;
        }

        let truncated = items.len() > batch_size;
        let count = items.len().min(batch_size);
        let mut sent = 0usize;
        let mut attempts = 0u32;
        let mut failure: Option<FlushOutcome> = None;

        for item in &items[..count] {
            let mut attempt = 0u32;
            loop {
                if self.is_cancelled() {
                    failure = Some(FlushOutcome::Cancelled { sent });
                    break;
                }
                attempt += 1;
                attempts += 1;
                match send(item) {
                    Ok(()) => {
                        sent += 1;
                        break;
                    }
                    Err(FlushError::Cancelled) => {
                        failure = Some(FlushOutcome::Cancelled { sent });
                        break;
                    }
                    Err(FlushError::Fatal) => {
                        failure = Some(FlushOutcome::Failed { sent, attempts });
                        break;
                    }
                    Err(FlushError::Transient) => {
                        if attempt >= MAX_ATTEMPTS {
                            failure = Some(FlushOutcome::Failed { sent, attempts });
                            break;
                        }
                        if !self.sleep_or_cancel(Self::backoff(attempt - 1)) {
                            failure = Some(FlushOutcome::Cancelled { sent });
                            break;
                        }
                    }
                }
            }
            if failure.is_some() {
                break;
            }
        }

        if sent > 0 {
            if ack(sent).is_err() && failure.is_none() {
                failure = Some(FlushOutcome::Failed { sent, attempts });
            }
        }
        if let Some(outcome) = failure {
            return outcome;
        }
        if truncated || count == batch_size {
            FlushOutcome::BatchFull { sent }
        } else {
            FlushOutcome::Drained { sent }
        }
    }
}
