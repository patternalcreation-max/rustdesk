import 'package:flutter/foundation.dart';

import 'ruang_navigation.dart' show RuangApp;

/// Window numbers are display labels. Only the current host token identifies
/// a window, and the host can replace it even while the bar is open.
class RuangQuickApps extends ChangeNotifier {
  List<RuangApp> _apps = const [];
  List<RuangApp> get apps => _apps;
  List<RuangApp> _latest = const [];
  // Collapsing hides tap targets without throwing away the observed MRU.
  // Matching a field still requires a fresh host focus response.
  String? labelFor(String? token,int display) => _latest
      .where((app)=>app.token==token && app.display==display).firstOrNull?.label;
  bool matches(String? token, int display, RegExp allowed) =>
      _latest.any((app) =>
          app.token == token &&
          app.display == display &&
          allowed.hasMatch(app.label));
  bool _collapsed = false;
  bool _interacting = false;
  bool _disposed = false;
  int _revision = 0;

  /// Discard a windows reply started before a newer activation or observation.
  int get revision => _revision;
  String? _active;
  String? get active => _active;
  RuangApp? _opening;
  String? get pending => _opening?.token;
  bool get busy => _opening != null;

  void populate(List<RuangApp> windows, String? front) {
    if (busy) return;
    _collapsed = false;
    // Stable IDs keep the shelf in place across host token rotations. Keep
    // the legacy token namespace separate from presentation IDs.
    (bool, String) key(RuangApp app) =>
        (app.windowId != null, app.windowId ?? app.token);
    final fresh = {for (final item in windows) key(item): item};
    final stable = <RuangApp>[];
    for (final old in _latest) {
      final app = fresh.remove(key(old));
      if (app == null) continue;
      // A routine refresh should not cancel a tap on an unchanged window.
      final unchanged = app.token == old.token &&
          app.display == old.display &&
          app.label == old.label &&
          app.minimized == old.minimized;
      stable.add(unchanged ? old : app);
    }
    _observe([...stable, ...fresh.values], front);
  }

  void _observe(List<RuangApp> order, String? front) {
    final index = order.indexWhere((app) => app.token == front);
    _active = index < 0 ? null : front;
    if (index > 0) order.insert(0, order.removeAt(index));
    _latest = List.unmodifiable(order);
    if (!_interacting && !_collapsed) _apps = _latest;
    _revision++;
    notifyListeners();
  }

  /// Keep positions fixed through the last pointer and any scroll momentum.
  /// The latest snapshot still invalidates stale tap targets immediately.
  void setInteracting(bool active) {
    if (_disposed || active == _interacting) return;
    _interacting = active;
    if (active || busy || _collapsed || identical(_apps, _latest)) return;
    _apps = _latest;
    notifyListeners();
  }

  bool begin(RuangApp app) {
    if (busy ||
        !_apps.any((item) => identical(item, app)) ||
        !_latest.any((item) => identical(item, app))) {
      return false;
    }
    _opening = app;
    _revision++;
    notifyListeners();
    return true;
  }

  void complete(RuangApp app, bool success) {
    if (!identical(_opening, app)) return;
    _opening = null;
    _observe(_latest.toList(), success ? app.token : null);
  }

  void foreground(String token) {
    if (busy || token == _active) return;
    _observe(_latest.toList(), token);
  }

  void collapse() {
    if (busy) return;
    _revision++;
    _collapsed = true;
    _interacting = false;
    _apps = const [];
    notifyListeners();
  }

  void clear() {
    _collapsed = false;
    _revision++;
    _interacting = false;
    _apps = _latest = const [];
    _active = null;
    _opening = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
