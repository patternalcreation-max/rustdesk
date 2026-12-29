import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'ruang_navigation.dart' show RuangApp;

/// A persisted identity for a shelf slot. `windowId` is preferred when the
/// host provides one. The token is retained as a fallback for older hosts.
class RuangAppPin {
  const RuangAppPin({this.windowId, this.token})
      : assert(windowId != null || token != null);

  final String? windowId;
  final String? token;

  String get identityKey => windowId ?? token!;
  String get key => identityKey;
  String get identity => identityKey;

  Map<String, String> toJson() => <String, String>{
        if (windowId != null) 'windowId': windowId!,
        if (token != null) 'token': token!,
      };

  factory RuangAppPin.fromJson(Map<String, dynamic> json) {
    final windowId = _valid(json['windowId']);
    final token = _valid(json['token']);
    if (windowId == null && token == null) {
      throw const FormatException('A pin needs a windowId or token');
    }
    return RuangAppPin(windowId: windowId, token: token);
  }

  static RuangAppPin? tryFromJson(Object? value) {
    if (value is! Map) return null;
    try {
      return RuangAppPin.fromJson(Map<String, dynamic>.from(value));
    } on FormatException {
      return null;
    }
  }

  static List<RuangAppPin> decode(String value) {
    if (value.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(value);
      if (decoded is! List) return const [];
      return decoded
          .map(RuangAppPin.tryFromJson)
          .whereType<RuangAppPin>()
          .take(RuangQuickApps.maxSlots)
          .toList(growable: false);
    } on FormatException {
      return const [];
    } on TypeError {
      return const [];
    }
  }

  static String encode(Iterable<RuangAppPin> pins) => jsonEncode(
        pins.take(RuangQuickApps.maxSlots).map((pin) => pin.toJson()).toList(),
      );

  static String? _valid(Object? value) {
    if (value is! String) return null;
    final result = value.trim();
    return result.isEmpty ? null : result;
  }

  @override
  bool operator ==(Object other) =>
      other is RuangAppPin &&
      other.windowId == windowId &&
      other.token == token;

  @override
  int get hashCode => Object.hash(windowId, token);
}

/// A fixed visible shelf position. A slot with a pin and no app is an
/// unavailable placeholder that can be filled by a later host refresh.
class RuangAppSlot {
  const RuangAppSlot({required this.index, this.pin, this.app});

  final int index;
  final RuangAppPin? pin;
  final RuangApp? app;

  bool get available => app != null;
  bool get isPlaceholder => pin != null && app == null;
  bool get empty => pin == null && app == null;
  String? get identityKey =>
      pin?.identityKey ?? (app == null ? null : app!.windowId ?? app!.token);
}

/// Stable app shelf state. Foreground observations update the active marker
/// only. Slot order changes only when pins or the host's unpinned list change.
class RuangQuickApps extends ChangeNotifier {
  static const maxSlots = 4;

  RuangQuickApps({
    Iterable<RuangAppPin> pins = const [],
    this.onPinsChanged,
  }) : _pins = _capPins(pins) {
    _slots = List<RuangAppSlot>.generate(
      maxSlots,
      (index) => RuangAppSlot(index: index),
      growable: false,
    );
  }

  final ValueChanged<List<RuangAppPin>>? onPinsChanged;
  List<RuangAppPin> _pins;
  List<RuangAppPin> get pins => List.unmodifiable(_pins);

  List<RuangApp> _apps = const [];
  List<RuangApp> get apps => _apps;
  late List<RuangAppSlot> _slots;
  List<RuangAppSlot>? _heldSlots;
  List<RuangAppSlot> get slots =>
      List.unmodifiable(_heldSlots ?? _slots);
  List<RuangAppSlot> get appSlots => slots;

  List<RuangApp> _latest = const [];
  bool _collapsed = false;
  bool _interacting = false;
  bool _disposed = false;
  int _revision = 0;

  /// Matching a field still requires a fresh host focus response.
  String? labelFor(String? token, int display) => _latest
      .where((app) => app.token == token && app.display == display)
      .firstOrNull
      ?.label;

  bool matches(String? token, int display, RegExp allowed) => _latest.any(
        (app) =>
            app.token == token &&
            app.display == display &&
            allowed.hasMatch(app.label),
      );

  /// Discard a windows reply started before a newer activation or observation.
  int get revision => _revision;
  String? _active;
  String? get active => _active;
  RuangApp? _opening;
  RuangApp? get pendingApp => _opening;
  String? get pending => _opening?.token;
  bool get busy => _opening != null;

  bool get hasMissingPins => _slots.any((slot) => slot.isPlaceholder);

  /// The current foreground window, including one that is outside the four
  /// visible shelf slots. The More/session-tools menu uses this to pin the
  /// active app without depending on the shelf being able to display it.
  RuangApp? get activeApp {
    final token = _active;
    if (token == null) return null;
    return _firstWhereOrNull(_latest, (app) => app.token == token);
  }

