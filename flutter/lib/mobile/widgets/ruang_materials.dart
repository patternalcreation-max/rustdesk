import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' show versionCmp;
import 'package:flutter_hbb/generated_bridge.dart'
    if (dart.library.html) 'package:flutter_hbb/web/bridge.dart'
    show EventToUI_Event;
import 'package:flutter_hbb/models/file_model.dart';
import 'package:flutter_hbb/models/platform_model.dart' show bind;
import 'package:flutter_hbb/utils/download_paths.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';

import 'ruang_dock.dart' show dockLabel;
import 'ruang_image_paste.dart' show RuangImagePaste;
import 'ruang_link.dart' show RuangLink, RuangReply, RuangPin;
import 'ruang_pasteboard_stub.dart'
    if (dart.library.ffi) 'ruang_pasteboard.dart';

part 'ruang_material_capture.dart';
part '../ruang/snip_overlay.dart';
part 'ruang_material_copy.dart';
part 'ruang_material_drop.dart';
part 'ruang_material_text.dart';

const _ink = Color(0xff171920);
const _tile = Color(0xff242730);
const _accent = Color(0xffb9b5ff);
const _muted = Color(0xffc2c5d2);

/// One owner per remote page. No draft, selection or command is global.
class RuangMaterials {
  RuangMaterials({
    required this.peerId,
    required this.canInsert,
    required this.insert,
    required this.frame,
    required this.canCapture,
    required this.canTransfer,
    this.forceRelay,
    this.canReadClipboard,
    this.clipboardLink,
    this.cropDisplay,
    this.readClipboardImage = readRuangClipboardPng,
    this.canInsertMultiline,
    this.manualTarget,
    this.displayToken,
    this.stageImage,
    this.canStageImage,
    this.onEdit,
  });

  final VoidCallback? onEdit;

  final String peerId;
  final bool? forceRelay;
  final bool Function() canInsert, canCapture, canTransfer;
  final bool Function()? canReadClipboard, canInsertMultiline, manualTarget;
  final RuangLink? clipboardLink;
  final ({int display, Rect screen})? Function()? cropDisplay;
  final FutureOr<Uint8List?> Function(int maxBytes) readClipboardImage;
  final Object? Function()? displayToken;
  final bool Function(Uint8List)? stageImage;
  final bool Function()? canStageImage;
  final Future<bool> Function(String) insert;
  final ui.Image? Function() frame;

  final _drafts = <TextEditingValue>[TextEditingValue.empty];
  int _index = 0;
  final _history = <String>[];
  RawDialogRoute<bool>? _route;
  _DropSession? _drop;
  bool _disposed = false;

  bool get hasDrafts => _drafts.any((value) => value.text.isNotEmpty);
  bool get active => _route != null;
  bool get busy => active;
  bool get transferring => _drop?.sending == true;
  bool get _mayRead => (canReadClipboard ?? canInsert)();

  Future<bool> _present(BuildContext context, Widget child) async {
    if (_disposed || active || !context.mounted) return false;
    final navigator = Navigator.of(context);
    final route = RawDialogRoute<bool>(
      barrierDismissible: false,
      transitionDuration: Duration.zero,
      barrierColor: Colors.black45,
      pageBuilder: (context, _, __) => SafeArea(
        child: Theme(
          data: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorSchemeSeed: _accent,
            splashFactory: NoSplash.splashFactory,
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                foregroundColor: _ink,
                backgroundColor: _accent,
                minimumSize: const Size(76, 44),
              ),
            ),
          ),
          child: child,
        ),
      ),
    );
    _route = route;
    try {
      unawaited(navigator.push(route));
      return await route.completed == true;
    } finally {
      if (_route == route) _route = null;
    }
  }

  Future<void> showDrafts(BuildContext context) async {
    await _present(context, _TextPanel(this, paste: false));
  }

  Future<void> showPaste(BuildContext context) async {
    await _present(context, _TextPanel(this, paste: true));
  }

  Future<void> showCopy(BuildContext context) async {
    final link = clipboardLink;
    if (_disposed || link == null || !_mayRead || !link.supports(512)) return;
    await _present(context, _CopyPanel(this, link, displayToken?.call()));
  }

  Future<bool> confirmDiscard(BuildContext context,
      {bool composer = false, bool reconnect = false}) async {
    if (!composer && (reconnect || !hasDrafts) && !transferring) return true;
    final consequences = [
      if (reconnect && composer)
        dockLabel('Your unsent text in Compose will be erased.',
            'Teks yang belum dikirim di Tulis akan terhapus.'),
      if (!reconnect && (hasDrafts || composer))
        dockLabel('All local drafts will be erased.',
            'Semua draf lokal akan terhapus.'),
      if (transferring)
        dockLabel('Quick Drop will stop. Check the PC for partial files.',
            'Quick Drop akan berhenti. Periksa sisa berkas di PC.'),
    ];
    return _present(
        context,
        AlertDialog(
          backgroundColor: _ink,
          title: Text(reconnect
              ? dockLabel('Reconnect?', 'Sambung lagi?')
              : dockLabel('Disconnect?', 'Putuskan sesi?')),
          content: Text(consequences.join(' ')),
          actions: [
            TextButton(
                onPressed: _dismiss, child: Text(dockLabel('Cancel', 'Batal'))),
            FilledButton(
                onPressed: () => _dismiss(true),
                child: Text(reconnect
                    ? dockLabel('Reconnect', 'Sambung lagi')
                    : dockLabel('Disconnect', 'Putuskan'))),
          ],
        ));
  }

  Future<void> showCapture(BuildContext context) async {
    if (active || _disposed || !context.mounted) return;
    final image = canCapture() ? frame()?.clone() : null;
    try {
      await _present(context, _CapturePanel(this, image, displayToken?.call()));
    } finally {
      image?.dispose();
    }
  }

  Future<void> showQuickDrop(BuildContext context) async {
    if (active || _disposed || !context.mounted) return;
    await _present(context, _DropPanel(this));
  }

  void _dismiss([bool value = false]) {
    final route = _route;
    if (route?.isCurrent == true) route!.navigator?.pop(value);
  }

  /// Disconnect and backgrounding revoke targets and discard transient media.
  void stop() {
    _history.clear();
    final route = _route;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
    _drop?.dispose();
    _drop = null;
  }

  void dispose() {
    _disposed = true;
    stop();
    _drafts.clear();
  }
}

class _Panel extends StatelessWidget {
  const _Panel(this.title, this.content,
      {required this.close,
      this.wide = false,
      this.leading,
      this.actions = const []});
  final String title;
  final Widget content;
  final bool wide;
  final VoidCallback close;
  final Widget? leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        backgroundColor: _ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: wide ? 1180 : 640,
            maxHeight: wide ? 940 : 500,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
            child: Column(children: [
              Row(children: [
                if (leading != null) leading!,
                Expanded(
                    child: Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w600))),
                ...actions,
                IconButton(
                    tooltip: dockLabel('Close', 'Tutup'),
                    onPressed: close,
                    icon: const Icon(Icons.close_rounded)),
              ]),
              const SizedBox(height: 5),
              Expanded(child: content),
            ]),
          ),
        ),
      );
}

Widget _notice(String message) => Semantics(
      liveRegion: true,
      child: Text(message, style: const TextStyle(color: _muted, height: 1.35)),
    );
