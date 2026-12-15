import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

// -----------------------------------------------------------------------------
// SWAP — 5 tabs, dark Instant Match banner, post and request flows.
// -----------------------------------------------------------------------------

IconData _swapCategoryIcon(SwapCategory category) => switch (category) {
      SwapCategory.tools => Icons.handyman_rounded,
      SwapCategory.rides => Icons.directions_car_rounded,
      SwapCategory.produce => Icons.eco_rounded,
    };

Color _swapCategoryColor(SwapCategory category) => switch (category) {
      SwapCategory.tools => PimpoColors.teal,
      SwapCategory.rides => PimpoColors.sky,
      SwapCategory.produce => PimpoColors.mint,
    };

const List<String> _swapTabLabels = <String>['All', 'Tools', 'Rides', 'Produce', 'Mine'];
const List<IconData> _swapTabIcons = <IconData>[
  Icons.grid_view_rounded,
  Icons.handyman_rounded,
  Icons.directions_car_rounded,
  Icons.eco_rounded,
  Icons.person_rounded,
];

class SwapScreen extends StatelessWidget {
  const SwapScreen({super.key, required this.controller});

  final PimpoController controller;

  Future<void> _openPostSheet(BuildContext context) async {
    final String? posted = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _PostSwapSheet(controller: controller),
    );
    if (posted == null || !context.mounted) return;
    showPimpoToast(context, '“$posted” posted to Swap — queued and relaying.');
  }

  @override
  Widget build(BuildContext context) {
    final List<SwapListing> visible = controller.visibleSwaps();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 36),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 16,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: PimpoColors.mint.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: const Icon(Icons.swap_horiz_rounded, size: 20, color: PimpoColors.mint),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Swap',
                            style: context.pStyle(size: 24, weight: FontWeight.w800, letterSpacing: -0.4),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tools, rides and garden surplus traded peer to peer — no fees, no delivery app.',
                        style: context.pStyle(size: 12.5, color: context.pMuted),
                      ),
                    ],
                  ),
                  GradientButton(
                    label: 'Post Swap',
                    icon: Icons.add_rounded,
                    height: 44,
                    onPressed: () => _openPostSheet(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (int i = 0; i < _swapTabLabels.length; i++)
                    PimpoChoiceChip(
                      label: _swapTabLabels[i],
                      selected: controller.swapTab == i,
                      icon: _swapTabIcons[i],
                      accent: i == 2 ? PimpoColors.sky : PimpoColors.teal,
                      onTap: () => controller.setSwapTab(i),
                      dark: context.pDark,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _InstantMatchBanner(controller: controller),
              if (controller.incomingSwapRequests.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                _IncomingRequestsCard(controller: controller),
              ],
              const SizedBox(height: 18),
              if (visible.isEmpty)
                PimpoEmptyState(
                  title: 'Nothing in this tab yet',
                  message: 'Try another category, or post a swap for neighbours within mesh range.',
                  icon: Icons.swap_horiz_rounded,
                )
              else
                LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final double width = constraints.maxWidth;
                    final int columns = width >= 1020 ? 3 : (width >= 660 ? 2 : 1);
                    const double gap = 14;
                    final double cardWidth = (width - gap * (columns - 1)) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: <Widget>[
                        for (final SwapListing listing in visible)
                          SizedBox(
                            width: cardWidth,
                            child: _SwapListingCard(controller: controller, listing: listing),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InstantMatchBanner extends StatelessWidget {
  const _InstantMatchBanner({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final bool connected = controller.instantMatchConnected;
    final Widget copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: PimpoColors.teal),
            ),
            const SizedBox(width: 7),
            Text(
              'INSTANT MATCH • LIVE',
              style: context.pStyle(
                size: 10,
                weight: FontWeight.w800,
                letterSpacing: 1.0,
                color: PimpoColors.teal,
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Text(
          'Your spare lantern matches Zoya’s cordless drill',
          style: context.pStyle(size: 19, weight: FontWeight.w800, color: Colors.white, letterSpacing: -0.3),
        ),
        const SizedBox(height: 6),
        Text(
          'pimp.bot spotted a two-way fit 0.4 km away across the LoRa relay. Connect directly over the mesh — no phone number needed.',
          style: context.pStyle(size: 12.5, height: 1.45, color: PimpoColors.darkMuted),
        ),
        const SizedBox(height: 13),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            _MatchPill(icon: Icons.handyman_rounded, label: 'Lantern + batteries', accent: PimpoColors.warmCoral),
            _MatchPill(icon: Icons.sync_alt_rounded, label: 'for', accent: PimpoColors.darkMuted),
            _MatchPill(icon: Icons.construction_rounded, label: 'Cordless drill + bits', accent: PimpoColors.teal),
            _MatchPill(icon: Icons.place_rounded, label: '0.4 km • Zoya', accent: PimpoColors.sky),
          ],
        ),
      ],
    );

    final Widget action = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (connected)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: PimpoColors.teal.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.45)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.check_circle_rounded, size: 16, color: PimpoColors.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Direct mesh channel open with Zoya',
                    style: context.pStyle(size: 11.5, weight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ],
            ),
          )
        else
          GradientButton(
            label: 'Connect via Direct Mesh',
            icon: Icons.bolt_rounded,
            height: 46,
            expand: true,
            onPressed: () {
              controller.connectInstantMatch();
              showPimpoToast(context, 'Direct mesh request queued for Zoya — watch the receipt.');
            },
          ),
        if (connected) ...<Widget>[
          const SizedBox(height: 9),
          GradientButton(
            label: 'Open Direct Chat',
            icon: Icons.chat_bubble_rounded,
            height: 42,
            expand: true,
            gradient: LinearGradient(colors: <Color>[PimpoColors.darkCardAlt, PimpoColors.darkCardAlt]),
            foreground: PimpoColors.teal,
            onPressed: () {
              controller.selectCircleThread('direct-zoya');
              controller.selectTab(1);
            },
          ),
        ],
        if (!connected) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            'Uses Wi-Fi Direct / LoRa relay • TTL 5',
            textAlign: TextAlign.center,
            style: context.pStyle(size: 10.5, color: PimpoColors.darkMuted),
          ),
        ],
      ],
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF0B131A), Color(0xFF122633), Color(0xFF11302E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: PimpoColors.darkBorder),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: PimpoColors.midnight.withValues(alpha: 0.18),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          if (constraints.maxWidth >= 760) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(child: copy),
                const SizedBox(width: 22),
                SizedBox(width: 240, child: action),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              copy,
              const SizedBox(height: 15),
              action,
            ],
          );
        },
      ),
    );
  }
}

