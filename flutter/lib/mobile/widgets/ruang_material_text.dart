part of 'ruang_materials.dart';

class _TextPanel extends StatefulWidget {
  const _TextPanel(this.owner, {required this.paste});
  final RuangMaterials owner;
  final bool paste;

  @override
  State<_TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<_TextPanel> {
  RuangMaterials get owner => widget.owner;
  final _editor = TextEditingController();
  final _focus = FocusNode();
  final _undo = UndoHistoryController();
  String? _preview;
  Uint8List? _png;
  ui.Image? _image;
  String? _status;
  bool _pending = false;
  bool _dispatched = false;
  bool _showHistory = false;
  bool _confirmClear = false;
  bool _checked = false;
  bool get _manual => owner.manualTarget?.call() == true;
  Object? _target;

  @override
  void initState() {
    super.initState();
    if (widget.paste) {
      _read();
    } else {
      _editor.value = owner._drafts[owner._index];
      _editor.addListener(_remember);
    }
  }

  void _remember() {
    if (!owner._disposed) owner._drafts[owner._index] = _editor.value;
  }

  @override
  void dispose() {
    _image?.dispose();
    _undo.dispose();
    _focus.dispose();
    _editor.dispose();
    super.dispose();
  }

  void _select(int index) {
    setState(() {
      owner._index = index;
      _editor.value = owner._drafts[index].copyWith(composing: TextRange.empty);
      _confirmClear = false;
      _preview = _status = null;
      _dispatched = false;
    });
    _focus.requestFocus();
  }

  void _previewText(String text) {
    _focus.unfocus();
    setState(() {
      _image?.dispose();
      _image = null;
      _png = null;
      _preview = text;
      _target = owner.displayToken?.call();
      _checked = false;
      _showHistory = _dispatched = false;
      _status = null;
    });
  }

  Future<void> _read() async {
    if (!owner._mayRead || _pending) return;
    setState(() => _pending = true);
    final target = owner.displayToken?.call();
    String? value;
    Uint8List? png;
    ui.Image? image;
    String? error;
    try {
      if (owner.canStageImage?.call() == true && owner.stageImage != null) {
        png = await owner.readClipboardImage(RuangImagePaste.maxBytes);
        if (!mounted || owner._route?.isCurrent != true) return;
        if (!owner._mayRead || target != owner.displayToken?.call()) {
          owner._dismiss();
          return;
        }
      }
      if (png == null) {
        value = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      } else {
        image = await _clipboardFrame(png);
      }
    } catch (_) {
      error = dockLabel('Allow paste and copy text or an image up to 8 MiB.',
          'Izinkan tempel dan salin teks atau gambar hingga 8 MiB.');
    }
    if (!mounted || owner._route?.isCurrent != true) {
      image?.dispose();
      return;
    }
    setState(() {
      _pending = false;
      if (owner._mayRead &&
          target == owner.displayToken?.call() &&
          (image != null || (value != null && value.isNotEmpty))) {
        _status = null;
        _preview = value;
        _image = image;
        _png = png;
        _target = target;
      } else {
        image?.dispose();
        _status = error ??
            dockLabel(
                'No clipboard content available. Allow paste or choose saved text.',
                'Papan klip tidak tersedia. Izinkan tempel atau pilih teks tersimpan.');
      }
    });
  }

  Widget _reviewImage(ui.Image image) {
    final l = dockLabel;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: _clipboardPicture(image)),
      const SizedBox(height: 10),
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _notice(_status ??
                l('Next, tap the PC field to paste.',
                    'Lalu ketuk kolom di PC untuk menempel.')),
            FilledButton(
              onPressed: _status != null
                  ? null
                  : () {
                      if (owner._route?.isCurrent != true) return;
                      if (owner._mayRead &&
                          _target == owner.displayToken?.call() &&
                          owner.canStageImage?.call() == true &&
                          owner.stageImage?.call(_png!) == true) {
                        owner._dismiss();
                      } else {
                        setState(() => _status = l(
                            'Check PC clipboard permission.',
                            'Periksa izin papan klip PC.'));
                      }
                    },
              child: Text(l('Paste on PC…', 'Tempel di PC…')),
            ),
          ]),
    ]);
  }

  String? _blocked(String text) {
    if (text.isEmpty) {
      return dockLabel('No text available.', 'Teks tidak tersedia.');
    }
    const limit = 60 * 1024;
    if (text.length > limit || utf8.encode(jsonEncode(text)).length > limit) {
      return dockLabel(
          'This exceeds the 60 KiB insert limit. Copy to iPad or split the text.',
          'Teks melebihi batas 60 KiB. Salin ke iPad atau bagi teksnya.');
    }
    if (text.contains(RegExp(r'[\x00-\x09\x0B\x0C\x0E-\x1F\x7F-\x9F]'))) {
      return dockLabel('Remove tabs and control characters before inserting.',
          'Hapus tab dan karakter kontrol sebelum menyisipkan.');
    }
    if (text.contains(RegExp(r'[\r\n\u2028\u2029]')) &&
        (_manual || owner.canInsertMultiline?.call() != true)) {
      return dockLabel(
          'A line break could submit this prompt. Copy to iPad or insert one line at a time.',
          'Baris baru bisa langsung mengirim prompt. Salin ke iPad atau sisipkan satu baris saja.');
    }
    if (!owner.canInsert() ||
        (widget.paste && !owner._mayRead) ||
        _target != owner.displayToken?.call()) {
      return dockLabel('Select the PC field again and check permissions.',
          'Pilih kembali kolom PC dan periksa izin.');
    }
    return null;
  }

  Future<void> _insert() async {
    final text = _preview;
    if (_pending ||
        _dispatched ||
        text == null ||
        owner._route?.isCurrent != true) {
      return;
    }
    final blocked = _blocked(text);
    if (blocked != null || (_manual && !_checked)) {
      setState(() => _status = blocked);
      return;
    }
    setState(() => _pending = true);
    bool sent;
    try {
      sent = await owner.insert(text);
    } catch (_) {
      sent = false;
    }
    if (!mounted || owner._route?.isCurrent != true) return;
    setState(() {
      _pending = false;
      _dispatched = true;
      _status = sent
          ? dockLabel('Text sent. Check the PC before submitting.',
              'Teks dikirim. Periksa PC sebelum mengirim prompt.')
          : dockLabel(
              'Insertion unconfirmed. Check the PC and select the field again.',
              'Penyisipan belum pasti. Periksa PC dan pilih kolom lagi.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final history = owner._history;
    final review = widget.paste || _preview != null;
    final title = widget.paste
        ? dockLabel('Paste from iPad', 'Tempel dari iPad')
        : review
            ? dockLabel('Review draft', 'Periksa draf')
            : dockLabel('Drafts', 'Draf');
    return _Panel(
      title,
      _showHistory
          ? ListView(children: [
              for (final text in history)
                ListTile(
                  title:
                      Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: () => _previewText(text),
                  trailing: IconButton(
                    tooltip: dockLabel('Remove', 'Hapus'),
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () => setState(() {
                      history.remove(text);
                      _showHistory = history.isNotEmpty;
                    }),
                  ),
                ),
            ])
          : review
              ? _review()
              : _compose(),
      leading: _showHistory || (!widget.paste && review)
          ? IconButton(
              tooltip: dockLabel('Back', 'Kembali'),
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: _pending
                  ? null
                  : () => setState(() {
                        if (_showHistory) {
                          _showHistory = false;
                        } else {
                          _preview = _status = null;
                          _dispatched = false;
                        }
                      }),
            )
          : null,
      actions: [
        if (widget.paste && history.isNotEmpty && !_showHistory)
          IconButton(
            icon: const Icon(Icons.history_rounded),
            tooltip: dockLabel('Saved text', 'Teks tersimpan'),
            onPressed:
                _pending ? null : () => setState(() => _showHistory = true),
          ),
        if (!review)
          IconButton(
            onPressed: () => setState(() => _confirmClear = !_confirmClear),
            tooltip: dockLabel('Delete drafts', 'Hapus draf'),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
      ],
      close: owner._dismiss,
    );
  }

  Widget _compose() {
    final drafts = owner._drafts;
    if (_confirmClear) {
      return ListView(children: [
        _notice(dockLabel('Delete this draft or all drafts from this session?',
            'Hapus draf ini atau semua draf dalam sesi ini?')),
        Wrap(spacing: 8, children: [
          TextButton(
            onPressed: () => setState(() => _confirmClear = false),
            child: Text(dockLabel('Cancel', 'Batal')),
          ),
          TextButton(
            onPressed: () {
              drafts.removeAt(owner._index);
              if (drafts.isEmpty) drafts.add(TextEditingValue.empty);
              _select(0);
            },
            child: Text(dockLabel('Delete one', 'Hapus satu')),
          ),
          TextButton(
            onPressed: () {
              drafts
                ..clear()
                ..add(TextEditingValue.empty);
              _select(0);
            },
            child: Text(dockLabel('Delete all', 'Hapus semua')),
          ),
        ]),
      ]);
    }
    return Column(children: [
      Row(children: [
        Expanded(
            child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (int i = 0; i < drafts.length; i++)
              TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: i == owner._index ? _tile : null,
                  foregroundColor: i == owner._index ? _accent : _muted,
                  minimumSize: const Size(44, 44),
                ),
                onPressed: () => _select(i),
                child: Text('${i + 1}'),
              ),
          ]),
        )),
        IconButton(
          tooltip: dockLabel('New draft', 'Draf baru'),
          onPressed: () {
            drafts.add(TextEditingValue.empty);
            _select(drafts.length - 1);
          },
          icon: const Icon(Icons.add_rounded),
        ),
        ValueListenableBuilder<UndoHistoryValue>(
          valueListenable: _undo,
          builder: (_, value, __) => Row(children: [
            IconButton(
              tooltip: dockLabel('Undo', 'Urung'),
              onPressed: value.canUndo ? _undo.undo : null,
              icon: const Icon(Icons.undo_rounded),
            ),
            IconButton(
              tooltip: dockLabel('Redo', 'Ulang'),
              onPressed: value.canRedo ? _undo.redo : null,
              icon: const Icon(Icons.redo_rounded),
            ),
          ]),
        ),
      ]),
      const SizedBox(height: 6),
      Expanded(
          child: TextField(
        key: ValueKey(owner._index),
        keyboardAppearance: MediaQuery.platformBrightnessOf(context),
        autofocus: true,
        focusNode: _focus,
        controller: _editor,
        onChanged: (_) => owner.onEdit?.call(),
        undoController: _undo,
        maxLines: null,
        expands: true,
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.newline,
        textAlignVertical: TextAlignVertical.top,
        autocorrect: false,
        enableSuggestions: false,
        smartDashesType: SmartDashesType.disabled,
        smartQuotesType: SmartQuotesType.disabled,
        decoration: InputDecoration(
          hintText: dockLabel('Write on iPad…', 'Tulis di iPad…'),
          fillColor: _tile,
          filled: true,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none),
        ),
      )),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
            child: _notice(
                dockLabel('Local to this session', 'Lokal di sesi ini'))),
        ValueListenableBuilder<TextEditingValue>(
            valueListenable: _editor,
            builder: (_, value, __) => FilledButton(
                  onPressed: value.text.isEmpty
                      ? null
                      : () => _previewText(_editor.text),
                  child: Text(dockLabel('Review', 'Periksa')),
                )),
      ]),
    ]);
  }

  Widget _review() {
    final image = _image;
    if (image != null) return _reviewImage(image);
    final text = _preview ?? '';
    final blocked = _blocked(text);
    final saved = owner._history.contains(text);
    final manual = _manual;
    final canSend = blocked == null && (!manual || _checked);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: LayoutBuilder(builder: (_, limits) {
        final height =
            (limits.maxHeight - (manual ? 136 : 74)).clamp(84.0, 360.0);
        return SingleChildScrollView(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              Container(
                height: height,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: _tile, borderRadius: BorderRadius.circular(16)),
                child: SingleChildScrollView(child: SelectableText(text)),
              ),
              const SizedBox(height: 10),
              _notice(_status ??
                  (!owner._mayRead && widget.paste
                      ? dockLabel('Clipboard access unavailable.',
                          'Akses papan klip tidak tersedia.')
                      : blocked ??
                          (manual
                              ? dockLabel(
                                  'This PC cannot verify focus. Avoid passwords and terminals.',
                                  'PC ini tidak dapat memverifikasi fokus. Hindari kolom sandi dan terminal.')
                              : dockLabel(
                                  'Check the active PC field before inserting.',
                                  'Periksa kolom aktif di PC sebelum menyisipkan.')))),
              if (manual && blocked == null && !_dispatched)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _checked,
                  onChanged: _pending
                      ? null
                      : (value) => setState(() => _checked = value == true),
                  title: Text(dockLabel('I checked the active field on the PC.',
                      'Saya sudah memeriksa kolom aktif di PC.')),
                ),
            ]));
      })),
      const SizedBox(height: 8),
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (widget.paste && text.isNotEmpty)
              TextButton(
                onPressed: _pending || saved
                    ? null
                    : () => setState(() {
                          owner._history.insert(0, text);
                          if (owner._history.length > 5) {
                            owner._history.removeLast();
                          }
                        }),
                child: Text(saved
                    ? dockLabel('Saved', 'Tersimpan')
                    : dockLabel('Save', 'Simpan')),
              ),
            if (text.isNotEmpty)
              TextButton.icon(
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: Text(dockLabel('Copy to iPad', 'Salin ke iPad')),
                onPressed: _pending
                    ? null
                    : () async {
                        bool copied;
                        try {
                          copied = await copyRuangLocalText(utf8.encode(text));
                        } on PlatformException {
                          copied = false;
                        }
                        if (mounted) {
                          setState(() => _status = copied
                              ? dockLabel('Copied to iPad.', 'Disalin ke iPad.')
                              : dockLabel(
                                  'Could not copy.', 'Gagal menyalin.'));
                        }
                      },
              ),
            if (_pending)
              const CircularProgressIndicator()
            else if (_dispatched)
              FilledButton(
                  onPressed: owner._dismiss,
                  child: Text(dockLabel('Done', 'Selesai')))
            else if (text.isEmpty)
              TextButton(
                  onPressed: owner._mayRead ? _read : null,
                  child: Text(dockLabel('Try again', 'Coba lagi')))
            else
              FilledButton(
                onPressed: canSend ? _insert : null,
                child: Text(dockLabel('Insert', 'Sisipkan')),
              ),
          ]),
    ]);
  }
}
