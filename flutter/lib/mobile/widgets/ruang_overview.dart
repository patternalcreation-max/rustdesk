part of 'ruang_navigation.dart';

const _ink = Color(0xff10121a);
const _surface = Color(0xff222633);
const _violet = Color(0xffb9b5ff);
const _muted = Color(0xffc2c6d6);

class RuangOverview extends StatelessWidget {
  const RuangOverview({
    super.key,
    required this.navigation,
    this.loadApps,
    this.activateApp,
    this.fitAvailable = false,
    this.onLayout,
    this.onAltTab,
  });

  final RuangNavigation navigation;
  final Future<List<RuangApp>> Function()? loadApps;
  final bool fitAvailable;
  final Future<int?> Function(String token, {int? display})? activateApp;
  final VoidCallback? onLayout, onAltTab;

  @override
  Widget build(BuildContext context) {
    final nav = navigation;
    return ListenableBuilder(
      listenable: nav,
      builder: (context, _) {
        if (!nav.blocked) {
          final edge = nav._edge;
          if (!nav._mapHint && edge == null) return const SizedBox.shrink();
          return IgnorePointer(
            child: SafeArea(
                child: Align(
              alignment: const Alignment(0, -.8),
              child: _pill(edge == null
                  ? dockLabel(
                      'Release for monitors', 'Lepas untuk melihat monitor')
                  : dockLabel('Release for monitor ${edge + 1}',
                      'Lepas ke monitor ${edge + 1}')),
            )),
          );
        }
        final apps = nav._panel == _Panel.apps;
        final peek = nav._peek;
        void back() => apps ? nav.openMap() : nav.close();
        return Material(
          color: _ink,
          child: Focus(
            autofocus: true,
            onKeyEvent: (_, event) {
              if (event.logicalKey != LogicalKeyboardKey.escape) {
                return KeyEventResult.ignored;
              }
              if (event is KeyDownEvent) back();
              return KeyEventResult.handled;
            },
            child: SafeArea(
              child: Stack(fit: StackFit.expand, children: [
                if (nav.pending)
                  _waiting()
                else if (nav._panel != _Panel.desktop)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      Row(children: [
                        IconButton(
                          tooltip: dockLabel('Back', 'Kembali'),
                          color: Colors.white,
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: back,
                        ),
                        Expanded(
                            child: Text(
                          apps ? dockLabel('Apps', 'Aplikasi') : 'Monitor',
                          style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              color: Colors.white),
                          overflow: TextOverflow.ellipsis,
                        )),
                        if (!apps)
                          _action(Icons.apps_rounded,
                              dockLabel('Apps', 'Aplikasi'), nav.openApps),
                        if (apps && fitAvailable && onLayout != null)
                          IconButton(
                            tooltip: dockLabel('Window size', 'Ukuran jendela'),
                            color: _violet,
                            icon: const Icon(Icons.fit_screen_rounded),
                            onPressed: () => _exit(onLayout!),
                          ),
                        if (apps)
                          IconButton(
                            tooltip: dockLabel('Close', 'Tutup'),
                            onPressed: nav.close,
                            color: Colors.white,
                            icon: const Icon(Icons.close),
                          ),
                      ]),
                      Expanded(
                        child: apps
                            ? _RuangWindowShelf(overview: this)
                            : _MonitorMap(
                                navigation: nav, canListApps: loadApps != null),
                      ),
                      if (!apps)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [
                            _action(Icons.fit_screen_outlined,
                                dockLabel('Fit', 'Pas'), nav.fit),
                            _action(Icons.fullscreen_rounded,
                                dockLabel('Fill', 'Isi'), nav.fill),
                            _action(Icons.refresh, 'Reset', nav.reset),
                            if (onLayout != null)
                              _action(
                                  Icons.vertical_split_outlined,
                                  dockLabel('Layout', 'Tata letak'),
                                  () => _exit(onLayout!)),
                            if (loadApps == null && onAltTab != null)
                              _action(Icons.tab_rounded, 'Alt+Tab',
                                  () => _exit(onAltTab!)),
                          ]),
                        ),
                    ]),
                  ),
                if (peek != null)
                  AbsorbPointer(
                      child: ColoredBox(
                          color: _ink,
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: _MonitorTile(
                                navigation: nav, index: peek, peek: true),
                          ))),
              ]),
            ),
          ),
        );
      },
    );
  }

  void _exit(VoidCallback action) {
    navigation.close();
    action();
  }

  Widget _waiting() {
    final nav = navigation;
    final index = nav._target! + 1;
    final back = nav._screens.containsKey(nav._active)
        ? nav._active
        : nav._screens.keys.first;
    return Center(
        child: SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const CircularProgressIndicator(color: _violet),
        const SizedBox(height: 20),
        _pill(dockLabel('Opening monitor $index…', 'Membuka monitor $index…')),
        if (nav._delayed)
          Wrap(alignment: WrapAlignment.center, children: [
            _action(Icons.more_time, dockLabel('Wait', 'Tunggu'), nav._wait),
            _action(Icons.arrow_back, dockLabel('Go back', 'Kembali'),
                () => nav.switchTo(back)),
          ]),
      ]),
    ));
  }
}