class _MatchPill extends StatelessWidget {
  const _MatchPill({required this.icon, required this.label, required this.accent});

  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: accent),
          const SizedBox(width: 6),
          Text(label, style: context.pStyle(size: 11, weight: FontWeight.w700, color: const Color(0xFFE6EFF3))),
        ],
      ),
    );
  }
}

class _IncomingRequestsCard extends StatelessWidget {
  const _IncomingRequestsCard({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return PimpoCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.mark_email_unread_rounded, size: 17, color: PimpoColors.warmCoral),
              const SizedBox(width: 8),
              Text(
                'INCOMING SWAP REQUESTS',
                style: context.pStyle(
                  size: 10.5,
                  weight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: context.pAccent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final MapEntry<String, String> entry in controller.incomingSwapRequests.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('• ${entry.value}', style: context.pStyle(size: 12.5, height: 1.4)),
            ),
        ],
      ),
    );
  }
}

class _SwapListingCard extends StatelessWidget {
  const _SwapListingCard({required this.controller, required this.listing});

  final PimpoController controller;
  final SwapListing listing;

  @override
  Widget build(BuildContext context) {
    final Color accent = _swapCategoryColor(listing.category);
    final bool relayed = listing.delivery == DeliveryState.relayed;
    final String? incoming = controller.incomingSwapRequests[listing.id];
    return PimpoCard(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(_swapCategoryIcon(listing.category), size: 13, color: accent),
                    const SizedBox(width: 5),
                    Text(
                      listing.category.label,
                      style: context.pStyle(size: 10.5, weight: FontWeight.w800, color: accent),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Icon(
                listing.mine ? Icons.person_rounded : Icons.place_rounded,
                size: 13,
                color: context.pMuted,
              ),
              const SizedBox(width: 3),
              Text(
                listing.mine ? 'Your listing' : '${listing.distanceKm.toStringAsFixed(1)} km',
                style: context.pStyle(size: 11, weight: FontWeight.w700, color: context.pMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            listing.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(size: 15, weight: FontWeight.w800, height: 1.25),
          ),
          const SizedBox(height: 6),
          Text(
            listing.description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: context.pStyle(size: 12.5, height: 1.45, color: context.pMuted),
          ),
          if (listing.lookingFor.isNotEmpty) ...<Widget>[
            const SizedBox(height: 11),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: context.pField,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.pLine),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(Icons.swap_horiz_rounded, size: 14, color: PimpoColors.mint),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Looking for: ${listing.lookingFor}',
                      style: context.pStyle(size: 11.5, weight: FontWeight.w600, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              AvatarCircle(name: listing.ownerName, size: 26),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      listing.ownerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 11.5, weight: FontWeight.w800),
                    ),
                    Text(
                      '${listing.location} • ${pimpoAgo(listing.createdAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.pStyle(size: 10.5, color: context.pMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: <Widget>[
              Icon(
                relayed ? Icons.check_circle_rounded : Icons.sensors_rounded,
                size: 13,
                color: relayed ? PimpoColors.mint : PimpoColors.amber,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  relayed
                      ? 'Relayed to mesh • ${listing.deliveryHops} hop${listing.deliveryHops == 1 ? '' : 's'}'
                      : 'Queued in DTN • awaiting relay',
                  style: context.pStyle(
                    size: 10.5,
                    weight: FontWeight.w700,
                    color: relayed ? context.pAccent : context.pMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (listing.mine && incoming != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: PimpoColors.warmCoral.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: PimpoColors.warmCoral.withValues(alpha: 0.4)),
              ),
              child: Text(
                'Request received — $incoming',
                style: context.pStyle(size: 11.5, weight: FontWeight.w600, height: 1.4),
              ),
            )
          else if (listing.mine)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: PimpoColors.mint.withValues(alpha: context.pDark ? 0.12 : 0.10),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Text(
                'Visible to peers in range',
                style: context.pStyle(size: 11.5, weight: FontWeight.w700, color: context.pAccent),
              ),
            )
          else if (listing.requestedByMe)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: listing.requestState == DeliveryState.relayed
                    ? PimpoColors.teal.withValues(alpha: context.pDark ? 0.14 : 0.12)
                    : context.pField,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: listing.requestState == DeliveryState.relayed
                      ? PimpoColors.teal.withValues(alpha: 0.45)
                      : context.pLine,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    listing.requestState == DeliveryState.relayed
                        ? Icons.check_circle_rounded
                        : Icons.sensors_rounded,
                    size: 15,
                    color: listing.requestState == DeliveryState.relayed ? PimpoColors.mint : PimpoColors.amber,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      listing.requestState == DeliveryState.relayed
                          ? 'Request relayed • ${listing.requestHops} hops to ${listing.ownerName}'
                          : 'Request queued in DTN • relaying via mesh',
                      style: context.pStyle(size: 11, weight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            )
          else
            GradientButton(
              label: 'Request Swap',
              icon: Icons.swap_horiz_rounded,
              height: 40,
              expand: true,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              onPressed: () async {
                await controller.requestSwap(listing.id);
                if (!context.mounted) return;
                showPimpoToast(context, 'Request queued for ${listing.ownerName} — receipt updates on relay.');
              },
            ),
        ],
      ),
    );
  }
}