  bool isPinned(RuangApp app) {
    final current = _firstWhereOrNull(
      _latest,
      (item) => identical(item, app) || _appKey(item) == _appKey(app),
    );
    return current != null && _pins.any((pin) => pin.matches(current));
  }

  bool canTogglePin(RuangApp app) =>
      !_disposed &&
      _firstWhereOrNull(
            _latest,
            (item) => identical(item, app) || _appKey(item) == _appKey(app),
          ) !=
          null &&
      (isPinned(app) || _pins.length < maxSlots);

  void populate(List<RuangApp> windows, String? front) {
    _collapsed = false;
    final previous = <String, RuangApp>{
      for (final app in _latest) _appKey(app): app,
    };
    final fresh = <String, RuangApp>{};
    for (final app in windows) {
      final old = previous[_appKey(app)];
      fresh[_appKey(app)] = old != null && _sameApp(old, app) ? old : app;
    }
    _latest = List.unmodifiable(fresh.values);
    _active = _latest.any((app) => app.token == front) ? front : null;

    // A pending activation owns the visible shelf until its presentation
    // barrier completes. Keep the fresh host snapshot for that completion,
    // while leaving the rendered slots and tap targets untouched.
    if (busy) return;
    _rebuildSlotsFromLatest();
    _revision++;
    if (!_interacting && !_collapsed) _apps = _slotApps();
    notifyListeners();
  }

  void _rebuildSlotsFromLatest() {
    if (_pins.isEmpty) {
      _slots = _fixedSlots(_latest.take(maxSlots).toList(), const []);
    } else {
      final used = <String>{};
      final resolved = <RuangAppSlot>[];
      for (final pin in _pins) {
        final app = _resolvePin(pin, used);
        if (app != null) used.add(_appKey(app));
        resolved.add(RuangAppSlot(index: resolved.length, pin: pin, app: app));
      }
      for (final app in _latest) {
        if (resolved.length >= maxSlots || used.contains(_appKey(app)))
          continue;
        resolved.add(RuangAppSlot(index: resolved.length, app: app));
        used.add(_appKey(app));
      }
      _slots = List<RuangAppSlot>.generate(
        maxSlots,
        (index) => index < resolved.length
            ? resolved[index]
            : RuangAppSlot(index: index),
        growable: false,
      );
    }
  }

  List<RuangAppSlot> _fixedSlots(List<RuangApp> apps, List<RuangAppPin> pins) =>
      List<RuangAppSlot>.generate(
        maxSlots,
        (index) => RuangAppSlot(
          index: index,
          app: index < apps.length ? apps[index] : null,
          pin: index < pins.length ? pins[index] : null,
        ),
        growable: false,
      );

  List<RuangApp> _slotApps() => List.unmodifiable(
        _slots.map((slot) => slot.app).whereType<RuangApp>(),
      );

  /// Keep positions fixed through the last pointer and any scroll momentum.
  void setInteracting(bool active) {
    if (_disposed || active == _interacting) return;
    final held = _heldSlots;
    if (active) {
      _heldSlots = List<RuangAppSlot>.from(_slots, growable: false);
    } else if (!busy) {
      _heldSlots = null;
    }
    _interacting = active;
    if (active || busy || _collapsed) return;
    final current = _slotApps();
    final slotsChanged = held != null && !_sameSlots(held, _slots);
    if (!slotsChanged && listEquals(_apps, current)) return;
    _apps = current;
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
    if (success) _active = app.token;
    _rebuildSlotsFromLatest();
    if (!_interacting) _heldSlots = null;
    if (!_interacting && !_collapsed) _apps = _slotApps();
    _revision++;
    notifyListeners();
  }

  void foreground(String token) {
    if (busy || token == _active) return;
    _active = _latest.any((app) => app.token == token) ? token : null;
    _revision++;
    notifyListeners();
  }

  bool togglePin(RuangApp app) {
    final current =
        _firstWhereOrNull(_latest, (item) => identical(item, app)) ??
            _firstWhereOrNull(_latest, (item) => _appKey(item) == _appKey(app));
    if (current == null) return false;
    final index = _pins.indexWhere((pin) => pin.matches(current));
    if (index >= 0) {
      _pins = List<RuangAppPin>.from(_pins)..removeAt(index);
    } else {
      if (_pins.length >= maxSlots) return false;
      _pins = List<RuangAppPin>.from(_pins)
        ..add(RuangAppPin(windowId: current.windowId, token: current.token));
    }
    onPinsChanged?.call(List.unmodifiable(_pins));
    _rebuildFromLatest();
    return true;
  }

  bool unpinSlot(int index) {
    if (_disposed || index < 0 || index >= _slots.length) return false;
    final slot = _slots[index];
    final pin = slot.pin;
    if (pin == null || slot.app != null) return false;
    final next = List<RuangAppPin>.from(_pins)..remove(pin);
    if (next.length == _pins.length) return false;
    _pins = next;
    onPinsChanged?.call(List.unmodifiable(_pins));
    _rebuildFromLatest();
    return true;
  }

