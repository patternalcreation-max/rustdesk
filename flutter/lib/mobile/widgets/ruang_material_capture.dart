part of 'ruang_materials.dart';

/// The preview lays out an unpanned copy of the original frame. Its bounds,
/// not the remote viewport or the device pixel ratio, determine the crop.
class RuangCrop {
  static Rect? physical(Rect screen, Rect crop, Size frame) {
    if (!screen.isFinite ||
        screen.isEmpty ||
        !frame.isFinite ||
        frame.isEmpty ||
        !crop.isFinite ||
        crop.isEmpty ||
        crop.left < 0 ||
        crop.top < 0 ||
        crop.right > frame.width ||
        crop.bottom > frame.height) return null;
    final local = pixels(Offset.zero & frame, crop, screen.size);
    if (local.isEmpty ||
        local.width > 8192 ||
        local.height > 8192 ||
        local.width * local.height > 16777216) return null;
    return local.shift(screen.topLeft);
  }

  static Rect pixels(Rect picture, Rect box, Size image) {
    final area = picture.intersect(box);
    if (area.isEmpty || picture.isEmpty || image.isEmpty) return Rect.zero;
    double x(double v) =>
        ((v - picture.left) * image.width / picture.width).roundToDouble();
    double y(double v) =>
        ((v - picture.top) * image.height / picture.height).roundToDouble();
    return Rect.fromLTRB(
        x(area.left), y(area.top), x(area.right), y(area.bottom));
  }

