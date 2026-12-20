package com.pimpo.pimpo

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/** Restarts the Pimpo keep-alive service after device boot. */
class PimpoBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        try {
            val serviceIntent = Intent(context, PimpoKeepAliveService::class.java).apply {
                action = PimpoKeepAliveService.ACTION_START
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(serviceIntent)
            } else {
                context.startService(serviceIntent)
            }
        } catch (_: Exception) {
            // Boot start can be restricted; the app starts the service on launch.
        }
    }
}
