import 'package:flutter/material.dart';

import '../../common/formatter/id_formatter.dart';
import '../../common/widgets/ruang_brand.dart';

/// A small, UI-only description of a device shown in the Ruang desktop home.
///
/// Keeping this type free of FFI and model dependencies lets the desktop shell
/// render the same way while discovery or service state is still loading.
class RuangDesktopPeer {
  const RuangDesktopPeer({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.online = false,
    this.favorite = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final bool online;
  final bool favorite;
}

/// The cohesive Ruang 2.0 desktop home shell.
///
/// The widget intentionally receives display data and actions instead of
/// reaching into the Rust bridge. `DesktopHomePage` can therefore adapt its
/// existing models without making the visual shell depend on protocol code.
class RuangDesktopHome extends StatelessWidget {
  const RuangDesktopHome({
    super.key,
    required this.controller,
    required this.onConnect,
    this.focusNode,
    this.peers = const [],
    this.onPeerSelected,
    this.onRefreshPeers,
    this.onSettings,
    this.onCopyLocalId,
    this.onCopyPassword,
    this.onStartService,
    this.recentContent,
    this.localId = '',
    this.oneTimePassword = '',
    this.serviceLabel = 'Ready',
    this.serviceReady = true,
    this.buildLabel = '',
    this.appName = 'Control center',
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onConnect;
  final List<RuangDesktopPeer> peers;
  final ValueChanged<RuangDesktopPeer>? onPeerSelected;
  final VoidCallback? onRefreshPeers;
  final VoidCallback? onSettings;
  final VoidCallback? onCopyLocalId;
  final VoidCallback? onCopyPassword;
  final VoidCallback? onStartService;
  final Widget? recentContent;
  final String localId;
  final String oneTimePassword;
  final String serviceLabel;
  final bool serviceReady;
  final String buildLabel;
  final String appName;

  static const _ink = Color(0xff102e32);
  static const _muted = Color(0xff58706d);
  static const _canvas = Color(0xfff1f7f5);
  static const _surface = Colors.white;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final ink = dark ? Colors.white : _ink;
    final canvas = dark ? const Color(0xff08191d) : _canvas;
    final surface = dark ? const Color(0xff142a2e) : _surface;
    final muted = dark ? const Color(0xffa8c0bc) : _muted;

    return ColoredBox(
      key: const ValueKey('ruang-desktop-home'),
      color: canvas,
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 960;
              final inset = constraints.maxWidth < 720 ? 20.0 : 34.0;
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(inset, 20, inset, 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1380),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Header(
                        appName: appName,
                        buildLabel: buildLabel,
                        serviceLabel: serviceLabel,
                        serviceReady: serviceReady,
                        ink: ink,
                        muted: muted,
                        onSettings: onSettings,
                      ),
                      const SizedBox(height: 28),
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 410,
                              child: _ConnectCard(
                                controller: controller,
                                focusNode: focusNode,
                                onConnect: onConnect,
                                localId: localId,
                                oneTimePassword: oneTimePassword,
                                serviceReady: serviceReady,
                                onCopyLocalId: onCopyLocalId,
                                onCopyPassword: onCopyPassword,
                                onStartService: onStartService,
                                ink: ink,
                                muted: muted,
                                surface: surface,
                              ),
                            ),
                            const SizedBox(width: 28),
                            Expanded(
                              child: recentContent == null
                                  ? _RecentCard(
                                      peers: peers,
                                      onPeerSelected: onPeerSelected,
                                      onRefresh: onRefreshPeers,
                                      content: recentContent,
                                      ink: ink,
                                      muted: muted,
                                      surface: surface,
                                    )
                                  : _RecentWorkspaceCard(
                                      content: recentContent!,
                                      ink: ink,
                                      surface: surface,
                                    ),
                            ),
                          ],
                        )
                      else ...[
                        _ConnectCard(
                          controller: controller,
                          focusNode: focusNode,
                          onConnect: onConnect,
                          localId: localId,
                          oneTimePassword: oneTimePassword,
                          serviceReady: serviceReady,
                          onCopyLocalId: onCopyLocalId,
                          onCopyPassword: onCopyPassword,
                          onStartService: onStartService,
                          ink: ink,
                          muted: muted,
                          surface: surface,
                        ),
                        const SizedBox(height: 22),
                        recentContent == null
                            ? _RecentCard(
                                peers: peers,
                                onPeerSelected: onPeerSelected,
                                onRefresh: onRefreshPeers,
                                content: recentContent,
                                ink: ink,
                                muted: muted,
                                surface: surface,
                              )
                            : _RecentWorkspaceCard(
                                content: recentContent!,
                                ink: ink,
                                surface: surface,
                              ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.appName,
    required this.buildLabel,
    required this.serviceLabel,
    required this.serviceReady,
    required this.ink,
    required this.muted,
    required this.onSettings,
  });

  final String appName;
  final String buildLabel;
  final String serviceLabel;
  final bool serviceReady;
  final Color ink;
  final Color muted;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const RuangBrand(compact: true),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                appName,
                key: const ValueKey('ruang-desktop-title'),
                style: TextStyle(
                  color: ink,
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.5,
                ),
              ),
              if (buildLabel.isNotEmpty)
                Text(buildLabel, style: TextStyle(color: muted, fontSize: 12)),
            ],
          ),
        ),
        _StatusPill(
          label: serviceLabel,
          ready: serviceReady,
          muted: muted,
        ),
        const SizedBox(width: 10),
        IconButton(
          key: const ValueKey('ruang-desktop-settings'),
          tooltip: 'Settings',
          onPressed: onSettings,
          icon: Icon(Icons.tune_rounded, color: ink),
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(
      {required this.label, required this.ready, required this.muted});

  final String label;
  final bool ready;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final color = ready ? const Color(0xff16866f) : const Color(0xffbb6e28);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: color.withOpacity(.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(label,
              style: TextStyle(
                  color: muted, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _ConnectCard extends StatelessWidget {
  const _ConnectCard({
    required this.controller,
    required this.focusNode,
    required this.onConnect,
    required this.localId,
    required this.oneTimePassword,
    required this.serviceReady,
    required this.onCopyLocalId,
    required this.onCopyPassword,
    required this.onStartService,
    required this.ink,
    required this.muted,
    required this.surface,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onConnect;
  final String localId;
  final String oneTimePassword;
  final bool serviceReady;
  final VoidCallback? onCopyLocalId;
  final VoidCallback? onCopyPassword;
  final VoidCallback? onStartService;
  final Color ink;
  final Color muted;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    return _CardSurface(
      color: surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Connect to a PC',
              style: TextStyle(
                  color: ink, fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text('Enter a device ID or IP address to start a secure session.',
              style: TextStyle(color: muted, height: 1.35)),
          const SizedBox(height: 20),
          TextField(
            key: const ValueKey('ruang-desktop-connect-field'),
            controller: controller,
            focusNode: focusNode,
            autofocus: false,
            textInputAction: TextInputAction.go,
            keyboardType: TextInputType.visiblePassword,
            autocorrect: false,
            enableSuggestions: false,
            inputFormatters: [IDTextInputFormatter()],
            onSubmitted: (value) {
              final id = trimID(value);
              if (id.isNotEmpty) onConnect(id);
            },
            decoration: InputDecoration(
              hintText: 'ID or IP address',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (_, value, __) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Clear',
                        onPressed: controller.clear,
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
              filled: true,
              fillColor: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xff0d2226)
                  : const Color(0xfff1f7f5),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 17),
            ),
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (_, value, __) => FilledButton.icon(
              key: const ValueKey('ruang-desktop-connect'),
              onPressed: value.text.trim().isEmpty
                  ? null
                  : () => onConnect(trimID(value.text)),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text('Connect'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: ruangTeal,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ),
          if (localId.isNotEmpty || oneTimePassword.isNotEmpty) ...[
            const SizedBox(height: 24),
            Divider(color: muted.withOpacity(.18)),
            const SizedBox(height: 12),
            Text('This PC',
                style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (localId.isNotEmpty)
              _InfoRow(
                label: 'Your ID',
                value: localId,
                icon: Icons.badge_outlined,
                muted: muted,
                onCopy: onCopyLocalId,
              ),
            if (oneTimePassword.isNotEmpty)
              _InfoRow(
                label: 'One-time password',
                value: oneTimePassword,
                icon: Icons.key_rounded,
                muted: muted,
                onCopy: onCopyPassword,
              ),
            if (!serviceReady && onStartService != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: onStartService,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Start service'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.muted,
    required this.onCopy,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color muted;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: muted),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: muted, fontSize: 11)),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        if (onCopy != null)
          IconButton(
            tooltip: 'Copy',
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded, size: 17),
          ),
      ],
    );
  }
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({
    required this.peers,
    required this.onPeerSelected,
    required this.onRefresh,
    required this.content,
    required this.ink,
    required this.muted,
    required this.surface,
  });

  final List<RuangDesktopPeer> peers;
  final ValueChanged<RuangDesktopPeer>? onPeerSelected;
  final VoidCallback? onRefresh;
  final Widget? content;
  final Color ink;
  final Color muted;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    return _CardSurface(
      color: surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Recent devices',
                    style: TextStyle(
                        color: ink, fontSize: 22, fontWeight: FontWeight.w700)),
              ),
              if (onRefresh != null)
                IconButton(
                  key: const ValueKey('ruang-desktop-refresh'),
                  tooltip: 'Refresh devices',
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            peers.isEmpty
                ? 'Your saved devices will appear here.'
                : '${peers.length} saved device${peers.length == 1 ? '' : 's'}',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 18),
          if (content != null)
            SizedBox(
              key: const ValueKey('ruang-desktop-recent-content'),
              height: 460,
              child: content,
            )
          else if (peers.isEmpty)
            _EmptyRecent(muted: muted)
          else
            ...peers.map(
              (peer) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _PeerTile(
                  peer: peer,
                  onTap: onPeerSelected == null
                      ? null
                      : () => onPeerSelected!(peer),
                  ink: ink,
                  muted: muted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RecentWorkspaceCard extends StatelessWidget {
  const _RecentWorkspaceCard({
    required this.content,
    required this.ink,
    required this.surface,
  });

  final Widget content;
  final Color ink;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    return _CardSurface(
      color: surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Your devices',
              style: TextStyle(
                  color: ink, fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('Recent sessions and saved devices',
              style: TextStyle(color: ink.withOpacity(.62))),
          const SizedBox(height: 16),
          SizedBox(
            key: const ValueKey('ruang-desktop-recent-content'),
            height: 470,
            child: content,
          ),
        ],
      ),
    );
  }
}

class _PeerTile extends StatelessWidget {
  const _PeerTile(
      {required this.peer,
      required this.onTap,
      required this.ink,
      required this.muted});

  final RuangDesktopPeer peer;
  final VoidCallback? onTap;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final status = peer.online ? const Color(0xff16866f) : muted;
    return Semantics(
      button: onTap != null,
      label: '${peer.title}, ${peer.online ? 'online' : 'offline'}',
      child: InkWell(
        key: ValueKey('ruang-desktop-peer-${peer.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: status.withOpacity(.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: status.withOpacity(.16)),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  color: status.withOpacity(.12),
                ),
                child: Icon(
                  peer.favorite ? Icons.star_rounded : Icons.computer_rounded,
                  color: status,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(peer.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(color: ink, fontWeight: FontWeight.w700)),
                    if (peer.subtitle.isNotEmpty)
                      Text(peer.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: muted, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Icon(Icons.circle, size: 9, color: status),
                  const SizedBox(height: 5),
                  Icon(Icons.arrow_forward_rounded, size: 18, color: muted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyRecent extends StatelessWidget {
  const _EmptyRecent({required this.muted});

  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('ruang-desktop-empty-recent'),
      padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
      decoration: BoxDecoration(
        color: muted.withOpacity(.045),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: muted.withOpacity(.14)),
      ),
      child: Column(
        children: [
          Icon(Icons.devices_other_rounded, size: 38, color: muted),
          const SizedBox(height: 10),
          Text('No recent devices',
              style: TextStyle(color: muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('Connect once and it will stay here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: muted, fontSize: 12)),
        ],
      ),
    );
  }
}

class _CardSurface extends StatelessWidget {
  const _CardSurface({required this.child, required this.color});

  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: ruangTeal.withOpacity(.13)),
        boxShadow: const [
          BoxShadow(
              color: Color(0x120b2a2b), blurRadius: 28, offset: Offset(0, 12)),
        ],
      ),
      child: child,
    );
  }
}