Widget _action(IconData icon, String label, VoidCallback onTap) =>
    TextButton.icon(
      style: TextButton.styleFrom(
          minimumSize: const Size(44, 48), foregroundColor: _violet),
      icon: Icon(icon, size: 21),
      label: Text(label),
      onPressed: onTap,
    );

Widget _pill(String label) => Material(
      color: _surface,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 18),
        child: Text(label,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 16)),
      ),
    );

class _MonitorMap extends StatefulWidget {
  const _MonitorMap({required this.navigation, required this.canListApps});

  final RuangNavigation navigation;
  final bool canListApps;

  @override
  State<_MonitorMap> createState() => _MonitorMapState();
}

class _MonitorMapState extends State<_MonitorMap> {
  double _scale = 1;
  Offset? _center;

  @override
  Widget build(BuildContext context) {
    final nav = widget.navigation;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: LayoutBuilder(builder: (context, constraints) {
        final screens = nav._visibleScreens;
        if (constraints.biggest.isEmpty || screens.isEmpty) {
          return const SizedBox.shrink();
        }
        final map = RuangDisplayMap(screens, constraints.biggest);
        return RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            RuangTrackpadRecognizer:
                GestureRecognizerFactoryWithHandlers<RuangTrackpadRecognizer>(
                    RuangTrackpadRecognizer.new, (g) {
              g
                ..allowed = ((_) => nav._peek == null)
                ..rightClick = (_, __) {}
                ..scroll = (_) {}
                ..onTransformStart = (_) {
                  _scale = 1;
                  _center = null;
                }
                ..transform = (factor, center, delta) {
                  _scale *= factor;
                  _center ??= center - delta;
                }
                ..onTransformEnd = (cancelled) {
                  if (cancelled || !mounted || _center == null) return;
                  if (_scale <= .88 && widget.canListApps) nav.openApps();
                  if (_scale >= 1.12) {
                    final index = map.mapPoint(_center!);
                    if (index != null) nav.switchTo(index);
                  }
                };
            }),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final index = map.mapPoint(details.localPosition);
              if (index != null) nav.switchTo(index);
            },
            onLongPressStart: (details) {
              final index = map.mapPoint(details.localPosition);
              if (index != null) nav.peek(index);
            },
            onLongPressEnd: (_) => nav.endPeek(),
            onLongPressCancel: nav.endPeek,
            child: Stack(fit: StackFit.expand, children: [
              for (final index in screens.keys)
                Positioned.fromRect(
                  rect: map.card(index),
                  child: Semantics(
                    button: true,
                    selected: nav._active == index,
                    label: 'Monitor ${index + 1}',
                    onTap: () => nav.switchTo(index),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: _MonitorTile(navigation: nav, index: index),
                    ),
                  ),
                ),
            ]),
          ),
        );
      }),
    );
  }
}

class _MonitorTile extends StatelessWidget {
  const _MonitorTile(
      {required this.navigation, required this.index, this.peek = false});
  final RuangNavigation navigation;
  final int index;
  final bool peek;

