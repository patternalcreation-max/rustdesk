part of 'ruang_materials.dart';

/// Reject oversized images before decoding and keep clipboard previews out
/// of the process-wide ImageCache.
Future<ui.Image> _clipboardFrame(Uint8List png) async {
  final header = ByteData.sublistView(png);
  if (png.length < 45 ||
      png.length > RuangImagePaste.maxBytes ||
      header.getUint32(0) != 0x89504e47 ||
      header.getUint32(4) != 0x0d0a1a0a ||
      header.getUint32(8) != 13 ||
      header.getUint32(12) != 0x49484452 ||
      header.getUint32(png.length - 12) != 0 ||
      header.getUint32(png.length - 8) != 0x49454e44 ||
      header.getUint32(png.length - 4) != 0xae426082) {
    throw const FormatException('Invalid clipboard PNG');
  }
  final w = header.getUint32(16), h = header.getUint32(20);
  if (w < 1 || h < 1 || w > 8192 || h > 8192 || w * h > 16777216) {
    throw const FormatException('Invalid PNG dimensions');
  }
  final codec = await ui.instantiateImageCodec(png);
  try {
    if (codec.frameCount != 1) throw const FormatException('Animated PNG');
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

Widget _clipboardPicture(ui.Image image) => ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: _tile,
        child: Semantics(
          image: true,
          label: dockLabel('Image preview', 'Pratinjau gambar'),
          child: RawImage(image: image, fit: BoxFit.contain),
        ),
      ),
    );

Future<Uint8List?> _readTicket(
    RuangLink link, RuangReply info, bool Function() valid,
    {ValueChanged<double>? progress}) async {
  final ticket = info['ticket'], kind = info['kind'], size = info['size'];
  if (ticket is! String ||
      !RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
          .hasMatch(ticket) ||
      (kind != 'text' && kind != 'png') ||
      size is! int ||
      size < 1 ||
      size > RuangImagePaste.maxBytes) {
    return null;
  }

  // Leave room for base64 and the session's 16 KiB JSON reply limit.
  const chunk = 12000;
  final count = (size + chunk - 1) ~/ chunk;
  final bytes = Uint8List(size);
  for (int start = 0; start < count; start += 3) {
    if (!valid()) return null;
    final replies = await Future.wait<RuangReply?>([
      for (var i = start; i < start + 3 && i < count; i++)
        link.request('readcopy', {'ticket': ticket, 'index': i}),
    ]);
    if (!valid()) return null;
    for (var j = 0; j < replies.length; j++) {
      final index = start + j, reply = replies[j];
      final data = reply?['data'];
      final offset = index * chunk;
      final end = index + 1 == count ? size : offset + chunk;
      if (reply?['index'] is! int ||
          reply?['index'] != index ||
          data is! String ||
          data.length != ((end - offset + 2) ~/ 3) * 4) {
        return null;
      }
      final part = base64Decode(data);
      if (part.length != end - offset) return null;
      bytes.setRange(offset, end, part);
    }
    progress?.call((start + replies.length) / count);
  }
  return valid() ? bytes : null;
}

class _CopyPanel extends StatefulWidget {
  const _CopyPanel(this.owner, this.link, this.target);
  final RuangMaterials owner;
  final RuangLink link;
  final Object? target;

  @override
  State<_CopyPanel> createState() => _CopyPanelState();
}

class _CopyPanelState extends State<_CopyPanel> {
  late final int _epoch;
  double? _progress;
  String? _text;
  Uint8List? _png;
  ui.Image? _frame;
  bool _pending = true;
  bool _copied = false;

  RuangMaterials get owner => widget.owner;
  bool get _live =>
      mounted &&
      owner._route?.isCurrent == true &&
      owner._mayRead &&
      widget.link.epoch == _epoch &&
      widget.link.supports(512) &&
      widget.target == owner.displayToken?.call();

  @override
  void initState() {
    super.initState();
    _epoch = widget.link.epoch;
    unawaited(_read());
  }

  @override
  void dispose() {
    _frame?.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    try {
      if (!_live) return;
      final info = await widget.link.request('copy');
      if (!_live || info == null) return;
      final kind = info['kind'];
      final bytes = await _readTicket(widget.link, info, () => _live,
          progress: (v) => setState(() => _progress = v));
      if (!_live || bytes == null) return;
      if (kind == 'text') {
        final text = utf8.decode(bytes);
        if (text.isNotEmpty && !text.contains('\x00')) _text = text;
      } else {
        final frame = await _clipboardFrame(bytes);
        if (!_live) {
          frame.dispose();
          return;
        }
        _frame = frame;
        _png = bytes;
      }
    } catch (_) {
      // No fallback to a previous selection or to either system clipboard.
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  Future<void> _copy() async {
    if (_pending || _copied) return;
    if (!_live) {
      if (mounted) setState(() {});
      return;
    }
    setState(() => _pending = true);
    try {
      if (_png != null) {
        _copied = await const MethodChannel('ruang/ipad')
                .invokeMethod<bool>('copyPng', _png) ==
            true;
      } else if (_text != null && Platform.isIOS) {
        _copied = await copyRuangLocalText(utf8.encode(_text!));
      } else if (_text != null) {
        await Clipboard.setData(ClipboardData(text: _text!));
        _copied = true;
      }
    } catch (_) {
      _copied = false;
    } finally {
      if (mounted) {
        setState(() {
          _pending = false;
          _text = null;
          _png = null;
          _frame?.dispose();
          _frame = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = dockLabel;
    final frame = _frame;
    final text = _text;
    final preview = text != null && text.length > 4096
        ? String.fromCharCodes(text.runes.take(4096))
        : text;
    Widget content;
    if (_pending) {
      content = Center(child: LinearProgressIndicator(value: _progress));
    } else if (_copied || !_live || (text == null && frame == null)) {
      content = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Flexible(
            child: SingleChildScrollView(
                child: _notice(_copied
                    ? l('Copied to iPad.', 'Disalin ke iPad.')
                    : l('Could not copy. Select text or an image on the PC (up to 8 MiB) and try again.',
                        'Gagal menyalin. Pilih teks atau gambar di PC (maks. 8 MiB) lalu coba lagi.')))),
        const SizedBox(height: 12),
        FilledButton(
            onPressed: owner._dismiss, child: Text(l('Done', 'Selesai'))),
      ]);
    } else {
      content =
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            child: frame != null
                ? _clipboardPicture(frame)
                : Container(
                    decoration: BoxDecoration(
                        color: _tile, borderRadius: BorderRadius.circular(16)),
                    padding: const EdgeInsets.all(14),
                    child: SingleChildScrollView(child: Text(preview!)),
                  )),
        const SizedBox(height: 10),
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _notice(frame != null
                  ? 'PNG · ${frame.width} × ${frame.height}'
                  : preview != text
                      ? l('Preview shortened. Copies all text.',
                          'Pratinjau singkat. Semua teks akan disalin.')
                      : l('Selected text', 'Teks terpilih')),
              FilledButton.icon(
                onPressed: _copy,
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: Text(l('Copy to iPad', 'Salin ke iPad')),
              ),
            ]),
      ]);
    }
    return _Panel(l('PC selection', 'Pilihan di PC'), content,
        close: owner._dismiss);
  }
}
