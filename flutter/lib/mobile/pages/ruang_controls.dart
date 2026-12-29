part of 'remote_page.dart';

extension _RuangControls on _RemotePageState {
  void _selectionCallout() {
    if (!_room || !_prefs.enabled('callout') || !_allowed || _roomBlocked)
      return;
    if (_prefs.enabled('taptic')) unawaited(HapticFeedback.selectionClick());
    _roomUpdate(() => _callout = true);
    _calloutTimer?.cancel();
    _calloutTimer = Timer(const Duration(seconds: 4), _hideCallout);
  }

  void _hideCallout() {
    if (_room && mounted && _callout) _roomUpdate(() => _callout = false);
  }

  void _three(String action) {
    final epoch = _link.epoch;
    scheduleMicrotask(() {
      if (!_room ||
          !mounted ||
          !_trackpadAllowed() ||
          _link.epoch != epoch ||
          !_allowed ||
          _selection.active ||
          _appFit.touching) return;
      switch (action) {
        case 'undo':
          _chord(RuangChord.undo);
        case 'redo':
          _chord(RuangChord.redo);
        case 'copy':
          _chord(RuangChord.copy);
        case 'paste':
          _chord(RuangChord.paste);
        case 'ipad':
          _action(RuangAction.copyToPad);
        case 'apps':
          if (_link.supports(2)) _action(RuangAction.apps);
        case 'compose':
          _compose();
        case 'menu':
          _openLive();
      }
    });
  }

  void _applyLocalPreferences() {
    _nav.wheelLimit =
        int.parse(_prefs.choice('wheel', const ['5', '15', '22']));
    gFFI.canvasModel.ruangZoomCeiling = _prefs.get('zoom') == '2' ? 2 : 3;
    _autoGlass = _prefs.glass == 'auto';
    _idleCover.setDelay(_prefs.idleCover);
    if (_link.canPace) unawaited(_link.setIdleFps(_prefs.idleFps));
    _ecoPreview = _prefs.get('motion') == 'eco';
    if (_ecoPreview) _nav.clearPreviews();
    if (_prefs.enabled('live-apps')) {
      unawaited(_listenFront());
    } else {
      _frontRetry?.cancel();
      _frontDirty = false;
    }
    _quality.enable(_prefs.enabled('pause-preview'));
    _nav.scrollMomentum = _prefs.enabled('momentum');
    _nav.precisionAssist = _prefs.enabled('precision');
    _fastTaps = _prefs.enabled('fast-taps');
    _assistSelection = _prefs.enabled('selection-assist');
    _smoothScroll = _prefs.enabled('smooth-scroll');
    _autoKeyboard = _prefs.enabled('auto-keyboard');
    _follow = _prefs.enabled('follow');
    _quickTools = _prefs.enabled('quick-tools');
    _barOnTop = _prefs.enabled('bar-top');
    _favorites = RuangChord.parse(_prefs.get('keys'));
    unawaited(RuangNativeBridge.set(
        'protectSharing', _prefs.enabled('protect-sharing')));
    unawaited(RuangNativeBridge.set('sessionActive', true));
    unawaited(
        RuangNativeBridge.set('privacyCurtain', _prefs.enabled('curtain')));
  }