class _PostSwapSheet extends StatefulWidget {
  const _PostSwapSheet({required this.controller});

  final PimpoController controller;

  @override
  State<_PostSwapSheet> createState() => _PostSwapSheetState();
}

class _PostSwapSheetState extends State<_PostSwapSheet> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _description = TextEditingController();
  final TextEditingController _lookingFor = TextEditingController();
  final TextEditingController _location = TextEditingController(text: 'Riverside');
  SwapCategory _category = SwapCategory.tools;
  bool _offer = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _lookingFor.dispose();
    _location.dispose();
    super.dispose();
  }

  InputDecoration _decoration(BuildContext context, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: context.pStyle(size: 12.5, color: context.pMuted),
      filled: true,
      fillColor: context.pField,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: context.pLine),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: context.pLine),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: PimpoColors.mint, width: 1.4),
      ),
    );
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Give your swap a clear title first.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final SwapListing? listing = await widget.controller.createSwapListing(
      title: _title.text,
      description: _description.text,
      category: _category,
      offer: _offer,
      lookingFor: _lookingFor.text,
      location: _location.text,
    );
    if (!mounted) return;
    if (listing == null) {
      setState(() {
        _saving = false;
        _error = 'Could not post that listing. Try a shorter title.';
      });
      return;
    }
    Navigator.of(context).pop(listing.title);
  }

  @override
  Widget build(BuildContext context) {
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 14, 14, 14 + MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: PimpoCard(
            radius: 24,
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text('Post a Swap', style: context.pStyle(size: 19, weight: FontWeight.w800)),
                      ),
                      PimpoIconButton(
                        icon: Icons.close_rounded,
                        size: 34,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Listings are signed with your mesh identity and relayed to peers in range.',
                    style: context.pStyle(size: 12, color: context.pMuted),
                  ),
                  const SizedBox(height: 16),
                  PimpoSegmented(
                    labels: const <String>['Tools', 'Rides', 'Produce'],
                    selectedIndex: _category.index,
                    onChanged: (int index) => setState(() => _category = SwapCategory.values[index]),
                    expand: true,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      PimpoChoiceChip(
                        label: 'Offering',
                        icon: Icons.volunteer_activism_rounded,
                        selected: _offer,
                        onTap: () => setState(() => _offer = true),
                        dark: context.pDark,
                      ),
                      PimpoChoiceChip(
                        label: 'Requesting',
                        icon: Icons.pan_tool_alt_rounded,
                        selected: !_offer,
                        accent: PimpoColors.warmCoral,
                        onTap: () => setState(() => _offer = false),
                        dark: context.pDark,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _title,
                    style: context.pStyle(size: 13),
                    decoration: _decoration(context, 'Title — e.g. Spare bicycle pump'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _description,
                    minLines: 2,
                    maxLines: 4,
                    style: context.pStyle(size: 13),
                    decoration: _decoration(context, 'Describe the item, condition or ride details…'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _lookingFor,
                    style: context.pStyle(size: 13),
                    decoration: _decoration(context, 'Looking for (optional) — e.g. fresh produce or batteries'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _location,
                          style: context.pStyle(size: 13),
                          decoration: _decoration(context, 'Pickup area'),
                        ),
                      ),
                    ],
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: context.pStyle(size: 12, weight: FontWeight.w700, color: PimpoColors.coral),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: GradientButton(
                          label: 'Cancel',
                          height: 46,
                          expand: true,
                          gradient: LinearGradient(colors: <Color>[context.pField, context.pField]),
                          foreground: context.pInk,
                          onPressed: _saving ? null : () => Navigator.of(context).pop(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GradientButton(
                          label: _saving ? 'Posting…' : 'Post Swap',
                          icon: Icons.send_rounded,
                          height: 46,
                          expand: true,
                          onPressed: _saving ? null : _submit,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// AGENT — pimp.bot mascot, local briefing, quick chips, chat and approvals.
// -----------------------------------------------------------------------------

const Map<String, IconData> _quickActionIcons = <String, IconData>{
  'Water nearby': Icons.water_drop_rounded,
  'Power status': Icons.bolt_rounded,
  'Find a ride': Icons.directions_car_rounded,
  'Draft a request': Icons.edit_note_rounded,
};

const Map<String, Color> _quickActionAccents = <String, Color>{
  'Water nearby': PimpoColors.sky,
  'Power status': PimpoColors.amber,
  'Find a ride': PimpoColors.coral,
  'Draft a request': PimpoColors.teal,
};

class AgentScreen extends StatefulWidget {
  const AgentScreen({super.key, required this.controller});

  final PimpoController controller;

  @override
  State<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends State<AgentScreen> {
  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _sendFromInput() {
    final String text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    widget.controller.sendAgentMessage(text);
    setState(() {});
  }

  Future<void> _openRelaySettings() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _RelaySettingsSheet(controller: widget.controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PimpoController c = widget.controller;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 1020;
        final Widget chat = _AgentChatCard(
          controller: c,
          input: _input,
          onSend: _sendFromInput,
          onRelaySettings: _openRelaySettings,
          onQuickAction: (String label) {
            c.runAgentQuickAction(label);
            setState(() {});
          },
        );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(wide ? 28 : 14, 22, wide ? 28 : 14, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _AgentMascotHeader(controller: c),
                  const SizedBox(height: 16),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(child: chat),
                        const SizedBox(width: 18),
                        SizedBox(width: 326, child: _AgentSidebar(controller: c)),
                      ],
                    )
                  else ...<Widget>[
                    chat,
                    const SizedBox(height: 14),
                    _AgentSidebar(controller: c),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AgentMascotHeader extends StatelessWidget {
  const _AgentMascotHeader({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF0B131A), Color(0xFF122633)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: PimpoColors.darkBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          PimpoBot(size: 78),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      'pimp.bot',
                      style: context.pStyle(size: 22, weight: FontWeight.w800, color: Colors.white, letterSpacing: -0.3),
                    ),
                    PimpoBadge(
                      label: 'OFFLINE AGENT',
                      color: PimpoColors.teal,
                      icon: Icons.lock_rounded,
                      fontSize: 9,
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  'Your on-device mesh concierge. Reads local packets, briefs you, drafts messages — and never sends without your approval.',
                  style: context.pStyle(size: 12.5, height: 1.45, color: PimpoColors.darkMuted),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: <Widget>[
                    _HeaderFact(icon: Icons.cloud_off_rounded, label: 'Zero cloud'),
                    _HeaderFact(icon: Icons.fingerprint_rounded, label: 'On-device rules'),
                    _HeaderFact(icon: Icons.edit_note_rounded, label: '${controller.agentDrafts.length} draft${controller.agentDrafts.length == 1 ? '' : 's'} tracked'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderFact extends StatelessWidget {
  const _HeaderFact({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 14, color: PimpoColors.teal),
        const SizedBox(width: 5),
        Text(label, style: context.pStyle(size: 11, weight: FontWeight.w700, color: const Color(0xFFD3E1E8))),
      ],
    );
  }
}

class _AgentChatCard extends StatelessWidget {
  const _AgentChatCard({
    required this.controller,
    required this.input,
    required this.onSend,
    required this.onRelaySettings,
    required this.onQuickAction,
  });

  final PimpoController controller;
  final TextEditingController input;
  final VoidCallback onSend;
  final VoidCallback onRelaySettings;
  final ValueChanged<String> onQuickAction;

  @override
  Widget build(BuildContext context) {
    final List<AgentMessage> messages = controller.agentMessages;
    final int extra = controller.agentThinking ? 1 : 0;
    return Container(
      decoration: BoxDecoration(
        color: context.pCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.pLine),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 13, 14, 10),
            child: Row(
              children: <Widget>[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: PimpoColors.teal.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.smart_toy_rounded, size: 16, color: PimpoColors.mint),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Local chat', style: context.pStyle(size: 13.5, weight: FontWeight.w800)),
                      const SizedBox(height: 1),
                      Text(
                        'Answers come from your Pulse, Circles, Swap and mesh state.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.pStyle(size: 11, color: context.pMuted),
                      ),
                    ],
                  ),
                ),
                PimpoBadge(
                  label: 'no upload',
                  color: PimpoColors.mint,
                  icon: Icons.lock_rounded,
                  fontSize: 9.5,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Wrap(
              spacing: 7,
              runSpacing: 7,
              children: <Widget>[
                for (final String label in kAgentQuickActions)
                  PimpoChoiceChip(
                    label: label,
                    selected: false,
                    icon: _quickActionIcons[label],
                    accent: _quickActionAccents[label] ?? PimpoColors.teal,
                    onTap: () => onQuickAction(label),
                    dark: context.pDark,
                  ),
                PimpoChoiceChip(
                  label: 'Relay settings',
                  selected: false,
                  icon: Icons.tune_rounded,
                  accent: PimpoColors.mint,
                  onTap: onRelaySettings,
                  dark: context.pDark,
                ),
              ],
            ),
          ),
          Container(height: 1, color: context.pLine),
          SizedBox(
            height: 430,
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              itemCount: messages.length + extra,
              itemBuilder: (BuildContext context, int index) {
                if (controller.agentThinking && index == 0) {
                  return const _AgentThinkingRow();
                }
                final int msgIndex = messages.length - 1 - (index - extra);
                final AgentMessage message = messages[msgIndex];
                return _AgentMessageTile(controller: controller, message: message);
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            decoration: BoxDecoration(
              color: context.pDark ? const Color(0xFF0F1A23) : const Color(0xFFF9FCFC),
              border: Border(top: BorderSide(color: context.pLine)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: input,
                    minLines: 1,
                    maxLines: 3,
                    style: context.pStyle(size: 13),
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSend(),
                    decoration: InputDecoration(
                      hintText: 'Ask pimp.bot — or “I need a ride to Sector 9 at 6 PM”…',
                      hintStyle: context.pStyle(size: 12.5, color: context.pMuted),
                      isDense: true,
                      filled: true,
                      fillColor: context.pField,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: context.pLine),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: context.pLine),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: PimpoColors.mint, width: 1.4),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GradientButton(
                  label: 'Ask',
                  icon: Icons.send_rounded,
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onPressed: onSend,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AgentThinkingRow extends StatelessWidget {
  const _AgentThinkingRow();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: PimpoColors.teal.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.smart_toy_rounded, size: 17, color: PimpoColors.mint),
          ),
          const SizedBox(width: 9),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(
              color: context.pField,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(5),
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
              border: Border.all(color: context.pLine),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: PimpoColors.mint),
                ),
                const SizedBox(width: 9),
                Text(
                  'pimp.bot is reading the local mesh…',
                  style: context.pStyle(size: 12, weight: FontWeight.w600, color: context.pMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AgentMessageTile extends StatelessWidget {
  const _AgentMessageTile({required this.controller, required this.message});

  final PimpoController controller;
  final AgentMessage message;

  @override
  Widget build(BuildContext context) {
    if (message.isUser) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
                decoration: const BoxDecoration(
                  gradient: PimpoColors.tealGradient,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(16),
                    topRight: Radius.circular(5),
                    bottomLeft: Radius.circular(16),
                    bottomRight: Radius.circular(16),
                  ),
                ),
                child: Text(
                  message.text,
                  style: context.pStyle(size: 13, height: 1.42, weight: FontWeight.w600, color: PimpoColors.ink),
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'You • ${pimpoClock(message.time)}',
              style: context.pStyle(size: 10.5, color: context.pMuted),
            ),
          ],
        ),
      );
    }
    final AgentDraft? draft = message.draftId == null ? null : controller.draftById(message.draftId!);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: PimpoColors.teal.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.smart_toy_rounded, size: 17, color: PimpoColors.mint),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'pimp.bot • ${pimpoClock(message.time)}',
                  style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: context.pMuted),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
                  decoration: BoxDecoration(
                    color: context.pField,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(5),
                      topRight: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                      bottomRight: Radius.circular(16),
                    ),
                    border: Border.all(color: context.pLine),
                  ),
                  child: Text(
                    message.text,
                    style: context.pStyle(size: 13, height: 1.48),
                  ),
                ),
                if (draft != null) ...<Widget>[
                  const SizedBox(height: 8),
                  _AgentDraftCard(controller: controller, draft: draft),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AgentDraftCard extends StatelessWidget {
  const _AgentDraftCard({required this.controller, required this.draft});

  final PimpoController controller;
  final AgentDraft draft;

  @override
  Widget build(BuildContext context) {
    if (draft.status == AgentDraftStatus.sent) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: PimpoColors.mint.withValues(alpha: context.pDark ? 0.14 : 0.10),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: PimpoColors.mint.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.check_circle_rounded, size: 15, color: PimpoColors.mint),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'APPROVED & SENT • ${draft.channel}',
                    style: context.pStyle(
                      size: 10,
                      weight: FontWeight.w800,
                      letterSpacing: 0.7,
                      color: context.pAccent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(draft.text, style: context.pStyle(size: 12.5, height: 1.45)),
            const SizedBox(height: 6),
            Text(
              draft.messageId == null
                  ? 'Relaying over mesh • receipt tracked in Circles'
                  : 'Relayed via Circles • tap the Direct or Rooms tab to follow replies',
              style: context.pStyle(size: 10.5, weight: FontWeight.w600, color: context.pMuted),
            ),
          ],
        ),
      );
    }
    if (draft.status == AgentDraftStatus.dismissed) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: context.pField,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: context.pLine),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.block_rounded, size: 15, color: context.pMuted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Draft dismissed — nothing left this device.',
                style: context.pStyle(size: 11.5, weight: FontWeight.w600, color: context.pMuted),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            PimpoColors.teal.withValues(alpha: context.pDark ? 0.15 : 0.13),
            PimpoColors.mint.withValues(alpha: 0.05),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PimpoColors.teal.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.edit_note_rounded, size: 17, color: PimpoColors.mint),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'DRAFT • ${draft.channel.toUpperCase()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.pStyle(
                    size: 10.5,
                    weight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: context.pAccent,
                  ),
                ),
              ),
              PimpoBadge(
                label: 'Awaiting approval',
                color: PimpoColors.amber,
                icon: Icons.lock_rounded,
                fontSize: 9,
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(draft.text, style: context.pStyle(size: 13, height: 1.48)),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: GradientButton(
                  label: 'Tap to Approve & Send',
                  icon: Icons.send_rounded,
                  height: 42,
                  expand: true,
                  fontSize: 12.5,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  onPressed: () {
                    controller.approveAgentDraft(draft.id);
                    showPimpoToast(context, 'Approved — sending to ${draft.channel} over the mesh.');
                  },
                ),
              ),
              const SizedBox(width: 8),
              PimpoIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Dismiss draft',
                size: 42,
                onTap: () {
                  controller.dismissAgentDraft(draft.id);
                  showPimpoToast(context, 'Draft dismissed — nothing was sent.');
                },
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: <Widget>[
              const Icon(Icons.lock_rounded, size: 11, color: PimpoColors.mint),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  'Nothing leaves this device until you approve it.',
                  style: context.pStyle(size: 10.5, color: context.pMuted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AgentSidebar extends StatelessWidget {
  const _AgentSidebar({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        PimpoCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: PimpoColors.teal.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.auto_awesome_rounded, size: 16, color: PimpoColors.mint),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text("Today's local briefing", style: context.pStyle(size: 13.5, weight: FontWeight.w800)),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              const _BriefItem(
                icon: Icons.water_drop_rounded,
                color: PimpoColors.sky,
                title: 'Water',
                detail: 'Tanker at Riverside Market until 6 PM. Spare jerrycans at Community Hall.',
              ),
              const _BriefItem(
                icon: Icons.bolt_rounded,
                color: PimpoColors.amber,
                title: 'Power',
                detail: 'Charging desk opens 4 PM with 12 sockets. Sector 2 & 3 supply restored.',
              ),
              const _BriefItem(
                icon: Icons.directions_car_rounded,
                color: PimpoColors.coral,
                title: 'Rides',
                detail: 'Seats to Sector 9 at 5:30 PM from the clock tower and 6:00 PM from Swap.',
              ),
              const _BriefItem(
                icon: Icons.shield_rounded,
                color: PimpoColors.mint,
                title: 'Safety',
                detail: 'All quiet on Market Lane. Night patrol walks Mill Road at 7 PM.',
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: context.pField,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.sensors_rounded, size: 15, color: PimpoColors.mint),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '${controller.activeNodeCount} peers • ${controller.rangeLabel} range • ${controller.queuedDtnCount} DTN queued',
                        style: context.pStyle(size: 10.5, weight: FontWeight.w700, color: context.pMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PimpoCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(Icons.rule_rounded, size: 17, color: PimpoColors.mint),
                  const SizedBox(width: 7),
                  Text('How pimp.bot works', style: context.pStyle(size: 13.5, weight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 11),
              const _RuleLine(text: 'Runs fully on this device — zero cloud calls.'),
              const _RuleLine(text: 'Reads local feed, swaps, Circles and mesh peers.'),
              const _RuleLine(text: 'Drafts stay pending until Tap to Approve & Send.'),
              const _RuleLine(text: 'SOS and relay switches are always in your hands.'),
              const SizedBox(height: 4),
              GradientButton(
                label: 'Open relay settings',
                icon: Icons.tune_rounded,
                height: 40,
                expand: true,
                fontSize: 12.5,
                gradient: LinearGradient(colors: <Color>[context.pField, context.pField]),
                foreground: context.pInk,
                onPressed: () async {
                  await showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (BuildContext sheetContext) => _RelaySettingsSheet(controller: controller),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BriefItem extends StatelessWidget {
  const _BriefItem({required this.icon, required this.color, required this.title, required this.detail});

  final IconData icon;
  final Color color;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: context.pStyle(size: 12, weight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(detail, style: context.pStyle(size: 11.5, height: 1.4, color: context.pMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RuleLine extends StatelessWidget {
  const _RuleLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.check_circle_rounded, size: 13, color: PimpoColors.mint),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(text, style: context.pStyle(size: 11.5, height: 1.4, color: context.pMuted)),
          ),
        ],
      ),
    );
  }
}

class _RelaySettingsSheet extends StatelessWidget {
  const _RelaySettingsSheet({required this.controller});

  final PimpoController controller;

  @override
  Widget build(BuildContext context) {
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 14, 14, 14 + MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: PimpoCard(
            radius: 24,
            padding: const EdgeInsets.all(20),
            child: ListenableBuilder(
              listenable: controller,
              builder: (BuildContext context, Widget? _) {
                return SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text('Relay settings', style: context.pStyle(size: 19, weight: FontWeight.w800)),
                                const SizedBox(height: 3),
                                Text(
                                  'Choose which radios carry packets and whether this node relays for neighbours.',
                                  style: context.pStyle(size: 12, color: context.pMuted, height: 1.4),
                                ),
                              ],
                            ),
                          ),
                          PimpoIconButton(
                            icon: Icons.close_rounded,
                            size: 34,
                            onTap: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _RelayToggleRow(
                        icon: Icons.sync_alt_rounded,
                        title: 'Relay Mode',
                        subtitle: 'Auto-forward neighbours’ packets. SOS always overrides and floods at priority.',
                        value: controller.relayMode,
                        onChanged: (bool v) => controller.relayMode = v,
                      ),
                      _RelayToggleRow(
                        icon: Icons.bluetooth_rounded,
                        title: 'BLE / Nearby',
                        subtitle: 'Bluetooth Low Energy + Wi-Fi Direct via Nearby Connections (Strategy.P2P_CLUSTER).',
                        value: controller.bleEnabled,
                        onChanged: (bool v) => controller.bleEnabled = v,
                      ),
                      _RelayToggleRow(
                        icon: Icons.wifi_rounded,
                        title: 'Wi-Fi + LAN bridge',
                        subtitle: 'UDP broadcast :45454 discovery and TCP :45455 relay for laptop ↔ phone mesh.',
                        value: controller.wifiEnabled,
                        onChanged: (bool v) => controller.wifiEnabled = v,
                      ),
                      _RelayToggleRow(
                        icon: Icons.cell_tower_rounded,
                        title: 'LoRa IN865',
                        subtitle: 'Long-range low-bandwidth relay via the hilltop gateway (up to 8.2 km).',
                        value: controller.loraEnabled,
                        onChanged: (bool v) => controller.loraEnabled = v,
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.pField,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: context.pLine),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                const Icon(Icons.sensors_rounded, size: 15, color: PimpoColors.mint),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    controller.engineTransportLabel,
                                    style: context.pStyle(size: 11.5, weight: FontWeight.w700),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${controller.activeNodeCount} peers in range • ${controller.rangeLabel} • ${controller.queuedDtnCount} packet(s) in DTN store • ${controller.seenPacketCount} packet ids deduplicated.',
                              style: context.pStyle(size: 11, height: 1.4, color: context.pMuted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      GradientButton(
                        label: 'Done',
                        icon: Icons.check_rounded,
                        height: 46,
                        expand: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _RelayToggleRow extends StatelessWidget {
  const _RelayToggleRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: value ? PimpoColors.teal.withValues(alpha: context.pDark ? 0.10 : 0.08) : context.pField,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: value ? PimpoColors.teal.withValues(alpha: 0.4) : context.pLine,
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: value ? PimpoColors.teal.withValues(alpha: 0.18) : context.pCard,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 17, color: value ? PimpoColors.mint : context.pMuted),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: context.pStyle(size: 12.5, weight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(subtitle, style: context.pStyle(size: 11, height: 1.38, color: context.pMuted)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          PimpoToggle(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