  static Future<Uint8List> png(ui.Image frame, Rect source) =>
      _render(frame, source, const []);
  static Future<Uint8List> _render(
      ui.Image frame, Rect source, List<_Mark> marks) async {
    if (source.isEmpty ||
        source.width * source.height > 16777216 ||
        source.left < 0 ||
        source.top < 0 ||
        source.right > frame.width ||
        source.bottom > frame.height ||
        source.width > 8192 ||
        source.height > 8192) {
      throw const FormatException('Invalid crop');
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(frame, source, Offset.zero & source.size,
        Paint()..filterQuality = FilterQuality.none);
    _drawMarks(canvas, Offset.zero & source.size, source.size, marks);
    final picture = recorder.endRecording();
    try {
      final image =
          await picture.toImage(source.width.toInt(), source.height.toInt());
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null || bytes.lengthInBytes > 32 * 1024 * 1024) {
          throw const FormatException('PNG unavailable');
        }
        return bytes.buffer
            .asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}

class _CapturePanel extends StatefulWidget {
  const _CapturePanel(this.owner, this.frame, this.token);
  final RuangMaterials owner;
  final ui.Image? frame;
  final Object? token;

  @override
  State<_CapturePanel> createState() => _CapturePanelState();
}

/// Draw previews directly so private screenshots never enter Flutter's
/// process-wide ImageCache.
class _FramePainter extends CustomPainter {
  const _FramePainter(this.image, this.source, this.selection,
      [this.marks = const []]);
  final List<_Mark> marks;
  final ui.Image image;
  final Rect source;
  final Rect? selection;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final fitted = applyBoxFit(BoxFit.contain, source.size, size).destination;
    canvas.drawImageRect(
        image,
        source,
        Alignment.center.inscribe(fitted, bounds),
        Paint()..filterQuality = FilterQuality.low);
    _drawMarks(
        canvas, Alignment.center.inscribe(fitted, bounds), source.size, marks);
    final box = selection;
    if (box == null) return;
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds)
      ..addRect(box);
    canvas.drawPath(mask, Paint()..color = Colors.black54);
    canvas.drawRect(
        box,
        Paint()
          ..color = _accent
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_FramePainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.source != source ||
      oldDelegate.selection != selection ||
      oldDelegate.marks != marks;
}

class _CapturePanelState extends State<_CapturePanel> {
  RuangMaterials get owner => widget.owner;
  bool get _valid =>
      mounted &&
      owner._route?.isCurrent == true &&
      owner.canCapture() &&
      widget.token == owner.displayToken?.call();
  final _channel = const MethodChannel('ruang/ipad');
  Rect? _selection;
  Offset? _start;
  int? _pointer;
  Uint8List? _png;
  ui.Image? _native;
  List<_Mark> _marks = const [];
  bool _editing = false;
  @override
  void dispose() {
    _native?.dispose();
    super.dispose();
  }

  Future<void> _hostPreview(Rect source) async {
    final info = owner.cropDisplay?.call();
    final link = owner.clipboardLink;
    final image = widget.frame;
    if (info == null || link == null || image == null)
      throw const FormatException();
    final crop = RuangCrop.physical(info.screen, source,
        Size(image.width.toDouble(), image.height.toDouble()));
    if (crop == null) throw const FormatException();
    final epoch = link.epoch;
    bool live() =>
        _valid &&
        link.epoch == epoch &&
        link.canSnip &&
        owner.cropDisplay?.call() == info;
    final result = await link.request('snip_capture', {
      'display': info.display,
      'x': crop.left.toInt(),
      'y': crop.top.toInt(),
      'w': crop.width.toInt(),
      'h': crop.height.toInt()
    });
    if (!live() || result == null || result['kind'] != 'png')
      throw const FormatException();
    final png = await _readTicket(link, result, live);
    if (!live() || png == null) throw const FormatException();
    final preview = await _clipboardFrame(png);
    if (!live() ||
        preview.width != crop.width ||
        preview.height != crop.height) {
      preview.dispose();
      throw const FormatException();
    }
    _native = preview;
    _png = png;
  }

  String? _message;
  bool _busy = false;
  bool _drop = false;

  Future<void> _act(String action, Rect source, {List<_Mark>? marks}) async {
    if (_busy || !_valid) {
      if (!_valid) owner._dismiss();
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (marks != null) {
        final result =
            await RuangCrop._render(_native ?? widget.frame!, source, marks);
        if (_valid) {
          _png = result;
          _marks = marks;
          _editing = false;
        }
      } else if (action == 'host') {
        await _hostPreview(source);
      } else if (action == 'preview') {
        final result = await RuangCrop.png(widget.frame!, source);
        if (_valid) _png = result;
      } else {
        final ok = await _channel.invokeMethod<bool>(action, _png);
        _message = ok == true
            ? action == 'copyPng'
                ? dockLabel('Copied to iPad.', 'Disalin ke iPad.')
                : dockLabel('Shared PNG.', 'PNG dibagikan.')
            : dockLabel('Action cancelled.', 'Tindakan dibatalkan.');
      }
    } catch (_) {
      _message = dockLabel(
          'PNG unavailable. Select a smaller area or try again.',
          'PNG tidak tersedia. Pilih area lebih kecil atau coba lagi.');
    } finally {
      if (mounted) {
        if (!_valid) {
          owner._dismiss();
        } else {
          setState(() => _busy = false);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.frame;
    if (image == null || !_valid) {
      return _Panel(
          dockLabel('Capture', 'Potong'),
          _notice(dockLabel('Wait for a stable screen and check permission.',
              'Tunggu layar stabil dan periksa izin.')),
          close: owner._dismiss);
    }
    if (_drop) {
      final session = owner;
      final token = widget.token;
      return _DropPanel(owner,
          png: _png,
          valid: () =>
              session.canCapture() && session.displayToken?.call() == token);
    }
    final size = Size(image.width.toDouble(), image.height.toDouble());
    final source = _selection ?? (Offset.zero & size);
    final png = _png;
    final native = _native;
    final shown = native == null
        ? source
        : Rect.fromLTWH(
            0, 0, native.width.toDouble(), native.height.toDouble());
    if (_editing && png != null) {
      return _Panel(
          dockLabel('Mark up', 'Anotasi'),
          _RuangSnipOverlay(
              image: native ?? image,
              source: shown,
              initial: _marks,
              busy: _busy,
              message: _message,
              onCancel: () => setState(() {
                    _editing = false;
                    _message = null;
                  }),
              onDone: (marks) => _act('markup', shown, marks: marks)),
          close: owner._dismiss,
          wide: true);
    }
    final pc = owner.stageImage != null && owner.canStageImage?.call() == true;
    final title = png == null
        ? dockLabel('Drag to crop', 'Seret untuk memotong')
        : dockLabel('Preview PNG', 'Pratinjau PNG');
    return _Panel(
      '$title  ·  ${shown.width.toInt()} × ${shown.height.toInt()}',
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: png != null
              ? CustomPaint(
                  painter: _FramePainter(native ?? image, shown, null, _marks))
              : LayoutBuilder(builder: (context, limits) {
                  final fitted =
                      applyBoxFit(BoxFit.contain, size, limits.biggest)
                          .destination;
                  final rect = Alignment.center
                      .inscribe(fitted, Offset.zero & limits.biggest);
                  final scale = fitted.width / size.width;
                  final selection = Rect.fromLTWH(
                      rect.left + source.left * scale,
                      rect.top + source.top * scale,
                      source.width * scale,
                      source.height * scale);
                  return Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (event) {
                      if (_busy ||
                          _pointer != null ||
                          !rect.contains(event.localPosition)) {
                        return;
                      }
                      _pointer = event.pointer;
                      _start = event.localPosition;
                    },
                    onPointerMove: (event) {
                      if (_pointer != event.pointer || _start == null) return;
                      final box = Rect.fromPoints(_start!, event.localPosition);
                      final pixels = RuangCrop.pixels(rect, box, size);
                      if (!pixels.isEmpty) setState(() => _selection = pixels);
                    },
                    onPointerCancel: (e) {
                      if (e.pointer == _pointer) _pointer = null;
                    },
                    onPointerUp: (e) {
                      if (e.pointer == _pointer) _pointer = null;
                    },
                    child: CustomPaint(
                      painter:
                          _FramePainter(image, Offset.zero & size, selection),
                      size: limits.biggest,
                    ),
                  );
                }),
        ),
        const SizedBox(height: 8),
        if (_message != null) _notice(_message!),
        if (pc && png != null && png.length > RuangImagePaste.maxBytes)
          _notice(dockLabel('Choose a smaller crop for PC (8 MiB max).',
              'Pilih area lebih kecil untuk PC (maks. 8 MiB).')),
        if (_busy)
          const LinearProgressIndicator()
        else
          ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.4),
              child: SingleChildScrollView(
                  child:
                      Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                TextButton(
                  onPressed: () => setState(() {
                    if (png != null) {
                      _png = null;
                      _marks = const [];
                      _native?.dispose();
                      _native = null;
                    } else {
                      _selection = null;
                    }
                    _message = null;
                  }),
                  child: Text(png != null
                      ? dockLabel('Edit', 'Ubah')
                      : dockLabel('Full screen', 'Seluruh layar')),
                ),
                if (png == null && owner.cropDisplay?.call() != null)
                  OutlinedButton.icon(
                      onPressed: () => _act('host', source),
                      icon: const Icon(Icons.desktop_windows_rounded),
                      label: Text(dockLabel(
                          'Capture live on PC', 'Cuplik langsung di PC'))),
                if (png == null)
                  FilledButton(
                      onPressed: () => _act('preview', source),
                      child: Text(dockLabel('Preview', 'Pratinjau')))
                else ...[
                  TextButton.icon(
                      onPressed: () => setState(() {
                            _editing = true;
                            _message = null;
                          }),
                      icon: const Icon(Icons.draw_rounded),
                      label: Text(dockLabel('Mark up', 'Anotasi'))),
                  TextButton(
                      onPressed: () => _act('copyPng', source),
                      child: Text(dockLabel('Copy to iPad', 'Salin ke iPad'))),
                  TextButton(
                      onPressed: () => _act('sharePng', source),
                      child: Text(dockLabel('Share', 'Bagikan'))),
                  OutlinedButton(
                    onPressed: owner.canTransfer() && !owner.transferring
                        ? () {
                            if (_valid) setState(() => _drop = true);
                          }
                        : null,
                    child: const Text('Quick Drop'),
                  ),
                  if (pc && png.length <= RuangImagePaste.maxBytes)
                    FilledButton(
                      onPressed: () {
                        if (_valid &&
                            owner.canStageImage?.call() == true &&
                            owner.stageImage!(png)) {
                          owner._dismiss();
                        } else if (mounted) {
                          setState(() => _message = dockLabel(
                              'Check PC clipboard permission.',
                              'Periksa izin clipboard PC.'));
                        }
                      },
                      child: Text(dockLabel('Paste on PC…', 'Tempel di PC…')),
                    ),
                ],
              ]))),
      ]),
      close: owner._dismiss,
      wide: true,
    );
  }
}
