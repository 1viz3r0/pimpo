import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'auth_screens.dart' show pimpoFieldDecoration;

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  UserProfile _profileForContact(Contact contact) {
    return widget.controller.profiles[contact.userId] ??
        UserProfile(id: contact.userId, handle: contact.handle, displayName: contact.displayName);
  }

  Future<void> _openNicknameDialog(Contact contact) async {
    final TextEditingController field = TextEditingController(text: contact.nickname);
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: context.pCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Nickname', style: context.pStyle(size: 17, weight: FontWeight.w800)),
        content: TextField(
          controller: field,
          autofocus: true,
          style: context.pStyle(size: 13.5),
          decoration: pimpoFieldDecoration(context, 'Private name for this contact'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('Cancel', style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(field.text),
            child: Text('Save', style: context.pStyle(size: 12.5, weight: FontWeight.w800, color: context.pAccent)),
          ),
        ],
      ),
    );
    field.dispose();
    if (result == null || !mounted) return;
    await widget.controller.setContactNickname(contact.userId, result);
    if (!mounted) return;
    showPimpoToast(context, result.trim().isEmpty ? 'Nickname cleared.' : 'Nickname saved.');
  }

  Future<void> _confirmReport(Contact contact) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: context.pCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Report ${contact.displayName}?', style: context.pStyle(size: 17, weight: FontWeight.w800)),
        content: Text(
          'This contact will be blocked on this device and marked as reported.',
          style: context.pStyle(size: 13, color: context.pMuted, height: 1.45),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Cancel', style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Report & Block', style: context.pStyle(size: 12.5, weight: FontWeight.w800, color: PimpoColors.coral)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.controller.reportContact(contact.userId);
    if (!mounted) return;
    showPimpoToast(context, '${contact.displayName} reported and blocked.', coral: true);
  }

  Future<void> _confirmRemove(Contact contact) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: context.pCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Remove contact?', style: context.pStyle(size: 17, weight: FontWeight.w800)),
        content: Text(
          '${contact.displayName} will be removed from your private contacts on this device.',
          style: context.pStyle(size: 13, color: context.pMuted, height: 1.45),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Cancel', style: context.pStyle(size: 12.5, weight: FontWeight.w700, color: context.pMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Remove', style: context.pStyle(size: 12.5, weight: FontWeight.w800, color: PimpoColors.coral)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.controller.removeContact(contact.userId);
    if (!mounted) return;
    showPimpoToast(context, 'Contact removed.');
  }

  void _message(UserProfile profile) {
    final Contact? contact = widget.controller.contactFor(profile.id);
    if (contact?.blocked == true) {
      showPimpoToast(context, 'Unblock ${contact!.label} before messaging.', coral: true);
      return;
    }
    widget.controller.openDirectWithProfile(profile);
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    final List<UserProfile> results = c.searchApprovedProfiles(_query);
    final List<Contact> contactList = c.contacts.values.toList()
      ..sort((Contact a, Contact b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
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
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: PimpoColors.sky.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(Icons.people_alt_rounded, size: 19, color: PimpoColors.sky),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('Contacts', style: context.pStyle(size: 24, weight: FontWeight.w800, letterSpacing: -0.4)),
                          const SizedBox(height: 2),
                          Text(
                            'Find approved people by @handle. Your contacts stay private on this device.',
                            style: context.pStyle(size: 12.5, color: context.pMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                PimpoCard(
                  padding: const EdgeInsets.all(14),
                  child: TextField(
                    controller: _search,
                    style: context.pStyle(size: 13.5),
                    textInputAction: TextInputAction.search,
                    onChanged: (String value) => setState(() => _query = value),
                    decoration: pimpoFieldDecoration(
                      context,
                      'Search approved users by @handle or name',
                      prefixText: '@',
                      suffixIcon: _query.isEmpty
                          ? null
                          : PimpoIconButton(
                              icon: Icons.close_rounded,
                              size: 30,
                              color: context.pMuted,
                              background: Colors.transparent,
                              borderColor: Colors.transparent,
                              onTap: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                            ),
                    ),
                  ),
                ),
                if (_query.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  Text('Search results', style: context.pStyle(size: 13, weight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  if (results.isEmpty)
                    PimpoCard(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'No approved users match “@${_query.trim().replaceFirst(RegExp(r'^@+'), '')}”.',
                        style: context.pStyle(size: 12.5, color: context.pMuted),
                      ),
                    )
                  else
                    for (final UserProfile profile in results) ...<Widget>[
                      _SearchResultTile(
                        controller: c,
                        profile: profile,
                        onAdd: () async {
                          await c.addContact(profile);
                          if (!context.mounted) return;
                          showPimpoToast(context, '${profile.displayName} added to contacts.');
                        },
                        onMessage: () => _message(profile),
                      ),
                      const SizedBox(height: 8),
                    ],
                ],
                const SizedBox(height: 20),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'My Contacts',
                        style: context.pStyle(size: 15, weight: FontWeight.w800),
                      ),
                    ),
                    PimpoBadge(
                      label: '${contactList.length}',
                      color: PimpoColors.mint,
                      icon: Icons.lock_rounded,
                      fontSize: 10,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (contactList.isEmpty)
                  const PimpoEmptyState(
                    title: 'No contacts yet',
                    message: 'Search for an approved user by @handle above and tap Add Contact.',
                    icon: Icons.people_alt_rounded,
                  )
                else
                  for (final Contact contact in contactList) ...<Widget>[
                    _ContactTile(
                      controller: c,
                      contact: contact,
                      profile: _profileForContact(contact),
                      onMessage: () => _message(_profileForContact(contact)),
                      onNickname: () => _openNicknameDialog(contact),
                      onBlock: () async {
                        final bool next = !contact.blocked;
                        await c.setContactBlocked(contact.userId, next);
                        if (!context.mounted) return;
                        showPimpoToast(context, next ? '${contact.label} blocked.' : '${contact.label} unblocked.');
                      },
                      onReport: () => _confirmReport(contact),
                      onRemove: () => _confirmRemove(contact),
                    ),
                    const SizedBox(height: 9),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchResultTile extends StatelessWidget {
  const _SearchResultTile({
    required this.controller,
    required this.profile,
    required this.onAdd,
    required this.onMessage,
  });

  final PimpoController controller;
  final UserProfile profile;
  final VoidCallback onAdd;
  final VoidCallback onMessage;

  @override
  Widget build(BuildContext context) {
    final Contact? contact = controller.contactFor(profile.id);
    final bool added = contact != null;
    return PimpoCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: <Widget>[
          AvatarCircle(
            name: profile.displayName,
            size: 44,
            imageUrl: profile.avatarUrl,
            cacheKey: profile.id,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  profile.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 13.5, weight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  '@${profile.handle}${profile.area.isEmpty ? '' : ' • ${profile.area}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(size: 11.5, weight: FontWeight.w600, color: context.pAccent),
                ),
                if (profile.bio.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    profile.bio.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.pStyle(size: 11.5, color: context.pMuted, height: 1.35),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!added)
            GradientButton(
              label: 'Add Contact',
              icon: Icons.person_add_alt_1_rounded,
              height: 38,
              fontSize: 11.5,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              onPressed: onAdd,
            )
          else
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const PimpoBadge(label: 'Added', color: PimpoColors.mint, icon: Icons.check_rounded, fontSize: 9.5),
                const SizedBox(height: 5),
                _MiniAction(label: 'Message', icon: Icons.chat_bubble_rounded, color: PimpoColors.mint, onTap: onMessage),
              ],
            ),
        ],
      ),
    );
  }
}

class _ContactTile extends StatelessWidget {
  const _ContactTile({
    required this.controller,
    required this.contact,
    required this.profile,
    required this.onMessage,
    required this.onNickname,
    required this.onBlock,
    required this.onReport,
    required this.onRemove,
  });

  final PimpoController controller;
  final Contact contact;
  final UserProfile profile;
  final VoidCallback onMessage;
  final VoidCallback onNickname;
  final VoidCallback onBlock;
  final VoidCallback onReport;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final String label = contact.label;
    final bool hasNickname = contact.nickname.trim().isNotEmpty;
    return PimpoCard(
      padding: const EdgeInsets.all(13),
      borderColor: contact.blocked ? PimpoColors.coral.withValues(alpha: 0.4) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              AvatarCircle(
                name: profile.displayName,
                size: 46,
                imageUrl: profile.avatarUrl,
                cacheKey: profile.id,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.pStyle(size: 14, weight: FontWeight.w800),
                          ),
                        ),
                        if (contact.blocked) ...<Widget>[
                          const SizedBox(width: 6),
                          const PimpoBadge(label: 'Blocked', color: PimpoColors.coral, fontSize: 9),
                        ],
                        if (contact.reported) ...<Widget>[
                          const SizedBox(width: 5),
                          const PimpoBadge(label: 'Reported', color: PimpoColors.amber, fontSize: 9),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasNickname ? '${profile.displayName} • @${profile.handle}' : '@${profile.handle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 11.5, weight: FontWeight.w600, color: context.pAccent),
                    ),
                    if (profile.statusText.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        profile.statusText.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 11.5, color: context.pMuted),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: <Widget>[
              _MiniAction(
                label: 'DM',
                icon: Icons.chat_bubble_rounded,
                color: contact.blocked ? context.pMuted : PimpoColors.mint,
                onTap: onMessage,
              ),
              _MiniAction(
                label: contact.nickname.trim().isEmpty ? 'Nickname' : 'Edit Nickname',
                icon: Icons.edit_rounded,
                color: PimpoColors.sky,
                onTap: onNickname,
              ),
              _MiniAction(
                label: contact.blocked ? 'Unblock' : 'Block',
                icon: contact.blocked ? Icons.lock_open_rounded : Icons.block_rounded,
                color: PimpoColors.amber,
                onTap: onBlock,
              ),
              _MiniAction(
                label: 'Report',
                icon: Icons.flag_rounded,
                color: PimpoColors.coral,
                onTap: onReport,
              ),
              _MiniAction(
                label: 'Remove',
                icon: Icons.delete_outline_rounded,
                color: context.pMuted,
                onTap: onRemove,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: context.pDark ? 0.16 : 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.28)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: context.pStyle(
                  size: 10.5,
                  weight: FontWeight.w800,
                  color: context.pDark ? Color.lerp(color, Colors.white, 0.25) : Color.lerp(color, PimpoColors.ink, 0.32),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
