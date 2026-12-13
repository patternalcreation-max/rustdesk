import 'dart:async';

import '../../models/model.dart';

/// Leave video adaptation with RustDesk. Its quality setters save per-peer
/// preferences and can change the encoder used by other connected clients.
/// Only shed the local thumbnail readback, which is safe to disable mid-session.
class RuangQuality {
  RuangQuality(FFI ffi) : _monitor = ffi.qualityMonitorModel;

  final QualityMonitorModel _monitor;
  Timer? _recovery;
  bool _enabled = false;
  bool _paused = false;

  bool get enabled => _enabled;
  bool get allowPreview => !_paused;

  void enable(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    if (value) {
      _monitor.addListener(_sample);
    } else {
      _monitor.removeListener(_sample);
      _recovery?.cancel();
      _recovery = null;
      _paused = false;
    }
  }

  void _sample() {
    final delay = int.tryParse(_monitor.data.delay ?? '');
    if (delay == null || delay < 0) return;
    if (delay >= 180) _paused = true;
    if (!_paused) return;
    if (delay > 100) {
      _recovery?.cancel();
      _recovery = null;
      return;
    }
    _recovery ??= Timer(const Duration(seconds: 5), () {
      _paused = false;
      _recovery = null;
    });
  }

  void clear() => enable(false);
  void dispose() => clear();
}