  Widget _telemetry() {
    final monitor = gFFI.qualityMonitorModel;
    return ListenableBuilder(
        listenable: monitor,
        builder: (_, __) {
          final d = monitor.data;
          return RuangGlass(
              style: _glassStyle,
              radius: 13,
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Text(
                      [
                        d.codecFormat ?? '—',
                        '${d.fps ?? '—'} FPS',
                        '${d.delay ?? '—'} ms'
                      ].join('  ·  '),
                      style: const TextStyle(fontSize: 12))));
        });
  }

  void _compose() {
    if (!_room ||
        _roomBlocked ||
        !_allowed ||
        _barPaused ||
        _selection.active ||
        _appFit.touching ||
        _typing.current?.state == 'protected') return;
    unawaited(_modal((page) async {
      final l = dockLabel;
      final field = _typing.current;
      final epoch = _link.epoch;
      final modern = _link.canCompose;
      final app = _quick.apps.where((a) => a.token == field?.token).firstOrNull;
      bool valid() =>
          mounted &&
          _room &&
          !_barPaused &&
          _localBusy &&
          _clipboard &&
          _link.epoch == epoch &&
          field != null &&
          field.verified &&
          identical(field, _typing.current);
      Future<bool> deliver(String text) async {
        if (!valid() || !await _typing.stillFocused(field) || !valid()) {
          throw const RuangFocusExpired();
        }
        if (modern) {
          final restore = _prefs.enabled('restore-pc');
          final reply =
              await _link.compose(text, field!, valid: valid, restore: restore);
          if (reply == null) return false;
          if (restore && reply['restored'] != true && mounted) {
            showToast(l('Pasted. PC clipboard was not restored.',
                'Ditempel. Clipboard PC tidak dipulihkan.'));
          }
        } else {
          if (!RuangDraft.allowed(text, modern: false)) return false;
          final reply = await _link.request('insert',
              {'token': field!.token, 'field': field.field, 'text': text});
          if (reply == null || !valid()) return false;
        }
        _typing.dismiss();
        return true;
      }

      unawaited(RuangNativeBridge.set('localComposer', true));
      try {
        await showDialog<void>(
            context: page,
            barrierColor: Colors.black12,
            builder: (ctx) {
              _closeLocal = () {
                if (ctx.mounted && ModalRoute.of(ctx)?.isCurrent == true)
                  Navigator.pop(ctx);
              };
              return Dialog(
                  alignment: Alignment.bottomCenter,
                  elevation: 0,
                  insetPadding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                  backgroundColor: Colors.transparent,
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 670),
                      child: RuangFloatingComposer(
                          label: app == null
                              ? l('Compose', 'Tulis')
                              : '${l('Compose', 'Tulis')}  ·  ${app.label}',
                          modern: modern,
                          terminal: field?.terminal == true,
                          controller: _composeText,
                          onEdit: _idleCover.activity,
                          onInsert:
                              valid() && _link.supports(8) ? deliver : null)));
            });
      } finally {
        _closeLocal = null;
        unawaited(RuangNativeBridge.set('localComposer', false));
      }
    }));
  }

  void _openLive() {
    if (!_room ||
        _roomBlocked ||
        _selection.active ||
        _barPaused ||
        _appFit.touching) return;
    unawaited(_live());
  }

  Future<void> _live() async {
    RuangAction? action;
    double? pixelRatio;
    final display = gFFI.ffiModel.pi.currentDisplay;
    final epoch = _link.epoch;
    await _modal((page) async {
      final l = dockLabel;
      final build = gFFI.ffiModel.pi.platformAdditions['ruang_host_build'];
      final points = MediaQueryData.fromView(View.of(page)).size;
      final stage = RuangStage.forTablet(points);
      final retina = RuangStage.forTablet(points, retina: true);
      final existing = _stage.monitor();
      action = await showDialog<RuangAction>(
          context: page,
          barrierColor: Colors.transparent,
          builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
                void pick(RuangAction a) => Navigator.of(ctx).pop(a);
                Widget tool(IconData icon, String text, RuangAction a,
                        {bool enabled = true}) =>
                    ListTile(
                        enabled: enabled,
                        leading: Icon(icon),
                        title: Text(text),
                        onTap: enabled ? () => pick(a) : null);
                Future<void> resize(Future<bool> Function() op) async {
                  if (_stage.busy ||
                      !_room ||
                      _barPaused ||
                      epoch != _link.epoch ||
                      existing == null ||
                      !existing.matches(_stage.monitor())) return;
                  final future = op();
                  update(() {});
                  final ok = await future;
                  if (!ctx.mounted) return;
                  Navigator.of(ctx).pop();
                  if (!ok)
                    showToast(l('Could not verify the virtual display size.',
                        'Ukuran monitor virtual belum terverifikasi.'));
                }

                Widget preset(RuangStage profile) {
                  final size = profile.landscape;
                  final target =
                      (width: size.width.toInt(), height: size.height.toInt());
                  return ListTile(
                      leading: const Icon(Icons.tablet_mac_rounded),
                      enabled: !_stage.busy,
                      title: Text('iPad · ${target.width} × ${target.height}'),
                      subtitle: Text(l(
                          'Virtual resolution only · 20 s rollback if disconnected',
                          'Resolusi virtual · pemulihan 20 dtk setelah terputus')),
                      onTap: () => resize(() => _stage.apply(target)));
                }

                final model = gFFI.ffiModel;
                return Dialog(
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    alignment: Alignment.bottomCenter,
                    insetPadding: const EdgeInsets.all(14),
                    child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxWidth: 410, maxHeight: 680),
                        child: RuangGlass(
                            style: _glassStyle,
                            child: SingleChildScrollView(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 10, 14, 16),
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(children: [
                                        const Icon(Icons.shield_outlined,
                                            color: Color(0xffcf9029)),
                                        const SizedBox(width: 10),
                                        Expanded(
                                            child: Text(
                                                build is int
                                                    ? 'Windows · $build'
                                                    : 'Windows',
                                                style: const TextStyle(
                                                    fontSize: 20,
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        IconButton(
                                            onPressed: () => Navigator.pop(ctx),
                                            icon:
                                                const Icon(Icons.close_rounded))
                                      ]),
                                      Text(l(
                                          'Physical display · Local controls available',
                                          'Monitor fisik · Kontrol lokal tetap aktif')),
                                      const SizedBox(height: 12),
                                      SegmentedButton<bool>(
                                          segments: [
                                            ButtonSegment(
                                                value: true,
                                                label:
                                                    Text(l('Touch', 'Sentuh')),
                                                icon: const Icon(
                                                    Icons.touch_app_outlined)),
                                            const ButtonSegment(
                                                value: false,
                                                label: Text('Trackpad'),
                                                icon:
                                                    Icon(Icons.mouse_outlined))
                                          ],
                                          selected: {
                                            model.touchMode
                                          },
                                          onSelectionChanged: !_allowed
                                              ? null
                                              : (s) {
                                                  if (s.first ==
                                                          model.touchMode ||
                                                      !_room ||
                                                      !_allowed) return;
                                                  model.toggleTouchMode();
                                                  if (model.touchMode)
                                                    inputModel
                                                        .setRelativeMouseMode(
                                                            false);
                                                  bind.mainSetLocalOption(
                                                      key: kOptionTouchMode,
                                                      value: model.touchMode
                                                          ? 'Y'
                                                          : 'N');
                                                  update(() {});
                                                }),
                                      if (_typing.current != null &&
                                          _knownChat(_typing.current!))
                                        SwitchListTile.adaptive(
                                            title: Text(l('Chat shortcuts',
                                                'Pintasan chat')),
                                            value:
                                                _chatEnabled(_typing.current!),
                                            onChanged: (v) => update(() {
                                                  final field = _typing.current;
                                                  final name = field == null
                                                      ? null
                                                      : _chatName(field);
                                                  if (name == null) return;
                                                  _prefs.save('chat-$name',
                                                      v ? 'Y' : 'N');
                                                })),
                                      tool(
                                          Icons.grid_view_rounded,
                                          l('Windows', 'Jendela'),
                                          RuangAction.apps,
                                          enabled: _link.supports(2)),
                                      RuangActiveAppPinTile(
                                          quickApps: _quick,
                                          canUse: () => _link.supports(2),
                                          label: l),
                                      if (_quick.hasMissingPins)
                                        ListTile(
                                          key: const ValueKey(
                                              'ruang-more-clear-missing-pins'),
                                          leading: const Icon(
                                              Icons.remove_circle_outline),
                                          title: Text(l(
                                              'Clear unavailable pins',
                                              'Hapus sematan yang tidak tersedia')),
                                          onTap: () {
                                            _quick.clearMissingPins();
                                            update(() {});
                                          },
                                        ),
                                      tool(
                                          Icons.desktop_windows_rounded,
                                          l('Displays', 'Monitor'),
                                          RuangAction.monitors),
                                      tool(
                                          Icons.space_dashboard_outlined,
                                          l('Arrange windows', 'Tata jendela'),
                                          RuangAction.layout,
                                          enabled: _link.supports(64)),
                                      if (_typing.bookmark != null)
                                        tool(
                                            Icons.reply_rounded,
                                            l('Return to editor',
                                                'Kembali ke editor'),
                                            RuangAction.backToInput),
                                      const Divider(),
                                      tool(
                                          Icons.content_paste_rounded,
                                          l('Paste from iPad',
                                              'Tempel dari iPad'),
                                          RuangAction.paste,
                                          enabled: _clipboard),
                                      tool(
                                          Icons.tablet_mac_rounded,
                                          l('Copy to iPad', 'Salin ke iPad'),
                                          RuangAction.copyToPad,
                                          enabled: _clipboard &&
                                              _link.supports(512)),
                                      tool(
                                          Icons.notes_rounded,
                                          l('Drafts', 'Draf'),
                                          RuangAction.drafts),
                                      tool(
                                          Icons.crop_free_rounded,
                                          l('Crop on iPad', 'Potong di iPad'),
                                          RuangAction.cropOnPad,
                                          enabled: _capture),
                                      tool(
                                          Icons.content_cut_rounded,
                                          l('Windows Snipping Tool',
                                              'Alat cuplik Windows'),
                                          RuangAction.capture,
                                          enabled: _pcCapture),
                                      tool(
                                          Icons.drive_folder_upload_outlined,
                                          l('Transfer files',
                                              'Transfer berkas'),
                                          RuangAction.drop,
                                          enabled: _files),
                                      const Divider(),
                                      if (existing == null) ...[
                                        _unavailable(
                                            'iPad Stage · ${stage.landscape.width.toInt()} × ${stage.landscape.height.toInt()}',
                                            l('Requires an available virtual display',
                                                'Perlu monitor virtual yang tersedia')),
                                      ] else ...[
                                        if (_stage.busy)
                                          const LinearProgressIndicator(),
                                        preset(stage),
                                        if (retina.landscape != stage.landscape)
                                          preset(retina),
                                        ListTile(
                                            leading: const Icon(
                                                Icons.screen_rotation_rounded),
                                            title: Text(l(
                                                'Rotate virtual PC display',
                                                'Putar monitor virtual PC')),
                                            enabled: !_stage.busy,
                                            onTap: () => resize(_stage.rotate)),
                                        if (_stage.canRestore)
                                          ListTile(
                                              leading: const Icon(
                                                  Icons.restore_rounded),
                                              title: Text(l(
                                                  'Restore resolution',
                                                  'Pulihkan resolusi')),
                                              enabled: !_stage.busy,
                                              onTap: () =>
                                                  resize(_stage.restore)),
                                      ],
                                      ListTile(
                                        leading: const Icon(Icons.zoom_in_rounded),
                                        title: Text(l('iPad zoom', 'Zoom iPad')),
                                        subtitle: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(_appFit.enabled
                                                ? l('Switch to Desktop view to adjust zoom.',
                                                    'Pilih tampilan Desktop untuk mengubah zoom.')
                                                : l('iPad pixels per PC pixel. Windows stays unchanged.',
                                                    'Jumlah piksel iPad per piksel PC. Windows tetap sama.')),
                                            if (!_appFit.enabled)
                                              Wrap(spacing: 7, children: [
                                                for (final px in [0.0, 1.0, 1.5, 2.0])
                                                  if (px == 0 || _nav.pixelView(
                                                      MediaQuery.devicePixelRatioOf(ctx), px) != null)
                                                    ActionChip(
                                                      label: Text(px == 0 ? l('Fit', 'Pas')
                                                          : px == 1 ? '1∶1' : px == 1.5 ? '150%' : '200%'),
                                                      onPressed: () {
                                                        pixelRatio = px;
                                                        Navigator.of(ctx).pop();
                                                      },
                                                    ),
                                              ]),
                                          ],
                                        ),
                                      ),
                                      ListTile(
                                          leading: const Icon(
                                              Icons.visibility_off_outlined),
                                          title: Text(l('Cover iPad now',
                                              'Tutup tampilan iPad sekarang')),
                                          subtitle: Text(l(
                                              'The PC stays connected and visible.',
                                              'PC tetap terhubung dan terlihat.')),
                                          onTap: () {
                                            Navigator.of(ctx).pop();
                                            unawaited(RuangNativeBridge.set(
                                                'coverNow', true));
                                          }),
                                      const Divider(),
                                      tool(
                                          Icons.tune_rounded,
                                          l('Ruang preferences',
                                              'Preferensi Ruang'),
                                          RuangAction.settings),
                                      tool(
                                          Icons.more_horiz_rounded,
                                          l('Session tools', 'Alat sesi'),
                                          RuangAction.controls),
                                      TextButton.icon(
                                          onPressed: () =>
                                              pick(RuangAction.disconnect),
                                          icon: const Icon(
                                              Icons.power_settings_new_rounded),
                                          style: TextButton.styleFrom(
                                              foregroundColor:
                                                  Colors.redAccent),
                                          label: Text(l(
                                              'Disconnect', 'Putuskan sesi'))),
                                    ])))));
              }));
    });
    if (!_room || !mounted || _barPaused || _link.epoch != epoch) return;
    final px = pixelRatio;
    if (px != null && !_appFit.enabled && !_roomBlocked &&
        display == gFFI.ffiModel.pi.currentDisplay) {
      if (px == 0) {
        _nav.fit();
      } else {
        _nav.pixelZoom(View.of(context).devicePixelRatio, px);
      }
    }
    if (action != null) _action(action!);
  }

  Widget _unavailable(String label, String requirement) => ListTile(
      enabled: false,
      dense: true,
      title: Text(label),
      subtitle: Text(requirement),
      trailing: const Icon(Icons.lock_outline_rounded, size: 17));

  Future<void> _preferences(BuildContext page) async {
    final l = dockLabel;
    await showDialog<void>(
        context: page,
        builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
              void refresh(VoidCallback change) {
                if (!_room || !mounted) return;
                update(() {
                  change();
                  _nav.stopMomentum();
                  _applyLocalPreferences();
                  _interactionPrefs.value++;
                });
              }

              Widget toggle(String key, String title, {bool enabled = true}) =>
                  SwitchListTile.adaptive(
                      title: Text(title),
                      value: enabled && _prefs.enabled(key),
                      onChanged: enabled
                          ? (v) =>
                              refresh(() => _prefs.save(key, v ? 'Y' : 'N'))
                          : null);
              Widget choices(
                      String key, String name, Map<String, String> options) =>
                  ListTile(
                      title: Text(name),
                      subtitle: Wrap(spacing: 6, children: [
                        for (final o in options.entries)
                          ChoiceChip(
                              label: Text(o.value),
                              selected: _prefs.get(key) == o.key,
                              onSelected: (_) =>
                                  refresh(() => _prefs.save(key, o.key)))
                      ]));
              Widget group(String title, List<Widget> rows) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                            padding: const EdgeInsets.fromLTRB(12, 16, 10, 7),
                            child: Text(title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16))),
                        Card(
                            elevation: 0,
                            margin: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18)),
                            child: Column(children: rows))
                      ]);
              return Dialog(
                  insetPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 18),
                  clipBehavior: Clip.antiAlias,
                  child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(maxWidth: 540, maxHeight: 800),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Padding(
                            padding: const EdgeInsets.fromLTRB(20, 8, 10, 6),
                            child: Row(children: [
                              Expanded(
                                  child: Text(
                                      l('Ruang preferences',
                                          'Preferensi Ruang'),
                                      style: const TextStyle(
                                          fontSize: 21,
                                          fontWeight: FontWeight.bold))),
                              IconButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  icon: const Icon(Icons.close_rounded))
                            ])),
                        Flexible(
                            child: ListView(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 0, 12, 24),
                                children: [
                              group(l('Appearance', 'Tampilan'), [
                                toggle(
                                    'auto-hide',
                                    l('Collapse when idle',
                                        'Ringkas saat diam')),
                                choices('idle', l('Idle timer', 'Jeda'), const {
                                  '2000': '2 s',
                                  '3500': '3.5 s',
                                  '6000': '6 s',
                                  '10000': '10 s'
                                }),
                                choices('glass', l('Glass', 'Kaca'), {
                                  'auto': l('Auto', 'Otomatis'),
                                  'light': l('Light', 'Terang'),
                                  'dark': l('Dark', 'Gelap'),
                                  'solid': 'Solid'
                                }),
                                toggle(
                                    'taptic', l('Haptic feedback', 'Getaran')),
                                toggle(
                                    'ripple', l('Tap ripple', 'Efek ketukan')),
                                toggle('quick-tools',
                                    l('Quick keys', 'Tombol cepat')),
                              ]),
                              group(l('Display & privacy', 'Layar & privasi'), [
                                toggle(
                                    'curtain',
                                    l('Hide preview in App Switcher',
                                        'Sembunyikan pratinjau di App Switcher')),
                                choices('idle-cover',
                                    l('Cover iPad when idle', 'Tutup tampilan iPad saat diam'), {
                                  '0': l('Off', 'Mati'),
                                  '1': l('1 min', '1 mnt'),
                                  '3': l('3 min', '3 mnt'),
                                  '5': l('5 min', '5 mnt'),
                                }),
                                toggle(
                                    'protect-sharing',
                                    l('Cover session when sharing or recording the iPad screen',
                                        'Tutupi tampilan saat layar iPad dibagikan atau direkam')),
                                toggle(
                                    'follow',
                                    l('Follow selected app',
                                        'Ikuti aplikasi pilihan'),
                                    enabled: _link.supports(2)),
                                _unavailable(
                                    l('Window recovery', 'Pemulihan jendela'),
                                    l('Requires VDD · M3', 'Perlu VDD · M3')),
                                _unavailable(
                                    l('Private audio', 'Audio privat'),
                                    l('Unavailable · M4',
                                        'Tidak tersedia · M4')),
                              ]),
                              group(l('Gestures & input', 'Gestur & input'), [
                                toggle('fast-taps',
                                    l('Instant tap', 'Ketuk instan')),
                                toggle(
                                    'selection-assist',
                                    l('Two-finger selection',
                                        'Seleksi dua jari'),
                                    enabled: _fastTaps),
                                toggle(
                                    'gestures',
                                    l('Three-finger gestures',
                                        'Gestur tiga jari')),
                                toggle(
                                    'edges',
                                    l('Pull from the middle edges',
                                        'Tarik dari tepi tengah')),
                                toggle(
                                    'loupe',
                                    l('Hold for 2.2× magnifier',
                                        'Tahan untuk kaca pembesar 2,2×'),
                                    enabled: _fastTaps),
                                toggle('precision',
                                    l('Precise pointer', 'Kursor presisi')),
                                toggle('smooth-scroll',
                                    l('Smooth scroll', 'Gulir halus')),
                                toggle('momentum',
                                    l('Scroll momentum', 'Momentum gulir')),
                                choices('wheel',
                                    l('Scroll speed', 'Kecepatan gulir'), {
                                  '5': l('Classic', 'Klasik'),
                                  '15': 'Normal',
                                  '22': l('Fast', 'Cepat')
                                }),
                                choices('zoom', l('Zoom limit', 'Batas zoom'),
                                    const {'2': '2×', '3': '3×'}),
                                toggle(
                                    'auto-keyboard',
                                    l('Automatic keyboard',
                                        'Keyboard otomatis'),
                                    enabled: _link.supports(1)),
                                ListTile(
                                    title: Text(l('Shortcuts · up to six',
                                        'Pintasan · hingga enam')),
                                    subtitle: Wrap(spacing: 5, children: [
                                      for (final key in RuangChord.values)
                                        FilterChip(
                                            label: Text(key.title),
                                            selected: _favorites.contains(key),
                                            onSelected: (v) => refresh(() {
                                                  if (v &&
                                                      _favorites.length < 6)
                                                    _favorites.add(key);
                                                  if (!v &&
                                                      _favorites.length > 1)
                                                    _favorites.remove(key);
                                                  _prefs.save(
                                                      'keys',
                                                      _favorites
                                                          .map((e) => e.name)
                                                          .join(','));
                                                }))
                                    ])),
                              ]),
                              group(
                                  l('Composer & snips', 'Editor & cuplikan'), [
                                toggle(
                                    'auto-compose',
                                    l('Open composer in chat apps',
                                        'Buka editor untuk aplikasi chat'),
                                    enabled: _link.supports(1)),
                                toggle(
                                    'restore-pc',
                                    l('Restore PC clipboard after paste',
                                        'Pulihkan clipboard PC setelah menempel'),
                                    enabled: _link.canCompose),
                                if (!_link.canCompose)
                                  _unavailable(
                                      l('Multiline paste',
                                          'Tempel beberapa baris'),
                                      l('Requires Compose on PC',
                                          'Perlu Compose di PC')),
                                toggle(
                                    'crop-pad',
                                    l('Use iPad cropper for snips',
                                        'Potong cuplikan di iPad'),
                                    enabled: _pcCapture),
                                toggle('callout',
                                    l('Selection actions', 'Aksi seleksi'),
                                    enabled: _assistSelection),
                                toggle(
                                    'live-apps',
                                    l('Follow active app changes',
                                        'Ikuti pergantian aplikasi aktif'),
                                    enabled: gFFI.ffiModel.pi.platformAdditions[
                                                'ruang_front_v1'] ==
                                            true &&
                                        _link.supports(2)),
                                ExpansionTile(
                                    title: Text(l('Chat shortcuts on this PC',
                                        'Pintasan chat di PC ini')),
                                    children: [
                                      for (final name in const [
                                        'Codex',
                                        'Claude',
                                        'ChatGPT',
                                        'Chrome',
                                        'Edge',
                                        'Cursor',
                                        'Gemini'
                                      ])
                                        toggle('chat-$name', name,
                                            enabled: _link.supports(2))
                                    ]),
                              ]),
                              group(l('Performance', 'Performa'), [
                                choices(
                                    'motion',
                                    l('Previews on this PC',
                                        'Pratinjau untuk PC ini'),
                                    {
                                      'auto': l('Adaptive', 'Adaptif'),
                                      'eco': l('Off · save battery',
                                          'Mati · hemat daya'),
                                    }),
                                toggle('hud',
                                    l('Session statistics', 'Statistik sesi')),
                                toggle(
                                    'pause-preview',
                                    l('Pause previews on slow links',
                                        'Jeda pratinjau saat koneksi lambat')),
                                if (_link.canPace) ...[
                                  choices('pace', l('Video when idle', 'Video saat diam'), {
                                    'adaptive': l('Adaptive · 15 fps', 'Adaptif · 15 fps'),
                                    'eco': l('Eco · 8 fps', 'Hemat · 8 fps'),
                                    'smooth': l('Full speed', 'Laju penuh'),
                                  }),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                    child: Text(l(
                                      'After 2 seconds without input. Touch or type to return to the normal frame rate. Applies to a single viewer.',
                                      'Berlaku setelah 2 detik tanpa input jika hanya ada satu pengguna. Sentuh atau ketik untuk kembali ke laju normal.'),
                                      style: Theme.of(ctx).textTheme.bodySmall),
                                  ),
                                ] else
                                  _unavailable(l('Video when idle', 'Video saat diam'),
                                    l('Requires Ruang 90 on PC', 'Perlu Ruang 90 di PC')),
                              ]),
                              TextButton(
                                  onPressed: () async {
                                    final reset = await showDialog<String>(
                                        context: ctx,
                                        builder: (c) => AlertDialog(
                                                title: Text(l(
                                                    'Reset iPad preferences?',
                                                    'Atur ulang preferensi iPad?')),
                                                actions: [
                                                  TextButton(
                                                      onPressed: () =>
                                                          Navigator.pop(c),
                                                      child: Text(l(
                                                          'Cancel', 'Batal'))),
                                                  TextButton(
                                                      onPressed: () =>
                                                          Navigator.pop(
                                                              c, 'global'),
                                                      child: Text(l('iPad only',
                                                          'iPad saja'))),
                                                  FilledButton(
                                                      onPressed: () =>
                                                          Navigator.pop(
                                                              c, 'both'),
                                                      child: Text(l(
                                                          'iPad and this PC',
                                                          'iPad dan PC ini')))
                                                ]));
                                    if (ctx.mounted && reset != null)
                                      refresh(() {
                                        final globalOnly = reset == 'global';
                                        _prefs.reset(globalOnly: globalOnly);
                                        if (!globalOnly) {
                                          _quick.clearPins(persist: false);
                                        }
                                      });
                                  },
                                  child: Text(l('Reset iPad defaults',
                                      'Kembalikan pengaturan awal iPad'))),
                            ]))
                      ])));
            }));
  }
}