  bool clearMissingPins({bool persist = true}) {
    if (_disposed) return false;
    final next = _pins
        .where((pin) =>
            _firstWhereOrNull(_latest, (app) => pin.matches(app)) != null)
        .toList();
    if (next.length == _pins.length) return false;
    _pins = next;
    if (persist) onPinsChanged?.call(List.unmodifiable(_pins));
    _rebuildFromLatest();
    return true;
  }

  bool clearPins({bool persist = true}) {
    if (_disposed || _pins.isEmpty) return false;
    _pins = const [];
    if (persist) onPinsChanged?.call(const []);
    _rebuildFromLatest();
    return true;
  }

  void _rebuildFromLatest() {
    final front = _active;
    final windows = _latest.toList(growable: false);
    populate(windows, front);
  }

  void collapse() {
    if (busy) return;
    _revision++;
    _collapsed = true;
    _interacting = false;
    _heldSlots = null;
    _apps = const [];
    notifyListeners();
  }

  void clear() {
    _collapsed = false;
    _revision++;
    _interacting = false;
    _heldSlots = null;
    _apps = _latest = const [];
    _slots = List<RuangAppSlot>.generate(
      maxSlots,
      (index) => RuangAppSlot(index: index),
      growable: false,
    );
    _active = null;
    _opening = null;
    notifyListeners();
  }

  String _appKey(RuangApp app) =>
      app.windowId == null ? 'token:${app.token}' : 'window:${app.windowId}';

  bool _sameSlots(List<RuangAppSlot> first, List<RuangAppSlot> second) {
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      final a = first[index], b = second[index];
      if (a.index != b.index || a.pin != b.pin) return false;
      if (a.app == null || b.app == null) {
        if (a.app != null || b.app != null) return false;
      } else if (!_sameApp(a.app!, b.app!)) {
        return false;
      }
    }
    return true;
  }

  static List<RuangAppPin> _capPins(Iterable<RuangAppPin> source) {
    final result = <RuangAppPin>[];
    for (final pin in source) {
      if (!result.any((old) => _samePin(old, pin))) result.add(pin);
      if (result.length == maxSlots) break;
    }
    return result;
  }

  bool _sameApp(RuangApp old, RuangApp next) =>
      old.token == next.token &&
      old.display == next.display &&
      old.label == next.label &&
      old.minimized == next.minimized;

  RuangApp? _resolvePin(RuangAppPin pin, Set<String> used) {
    if (pin.windowId != null) {
      final byWindowId = _firstWhereOrNull(
        _latest,
        (app) =>
            app.windowId == pin.windowId && !used.contains(_appKey(app)),
      );
      if (byWindowId != null) return byWindowId;
    }
    return _firstWhereOrNull(
      _latest,
      (app) =>
          pin.token != null &&
          app.token == pin.token &&
          !used.contains(_appKey(app)),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The active-app pin control shared by the session-tools More menu. It
/// listens to [quickApps] so the title and icon change immediately after a
/// persisted pin toggle.
class RuangActiveAppPinTile extends StatelessWidget {
  const RuangActiveAppPinTile({
    super.key,
    required this.quickApps,
    required this.canUse,
    required this.label,
  });

  final RuangQuickApps quickApps;
  final bool Function() canUse;
  final String Function(String english, String indonesian) label;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: quickApps,
        builder: (context, _) {
          final app = quickApps.activeApp;
          final pinned = app != null && quickApps.isPinned(app);
          final enabled = app != null &&
              canUse() &&
              !quickApps.busy &&
              quickApps.canTogglePin(app);
          return ListTile(
            key: const ValueKey('ruang-more-active-pin'),
            enabled: enabled,
            leading: Icon(pinned
                ? Icons.push_pin_rounded
                : Icons.push_pin_outlined),
            title: Text(label(
                pinned ? 'Unpin active app' : 'Pin active app',
                pinned
                    ? 'Lepas sematan aplikasi aktif'
                    : 'Sematkan aplikasi aktif')),
            subtitle: Text(
                app?.label ?? label('No active app', 'Tidak ada aplikasi aktif')),
            onTap: !enabled ? null : () => quickApps.togglePin(app),
          );
        },
      );
}

T? _firstWhereOrNull<T>(Iterable<T> items, bool Function(T item) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}

extension on RuangAppPin {
  bool matches(RuangApp app) {
    if (windowId != null && app.windowId != null && windowId == app.windowId) {
      return true;
    }
    return token != null && token == app.token;
  }
}

bool _samePin(RuangAppPin first, RuangAppPin second) {
  if (first.windowId != null &&
      second.windowId != null &&
      first.windowId == second.windowId) {
    return true;
  }
  return first.token != null &&
      second.token != null &&
      first.token == second.token;
}