  @override
  Widget build(BuildContext context) {
    final rect = navigation._screens[index]!;
    final active = index == navigation._active;
    final preview =
        navigation._previewAllowed ? navigation._previews[index] : null;
    final time = preview == null
        ? null
        : TimeOfDay.fromDateTime(preview.taken).format(context);
    final detail = time != null
        ? dockLabel('Snapshot · $time', 'Cuplikan · $time')
        : active
            ? dockLabel('Current monitor', 'Monitor aktif')
            : dockLabel('Not viewed yet', 'Belum dilihat');
    return Center(
        child: AspectRatio(
      aspectRatio: rect.width / rect.height,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: active ? const Color(0xff353352) : _surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: active ? _violet : const Color(0xff515666), width: 2),
        ),
        child: Stack(fit: StackFit.expand, children: [
          if (preview != null)
            RawImage(image: preview.image, fit: BoxFit.contain),
          if (preview != null) const ColoredBox(color: Color(0x44000000)),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Align(
              alignment: peek ? Alignment.bottomCenter : Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (preview == null)
                    Icon(
                        active
                            ? Icons.check_circle_rounded
                            : Icons.desktop_windows_outlined,
                        color: active ? _violet : _muted,
                        size: 36),
                  _pill('Monitor ${index + 1}'),
                  const SizedBox(height: 6),
                  if (preview == null)
                    Text('${rect.width.toInt()} × ${rect.height.toInt()}',
                        style: const TextStyle(color: _muted, fontSize: 14)),
                  _pill(detail),
                ]),
              ),
            ),
          ),
        ]),
      ),
    ));
  }
}

class _RuangWindowShelf extends StatefulWidget {
  const _RuangWindowShelf({required this.overview});
  final RuangOverview overview;

  @override
  State<_RuangWindowShelf> createState() => _RuangWindowShelfState();
}

class _RuangWindowShelfState extends State<_RuangWindowShelf> {
  List<RuangApp>? _apps;
  bool _busy = false;
  bool _failed = false;
  RuangOverview get ui => widget.overview;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final result = await ui.loadApps?.call();
      if (mounted) {
        final screens = ui.navigation._visibleScreens;
        _apps = [
          for (final app in result ?? const <RuangApp>[])
            if (screens.containsKey(app.display)) app
        ];
      }
    } on Exception {
      _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _activate(RuangApp app) async {
    if (_busy || ui.activateApp == null) return;
    setState(() => _busy = true);
    int? target;
    try {
      target = await ui.activateApp!(app.token, display: app.display);
    } on Exception {
      target = null;
    }
    if (!mounted || ui.navigation._panel != _Panel.apps) return;
    if (target == null || !ui.navigation._visibleScreens.containsKey(target)) {
      setState(() {
        _busy = false;
        _failed = true;
      });
      return;
    }
    ui.navigation.switchTo(target);
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const Center(child: CircularProgressIndicator(color: _violet));
    }
    final apps = _apps;
    if (_failed || apps == null || apps.isEmpty || ui.activateApp == null) {
      return Center(
          child: SingleChildScrollView(
              child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _pill(_failed
              ? dockLabel('Window unavailable. Choose it on the monitor.',
                  'Jendela tidak tersedia. Pilih di monitor.')
              : dockLabel(
                  'No windows shared', 'Tidak ada jendela yang dibagikan')),
          Wrap(alignment: WrapAlignment.center, children: [
            _action(Icons.desktop_windows_outlined, 'Monitor',
                ui.navigation.openMap),
            if (ui.loadApps != null)
              _action(Icons.refresh, dockLabel('Reload', 'Muat ulang'), _load),
            if (ui.onAltTab != null)
              _action(
                  Icons.tab_rounded, 'Alt+Tab', () => ui._exit(ui.onAltTab!)),
          ]),
        ],
      )));
    }
    return GridView.builder(
      padding: const EdgeInsets.symmetric(vertical: 16),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 248,
        mainAxisExtent: 142,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: apps.length,
      itemBuilder: (context, index) {
        final app = apps[index];
        return Material(
          color: _surface,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: () => _activate(app),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                      Row(children: [
                        ruangAppIcon(app.label, size: 30, color: _violet),
                        if (app.minimized) ...[
                          const Spacer(),
                          Tooltip(
                            message: dockLabel('Restore window', 'Pulihkan jendela'),
                            child: const Icon(Icons.open_in_new_rounded,
                                color: _muted, size: 19),
                          ),
                        ],
                      ]),
                    const Spacer(),
                    Flexible(
                        child: Text(app.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 18))),
                    const SizedBox(height: 6),
                    Flexible(
                        child: Text('Monitor ${app.display + 1}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _muted))),
                  ]),
            ),
          ),
        );
      },
    );
  }
}
