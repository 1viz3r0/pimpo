import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'auth_screens.dart' show pimpoFieldDecoration;

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String get _myHandle {
    final PimpoController c = widget.controller;
    return c.handle;
  }

  String c_handleFallback(PimpoController c) {
    final String name = c.displayName.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    return name.isEmpty ? 'user' : name;
  }

  Future<void> _scanQr() async {
    if (!Platform.isAndroid) {
      showPimpoToast(context, 'QR scanning is available on Android. Use Search by @handle instead.', coral: true);
      return;
    }
    final String? raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const _QrScanPage()),
    );
    if (!mounted || raw == null) return;
    final String handle = _handleFromQr(raw);
    if (handle.isEmpty) {
      showPimpoToast(context, 'That QR code is not a Pimpo profile.', coral: true);
      return;
    }
    UserProfile? found;
    for (final UserProfile p in widget.controller.approvedProfiles) {
      if (p.handle.toLowerCase() == handle) {
        found = p;
        break;
      }
    }
    if (found == null) {
      showPimpoToast(context, 'No approved user found for @$handle.', coral: true);
      return;
    }
    await _showUserCard(found);
  }

  String _handleFromQr(String raw) {
    String value = raw.trim();
    if (value.toLowerCase().startsWith('pimpo:')) {
      value = value.substring(6);
    }
    value = value.trim().toLowerCase();
    while (value.startsWith('@')) {
      value = value.substring(1);
    }
    return value.replaceAll(RegExp(r'[^a-z0-9_.]'), '');
  }

  Future<void> _showUserCard(UserProfile profile) async {
    final PimpoController c = widget.controller;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        return ListenableBuilder(
          listenable: c,
          builder: (BuildContext context, Widget? _) {
            final bool friend = c.isFriend(profile.id);
            final bool outgoing = c.hasPendingOutgoingTo(profile.id);
            final bool incoming = c.hasPendingIncomingFrom(profile.id);
            return Container(
              padding: EdgeInsets.fromLTRB(18, 14, 18, 22 + MediaQuery.of(context).padding.bottom),
              decoration: BoxDecoration(
                color: context.pCard,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.all(color: context.pLine),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.pLine,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: <Widget>[
                      AvatarCircle(
                        name: profile.displayName,
                        size: 52,
                        imageBase64: profile.avatarBase64,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              profile.displayName,
                              style: context.pStyle(size: 17, weight: FontWeight.w800),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '@${profile.handle}',
                              style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pAccent),
                            ),
                          ],
                        ),
                      ),
                      if (profile.isAdmin) const PimpoBadge(label: 'Admin', color: PimpoColors.amber),
                    ],
                  ),
                  if (profile.bio.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(profile.bio, style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.45)),
                  ],
                  if (profile.area.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Icon(Icons.place_rounded, size: 14, color: context.pMuted),
                        const SizedBox(width: 4),
                        Text(profile.area, style: context.pStyle(size: 11.5, color: context.pMuted)),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (friend)
                    GradientButton(
                      label: 'Message',
                      icon: Icons.chat_bubble_rounded,
                      height: 44,
                      expand: true,
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        c.openDirectWithProfile(profile);
                        c.selectTab(1);
                      },
                    )
                  else if (incoming)
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: GradientButton(
                            label: 'Accept',
                            icon: Icons.check_rounded,
                            height: 44,
                            expand: true,
                            onPressed: () async {
                              for (final FriendRequest r in c.incomingRequests) {
                                if (r.fromUserId == profile.id) {
                                  await c.respondToFriendRequest(r.id, true);
                                  break;
                                }
                              }
                              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                              if (mounted) showPimpoToast(context, 'You are now friends with ${profile.displayName}.');
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: GradientButton(
                            label: 'Reject',
                            icon: Icons.close_rounded,
                            height: 44,
                            expand: true,
                            gradient: PimpoColors.coralGradient,
                            foreground: Colors.white,
                            onPressed: () async {
                              for (final FriendRequest r in c.incomingRequests) {
                                if (r.fromUserId == profile.id) {
                                  await c.respondToFriendRequest(r.id, false);
                                  break;
                                }
                              }
                              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                              if (mounted) showPimpoToast(context, 'Request rejected.');
                            },
                          ),
                        ),
                      ],
                    )
                  else if (outgoing)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      decoration: BoxDecoration(
                        color: PimpoColors.amber.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: PimpoColors.amber.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          const Icon(Icons.hourglass_top_rounded, size: 17, color: PimpoColors.amber),
                          const SizedBox(width: 8),
                          Text(
                            'Friend request sent • waiting for reply',
                            style: context.pStyle(size: 12, weight: FontWeight.w700),
                          ),
                        ],
                      ),
                    )
                  else
                    GradientButton(
                      label: 'Send Friend Request',
                      icon: Icons.person_add_alt_1_rounded,
                      height: 44,
                      expand: true,
                      onPressed: () async {
                        final bool sent = await c.sendFriendRequest(profile.id);
                        if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                        if (!mounted) return;
                        showPimpoToast(
                          context,
                          sent ? 'Friend request sent to ${profile.displayName}.' : 'Could not send request.',
                          coral: !sent,
                        );
                      },
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    final List<UserProfile> results = c.searchApprovedProfiles(_query);
    final List<FriendRequest> incoming = c.incomingRequests;
    final List<FriendRequest> outgoing = c.outgoingRequests;
    final List<UserProfile> friends = c.friends;
    final String handle = _myHandle.isEmpty ? c_handleFallback(c) : _myHandle;
    final String qrUrl = 'https://api.qrserver.com/v1/create-qr-code/?size=220x220&data=${Uri.encodeComponent('pimpo:$handle')}';
    return RefreshIndicator(
      color: PimpoColors.teal,
      onRefresh: c.refresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 22, 14, 36),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Discover',
                            style: context.pStyle(size: 22, weight: FontWeight.w800, letterSpacing: -0.4),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Find people by @handle, scan their QR, or accept friend requests.',
                            style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                PimpoCard(
                  radius: 20,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: _search,
                              onChanged: (String value) => setState(() => _query = value),
                              style: context.pStyle(size: 13.5),
                              decoration: pimpoFieldDecoration(
                                context,
                                'Search @handle or name',
                                suffixIcon: _search.text.isEmpty
                                    ? null
                                    : PimpoIconButton(
                                        icon: Icons.close_rounded,
                                        size: 30,
                                        background: Colors.transparent,
                                        borderColor: Colors.transparent,
                                        color: context.pMuted,
                                        onTap: () {
                                          _search.clear();
                                          setState(() => _query = '');
                                        },
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 9),
                          GradientButton(
                            label: Platform.isAndroid ? 'Scan QR' : 'QR (Android)',
                            icon: Icons.qr_code_scanner_rounded,
                            height: 44,
                            fontSize: 11.5,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            onPressed: _scanQr,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_query.trim().isNotEmpty) ...<Widget>[
                        Text(
                          '${results.length} result${results.length == 1 ? '' : 's'}',
                          style: context.pStyle(size: 11.5, weight: FontWeight.w700, color: context.pMuted),
                        ),
                        const SizedBox(height: 8),
                        if (results.isEmpty)
                          Text(
                            'No approved users match “${_query.trim()}”.',
                            style: context.pStyle(size: 12.5, color: context.pMuted),
                          )
                        else
                          for (final UserProfile profile in results.take(20)) ...<Widget>[
                            _UserRow(
                              profile: profile,
                              controller: c,
                              onTap: () => _showUserCard(profile),
                            ),
                            const SizedBox(height: 8),
                          ],
                      ] else
                        Row(
                          children: <Widget>[
                            Icon(Icons.public_rounded, size: 15, color: context.pMuted),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${c.approvedProfiles.length} approved neighbour${c.approvedProfiles.length == 1 ? '' : 's'} on Pimpo. Search or scan to connect.',
                                style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.35),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                PimpoCard(
                  radius: 20,
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 118,
                          height: 118,
                          color: Colors.white,
                          padding: const EdgeInsets.all(6),
                          child: Image.network(
                            qrUrl,
                            fit: BoxFit.contain,
                            errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
                              return Center(
                                child: Text(
                                  'pimpo:$handle',
                                  textAlign: TextAlign.center,
                                  style: context.pStyle(
                                    size: 11,
                                    weight: FontWeight.w800,
                                    color: PimpoColors.midnight,
                                  ),
                                ),
                              );
                            },
                            loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? progress) {
                              if (progress == null) return child;
                              return const Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: PimpoColors.mint),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: PimpoColors.teal.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: const Icon(Icons.qr_code_2_rounded, size: 18, color: PimpoColors.mint),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'My QR Code',
                                    style: context.pStyle(size: 15, weight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '@$handle',
                              style: context.pStyle(size: 13, weight: FontWeight.w800, color: context.pAccent),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Encodes pimpo:@$handle. Let a neighbour scan it to find you instantly.',
                              style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                PimpoCard(
                  radius: 20,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(Icons.mark_email_unread_rounded, size: 18, color: PimpoColors.coral),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Requests',
                              style: context.pStyle(size: 15, weight: FontWeight.w800),
                            ),
                          ),
                          if (incoming.isNotEmpty)
                            PimpoBadge(
                              label: '${incoming.length} new',
                              color: PimpoColors.coral,
                              filled: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (incoming.isEmpty && outgoing.isEmpty)
                        Text(
                          'No pending requests. Send a friend request from search, QR or Radar.',
                          style: context.pStyle(size: 12.5, color: context.pMuted, height: 1.4),
                        ),
                      for (final FriendRequest req in incoming) ...<Widget>[
                        _RequestRow(
                          request: req,
                          controller: c,
                          incoming: true,
                          onTapProfile: () {
                            final UserProfile? p = c.profiles[req.fromUserId];
                            if (p != null) _showUserCard(p);
                          },
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (outgoing.isNotEmpty) ...<Widget>[
                        if (incoming.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            'Sent',
                            style: context.pStyle(size: 11, weight: FontWeight.w800, color: context.pMuted),
                          ),
                          const SizedBox(height: 6),
                        ],
                        for (final FriendRequest req in outgoing) ...<Widget>[
                          _RequestRow(
                            request: req,
                            controller: c,
                            incoming: false,
                            onTapProfile: () {
                              final UserProfile? p = c.profiles[req.toUserId];
                              if (p != null) _showUserCard(p);
                            },
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ],
                  ),
                ),
                if (friends.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 14),
                  PimpoCard(
                    radius: 20,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const Icon(Icons.people_alt_rounded, size: 18, color: PimpoColors.mint),
                            const SizedBox(width: 8),
                            Text(
                              'Friends • ${friends.length}',
                              style: context.pStyle(size: 15, weight: FontWeight.w800),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        for (final UserProfile friend in friends) ...<Widget>[
                          _UserRow(
                            profile: friend,
                            controller: c,
                            onTap: () => _showUserCard(friend),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UserRow extends StatelessWidget {
  const _UserRow({required this.profile, required this.controller, required this.onTap});

  final UserProfile profile;
  final PimpoController controller;
  final VoidCallback onTap;

  String get _relationship {
    if (controller.isFriend(profile.id)) return 'Friend';
    if (controller.hasPendingOutgoingTo(profile.id)) return 'Request sent';
    if (controller.hasPendingIncomingFrom(profile.id)) return 'Wants to connect';
    return 'Tap to connect';
  }

  @override
  Widget build(BuildContext context) {
    final Color tone = controller.isFriend(profile.id)
        ? PimpoColors.mint
        : (controller.hasPendingIncomingFrom(profile.id) ? PimpoColors.coral : context.pMuted);
    return PimpoCard(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      color: context.pField,
      onTap: onTap,
      child: Row(
        children: <Widget>[
          AvatarCircle(name: profile.displayName, size: 38, imageBase64: profile.avatarBase64),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  profile.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 13, weight: FontWeight.w800),
                ),
                const SizedBox(height: 1),
                Text(
                  '@${profile.handle}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 11.5, weight: FontWeight.w700, color: context.pAccent),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _relationship,
            style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: tone),
          ),
        ],
      ),
    );
  }
}

class _RequestRow extends StatelessWidget {
  const _RequestRow({
    required this.request,
    required this.controller,
    required this.incoming,
    required this.onTapProfile,
  });

  final FriendRequest request;
  final PimpoController controller;
  final bool incoming;
  final VoidCallback onTapProfile;

  @override
  Widget build(BuildContext context) {
    final String peerId = incoming ? request.fromUserId : request.toUserId;
    final UserProfile? profile = controller.profiles[peerId];
    final String name = profile?.displayName ?? 'Neighbour';
    final String handle = profile?.handle ?? '';
    return PimpoCard(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      color: context.pField,
      child: Row(
        children: <Widget>[
          GestureDetector(
            onTap: onTapProfile,
            child: AvatarCircle(name: name, size: 38, imageBase64: profile?.avatarBase64 ?? ''),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTapProfile,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.pStyle(size: 13, weight: FontWeight.w800),
                  ),
                  if (handle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 1),
                    Text(
                      '@$handle',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 11.5, weight: FontWeight.w700, color: context.pAccent),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (incoming) ...<Widget>[
            GradientButton(
              label: 'Accept',
              icon: Icons.check_rounded,
              height: 32,
              fontSize: 10.5,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              radius: 10,
              onPressed: () async {
                await controller.respondToFriendRequest(request.id, true);
                if (!context.mounted) return;
                showPimpoToast(context, 'You are now friends with $name.');
              },
            ),
            const SizedBox(width: 6),
            GradientButton(
              label: 'Reject',
              icon: Icons.close_rounded,
              height: 32,
              fontSize: 10.5,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              radius: 10,
              gradient: PimpoColors.coralGradient,
              foreground: Colors.white,
              onPressed: () async {
                await controller.respondToFriendRequest(request.id, false);
                if (!context.mounted) return;
                showPimpoToast(context, 'Request rejected.');
              },
            ),
          ] else
            const PimpoBadge(label: 'Pending', color: PimpoColors.amber),
        ],
      ),
    );
  }
}

class _QrScanPage extends StatefulWidget {
  const _QrScanPage();

  @override
  State<_QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<_QrScanPage> {
  final MobileScannerController _scanner = MobileScannerController();
  bool _handled = false;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final Barcode barcode in capture.barcodes) {
      final String raw = barcode.rawValue?.trim() ?? '';
      if (raw.isEmpty) continue;
      _handled = true;
      Navigator.of(context).pop(raw);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PimpoColors.midnight,
      appBar: AppBar(
        backgroundColor: PimpoColors.midnight,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text('Scan Pimpo QR', style: context.pStyle(size: 16, weight: FontWeight.w800, color: Colors.white)),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          MobileScanner(controller: _scanner, onDetect: _onDetect),
          Center(
            child: Container(
              width: 230,
              height: 230,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: PimpoColors.teal, width: 3),
                boxShadow: <BoxShadow>[
                  BoxShadow(color: PimpoColors.teal.withValues(alpha: 0.35), blurRadius: 24),
                ],
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 40,
            child: Text(
              'Point your camera at a neighbour’s Pimpo QR code.',
              textAlign: TextAlign.center,
              style: context.pStyle(size: 13, weight: FontWeight.w700, color: Colors.white, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
