import 'dart:async';

import 'package:flutter/material.dart';

import 'ruang_dock.dart' show dockLabel;
import 'ruang_link.dart';

enum RuangFitMode { desktop, adaptive, automatic }

/// Only the active Ruang session can issue a window request. A foreground
/// observation grants no right to activate a window that has since lost focus.
class RuangAppFit extends ChangeNotifier {
  RuangAppFit(
    this.link, {
    required this.ready,
    required this.visible,
    required this.present,
    required this.onFailure,
    this.onForeground,
  });

  static const option = 'ruang-ipad-window-fit';
  final RuangLink link;
  final bool Function() ready;
  final bool Function(Rect) visible;
  final void Function(Rect) present;
  final VoidCallback onFailure;
  final ValueChanged<String>? onForeground;
  RuangFitMode _mode = RuangFitMode.desktop;
  RuangFitMode get mode => _mode;
  bool get supported => link.supports(128 | 64);
  bool get enabled => supported && _mode != RuangFitMode.desktop;
  bool _busy = false, _reading = false, _paused = false, _disposed = false;
  bool get busy => _busy;
  Timer? _timer;
  Size? _area;
  int _revision = 0;
  String? _failed;
  bool _reframe = false;
  final _touches = <int>{};
  bool get touching => _touches.isNotEmpty;
  Rect? _lastFit;

  void touch(int pointer, bool down) {
    if (down) {
      _touches.add(pointer);
    } else {
      _touches.remove(pointer);
    }
  }

  void setMode(RuangFitMode mode) {
    _mode = mode;
    _lastFit = null;
    _failed = null;
    _revision++;
    _reframe = false;
    _schedule();
  }

  void observe(Size size) {
    if (!size.isFinite || size.isEmpty) return;
    final area = Size(size.width.roundToDouble(), size.height.roundToDouble());
    if (_area == area) return;
    _area = area;
    _reframe = true;
    _failed = null;
    _schedule();
  }

  void pause(bool paused) {
    _touches.clear();
    _paused = paused;
    _revision++;
    _schedule();
  }

  void _schedule({bool again = false}) {
    _timer?.cancel();
    if (_paused ||
        _disposed ||
        _area == null ||
        _mode == RuangFitMode.desktop ||
        (_mode == RuangFitMode.adaptive && !_reframe))
      return;
    _timer = Timer(Duration(milliseconds: again ? 1100 : 520), _check);
  }

  Future<void> _check() async {
    if (_disposed || _paused) return;
    _schedule(again: true);
    if (_reading || busy || !enabled || _touches.isNotEmpty || !ready()) return;
    final revision = _revision, epoch = link.epoch, size = _area;
    _reading = true;
    final active = await link.request('foreground');
    _reading = false;
    if (_disposed ||
        _paused ||
        busy ||
        !enabled ||
        epoch != link.epoch ||
        revision != _revision ||
        size != _area ||
        _touches.isNotEmpty ||
        !ready() ||
        active == null)
      return;
    final token = RuangField.validToken(active['token']);
    final rect = RuangField.readBounds(active);
    if (token == null ||
        rect == null ||
        !visible(rect) ||
        active['overridden'] == true)
      return;
    onForeground?.call(token);
    final adapted = active['adapted'] == true;
    if (!adapted && _mode != RuangFitMode.automatic) {
      _reframe = false;
      return;
    }
    if (adapted &&
        active['width'] == size?.width &&
        active['height'] == size?.height) {
      // Never undo a manual pan or pinch during the next foreground check.
      if (_reframe || _lastFit != rect) present(rect);
      _lastFit = rect;
      _reframe = false;
      _failed = null;
      return;
    }
    if (_failed == token) return;
    final result = await fit(token, activeOnly: true);
    if (_disposed ||
        _paused ||
        epoch != link.epoch ||
        size != _area ||
        !enabled ||
        !ready())
      return;
    if (result != null && visible(result)) {
      present(result);
    } else {
      _failed = token;
      onFailure();
    }
  }

  Future<Rect?> fit(String token, {bool activeOnly = false}) async {
    final area = _area;
    if (_disposed ||
        _paused ||
        _busy ||
        !enabled ||
        area == null ||
        area.shortestSide < 160 ||
        area.longestSide > 8192 ||
        area.longestSide > 5 * area.shortestSide)
      return null;
    final revision = ++_revision, epoch = link.epoch;
    _busy = true;
    notifyListeners();
    try {
      final response = await link.request('adapt', {
        'token': token,
        'width': area.width.toInt(),
        'height': area.height.toInt(),
        if (activeOnly) 'activeOnly': true,
      });
      if (_disposed ||
          !enabled ||
          _paused ||
          epoch != link.epoch ||
          revision != _revision ||
          response == null)
        return null;
      final result = RuangField.readBounds(response);
      if (result == null || result.width < 1 || result.height < 1) return null;
      _lastFit = result;
      _failed = null;
      if (area == _area) _reframe = false;
      return result;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

class RuangFitPicker extends StatelessWidget {
  const RuangFitPicker({super.key, required this.mode, required this.allowed});
  final RuangFitMode mode;
  final bool allowed;

  @override
  Widget build(BuildContext context) {
    final l = dockLabel;
    Widget row(RuangFitMode item, IconData icon, String title, String detail) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(detail),
        selected: mode == item,
        enabled: allowed || item == RuangFitMode.desktop,
        trailing: mode == item ? const Icon(Icons.check_circle_rounded) : null,
        onTap: () => Navigator.pop(context, item.name),
      );
    }

    return AlertDialog(
      title: Text(l('Window size', 'Ukuran jendela')),
      scrollable: true,
      content: SizedBox(
        width: 438,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!allowed)
              Text(
                l(
                  'Enable iPad layouts in Ruang on Windows. Restore any local layout first.',
                  'Aktifkan “Izinkan tata letak dari iPad” di Ruang PC. Pulihkan tata letak lokal lebih dulu.',
                ),
              ),
            row(
              RuangFitMode.desktop,
              Icons.desktop_windows_outlined,
              'Desktop',
              l(
                'Restore the original window layout.',
                'Pulihkan posisi dan ukuran awal jendela.',
              ),
            ),
            row(
              RuangFitMode.adaptive,
              Icons.fit_screen_rounded,
              l('Adaptive', 'Adaptif'),
              l(
                'Fit the window you pick in Apps.',
                'Sesuaikan jendela yang kamu pilih di Aplikasi.',
              ),
            ),
            row(
              RuangFitMode.automatic,
              Icons.auto_awesome_outlined,
              l('Automatic', 'Otomatis'),
              l(
                'Also follow the active window on this monitor.',
                'Ikuti juga jendela aktif di monitor ini, termasuk lewat Alt+Tab.',
              ),
            ),
            const Divider(),
            Text(
              l(
                'Saved for this PC. Changes real windows, keeping monitor resolution unchanged.',
                'Disimpan untuk PC ini. Ukuran jendela asli berubah. Resolusi monitor tetap.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, 'layout'),
          child: Text(l('Classic layout', 'Tata letak klasik')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l('Close', 'Tutup')),
        ),
      ],
    );
  }
}
