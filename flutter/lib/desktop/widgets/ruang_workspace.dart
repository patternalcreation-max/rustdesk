import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import 'ruang_stub.dart' if (dart.library.io) 'ruang_native.dart';

typedef RuangRequest = Object? Function(int, int, int, int, int);

class RuangButton extends StatelessWidget {
  const RuangButton({super.key});

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () {
        final native = RuangNative();
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => RuangWorkspace(
            request: native.call,
            minimize: windowManager.minimize,
          ),
        );
      },
      icon: const Icon(Icons.tablet_mac_rounded, size: 16),
      label: const Text('Ruang'),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(76, 30),
      ),
    );
  }
}

class RuangWorkspace extends StatefulWidget {
  final RuangRequest request;
  final Future<void> Function() minimize;

  const RuangWorkspace({
    super.key,
    required this.request,
    required this.minimize,
  });

  @override
  State<RuangWorkspace> createState() => _RuangWorkspaceState();
}

class _RuangWorkspaceState extends State<RuangWorkspace> with WindowListener {
  static const _dock = MethodChannel('ruang/dock');
  List<String> _titles = [];
  int _first = -1, _second = -1, _device = 11, _share = 56, _focus = -1;
  bool _stacked = false, _active = false;
  bool _dockEnabled = true, _dockVisible = false;
  String? _error;
  String _area = '';
  Timer? _follow;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _dock.setMethodCallHandler(_onDockAction);
    _reload();
  }

  @override
  void onWindowClose() {
    if (_active) setState(_restore);
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _dock.setMethodCallHandler(null);
    _restore();
    super.dispose();
  }

  Future<void> _onDockAction(MethodCall call) async {
    if (!mounted || !_active || !_dockVisible || call.method != 'select') {
      return;
    }
    final action = call.arguments;
    if (action is! int || action < -1 || action > 3) return;
    if (action == 3) {
      setState(() => _dockEnabled = false);
      _hideDock();
      return;
    }
    if (action == 2) {
      _device = -_device;
      _stacked = _device == 0 ? !_stacked : _device < 0;
    }
    _apply(focus: action == 2 ? _focus : action, fromDock: true);
  }

  void _hideDock() {
    if (!_dockVisible) return;
    _dockVisible = false;
    unawaited(_sendDock('hide'));
  }

  Future<void> _sendDock(String method, [List<int>? args]) async {
    try {
      await _dock.invokeMethod<void>(method, args);
    } catch (e) {
      debugPrint('Ruang dock: $e');
      if (mounted && _active && method == 'show') {
        setState(() {
          _dockVisible = false;
          _error = 'Panel tidak tersedia. Gunakan tombol Fokus di sini.';
        });
      }
    }
  }

  void _fail(Object error) {
    _error = error is ArgumentError
        ? 'Buka versi RustDesk yang menyertakan Ruang.'
        : error.toString().replaceFirst('Exception: ', '');
  }

  void _reload() {
    _first = _second = _focus = -1;
    _error = null;
    _titles = [];
    try {
      _titles = (widget.request(0, 0, 0, 0, 0) as List).cast<String>();
      if (_titles.isEmpty) {
        _error = 'Buka aplikasi yang bisa diubah ukurannya, lalu muat ulang.';
      }
    } catch (e) {
      _fail(e);
    }
  }

  void _restore() {
    _follow?.cancel();
    _hideDock();
    if (!_active) return;
    _active = false;
    _area = '';
    _focus = -1;
    try {
      widget.request(4, 0, 0, 0, 0);
    } catch (e) {
      _fail(e);
    }
  }

  void _apply({bool follow = false, int focus = -1, bool fromDock = false}) {
    if (_first < 0 || (follow && !_active)) return;
    try {
      if (!_active) {
        widget.request(1, _first, _second, 0, 0);
        _active = true;
      }
      final area =
          widget.request(
                follow ? 3 : 2,
                _device,
                _share,
                follow ? _focus : focus,
                _stacked ? 1 : 0,
              )
              as Map?;
      if (area == null) return;
      setState(() {
        _error = area['keyboard'] == false
            ? 'Ketuk aplikasi yang diperbesar sebelum mengetik.'
            : null;
        _area = '${area['w']} × ${area['h']} px';
        if (!follow) _focus = focus;
      });
      if (_second >= 0 && _dockEnabled) {
        _dockVisible = true;
        unawaited(_sendDock('show', [
          area['x'], area['y'], area['w'], area['h'],
          _focus, _device, _stacked ? 1 : 0,
        ]));
      } else {
        _hideDock();
      }
      if (!follow) {
        _follow?.cancel();
        _follow = Timer.periodic(
          const Duration(seconds: 2),
          (_) => _apply(follow: true),
        );
        if (!fromDock) unawaited(widget.minimize());
      }
    } catch (e) {
      setState(() {
        _fail(e);
        _restore();
      });
      if (fromDock) unawaited(windowManager.restore());
    }
  }

  Widget _picker(bool primary) {
    final current = primary ? _first : _second;
    final other = primary ? _second : _first;
    final fallback = primary ? 'Pilih jendela utama' : 'Tanpa jendela kedua';
    return DropdownButtonFormField<int>(
      isExpanded: true,
      value: current,
      menuMaxHeight: 280,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        labelText: primary ? 'Aplikasi utama' : 'Aplikasi kedua',
      ),
      items: [
        DropdownMenuItem(value: -1, child: Text(fallback)),
        for (var i = 0; i < _titles.length; ++i)
          if (i != other)
            DropdownMenuItem(
              value: i,
              child: Text(
                _titles[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
      ],
      onChanged: _active
          ? null
          : (v) => setState(() {
              if (primary) {
                _first = v ?? -1;
              } else {
                _second = v ?? -1;
              }
              _error = null;
            }),
    );
  }

  Widget _preview(ColorScheme scheme) {
    final ratio = _device.abs() == 11 ? 2420 / 1668 : 4 / 3;
    Widget panel(int i, int weight) {
      final first = i == 0;
      final selected = first ? _first : _second;
      final tone = first ? scheme.primary : scheme.onSurface;
      return Expanded(
        flex: weight,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tone.withOpacity(first ? .95 : .13),
            borderRadius: BorderRadius.circular(5),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Text(
                selected < 0 ? '1' : (first ? 'A' : 'B'),
                style: TextStyle(
                  color: first ? scheme.onPrimary : tone,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return AspectRatio(
      aspectRatio: _device == 0 ? 16 / 9 : (_device < 0 ? 1 / ratio : ratio),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          border: Border.all(color: scheme.onSurface.withOpacity(.6), width: 2),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Flex(
          direction: _stacked ? Axis.vertical : Axis.horizontal,
          children: [
            panel(0, _share),
            if (_second != -1) ...[
              const SizedBox(width: 4, height: 4),
              panel(1, 100 - _share),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final two = _second >= 0;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 496),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.tablet_mac_rounded, color: colors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Ruang', style: theme.textTheme.titleLarge),
                  ),
                  if (!_active)
                    IconButton(
                      tooltip: 'Muat ulang jendela',
                      onPressed: () => setState(_reload),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  IconButton(
                    tooltip: _active ? 'Pulihkan dan tutup' : 'Tutup',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _picker(true),
              const SizedBox(height: 14),
              _picker(false),
              const SizedBox(height: 16),
              Row(
                children: [
                  SizedBox(
                    width: 118,
                    height: 90,
                    child: Center(child: _preview(colors)),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          children: [
                            for (final size in [11, 13, 0])
                              ChoiceChip(
                                showCheckmark: false,
                                label: Text(
                                  size == 0 ? 'Monitor' : 'iPad $size″',
                                ),
                                selected: size == _device.abs(),
                                onSelected: (_) => setState(() {
                                  _device = _device < 0 ? -size : size;
                                  _stacked = _device < 0;
                                }),
                              ),
                          ],
                        ),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (_device != 0)
                              TextButton.icon(
                                onPressed: () => setState(() {
                                  _device *= -1;
                                  _stacked = _device < 0;
                                }),
                                icon: const Icon(
                                  Icons.screen_rotation_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  _device < 0 ? 'Portrait' : 'Landscape',
                                ),
                              ),
                            if (two)
                              TextButton.icon(
                                onPressed: () =>
                                    setState(() => _stacked = !_stacked),
                                icon: Icon(
                                  _stacked
                                      ? Icons.splitscreen
                                      : Icons.vertical_split_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  _stacked ? 'Atas bawah' : 'Kiri kanan',
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (two)
                Row(
                  children: [
                    Text('A   $_share%'),
                    Expanded(
                      child: Slider(
                        value: _share.toDouble(),
                        min: 20,
                        max: 80,
                        divisions: 60,
                        onChanged: (v) => setState(() => _share = v.round()),
                      ),
                    ),
                    Text('${100 - _share}%   B'),
                  ],
                ),
              if (two)
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _dockEnabled,
                  title: const Text('Panel cepat A / A+B / B'),
                  subtitle: const Text('Ganti fokus atau putar dari iPad'),
                  onChanged: (enabled) {
                    setState(() => _dockEnabled = enabled);
                    if (!enabled) _hideDock();
                    if (_active && enabled) _apply(focus: _focus);
                  },
                ),
              if (_active && two)
                Row(
                  children: [
                    for (final i in [0, 1])
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _apply(focus: i),
                          child: Text(i == 0 ? 'Fokus A' : 'Fokus B'),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              Text(
                _error ??
                    (_active
                        ? '$_area  ·  Buka RustDesk dari taskbar untuk mengatur ulang.'
                        : _device == 0
                        ? 'Ikuti ukuran monitor saat resolusi berubah. Seluruh monitor tetap terlihat di sesi.'
                        : 'Pilih Ruang ${_device.abs()}″ di iPad. Tata letak ini tidak menyembunyikan aplikasi lain dari sesi.'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _error != null
                      ? colors.error
                      : colors.onSurface.withOpacity(.75),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (_active)
                    TextButton(
                      onPressed: () => setState(() {
                        _error = null;
                        _restore();
                      }),
                      child: const Text('Pulihkan posisi'),
                    ),
                  FilledButton.icon(
                    onPressed: _first < 0 ? null : () => _apply(),
                    icon: const Icon(Icons.view_quilt_outlined, size: 18),
                    label: Text(
                      _active && two ? 'Tampilkan keduanya' : 'Terapkan',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
