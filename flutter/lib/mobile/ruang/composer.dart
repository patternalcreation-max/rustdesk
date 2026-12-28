import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../widgets/ruang_dock.dart' show dockLabel;
import '../widgets/ruang_pasteboard_stub.dart'
    if (dart.library.ffi) '../widgets/ruang_pasteboard.dart';

class RuangFocusExpired implements Exception {
  const RuangFocusExpired();
}

class RuangDraft {
  static bool allowed(String text,
      {required bool modern, bool terminal = false}) {
    if (text.isEmpty ||
        text.length > 524288 ||
        text.contains(
            RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\u2028\u2029]')))
      return false;
    if ((terminal || !modern) && text.contains(RegExp(r'[\r\n\t\u2028\u2029]')))
      return false;
    return modern || utf8.encode(jsonEncode(text)).length <= 60000;
  }
}

class RuangFloatingComposer extends StatefulWidget {
  const RuangFloatingComposer(
      {super.key,
      required this.label,
      required this.modern,
      required this.terminal,
      required this.onInsert,
      required this.controller});
  final TextEditingController controller;
  final String label;
  final bool modern, terminal;
  final Future<bool> Function(String)? onInsert;
  @override
  State<RuangFloatingComposer> createState() => _ComposerState();
}

class _ComposerState extends State<RuangFloatingComposer> {
  bool busy = false;
  String? status;
  final focus = FocusNode();
  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  Future<void> _send({bool copy = false}) async {
    if (busy) return;
    final text = widget.controller.text;
    if (text.isEmpty) return;
    setState(() {
      busy = true;
      status = null;
    });
    final l = dockLabel;
    var ok = false;
    var expired = false;
    try {
      if (copy) {
        ok = await copyRuangLocalText(utf8.encode(text));
      } else if (widget.onInsert != null &&
          RuangDraft.allowed(text,
              modern: widget.modern, terminal: widget.terminal)) {
        ok = await widget.onInsert!(text);
      }
    } on RuangFocusExpired {
      expired = true;
    } on PlatformException {
      ok = false;
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          status = expired
              ? l('Draft saved here. Close, tap the PC field again and reopen Compose.',
                  'Draf tetap di sini. Tutup, ketuk ulang kolom PC, lalu buka Tulis.')
              : ok
                  ? l('Copied on this iPad', 'Disalin di iPad ini')
                  : copy
                      ? l('Copy unavailable', 'Gagal menyalin')
                      : l('Paste unconfirmed. Check the PC before trying again.',
                          'Periksa PC sebelum mencoba lagi.');
        });
        if (ok && !copy) {
          widget.controller.clear();
          Navigator.of(context).pop();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = dockLabel;
    final c = widget.controller;
    final ink = Theme.of(context).colorScheme.onSurface;
    return PopScope(
        canPop: !busy,
        child: Material(
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xff14292d)
                : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        const Icon(Icons.edit_note_rounded,
                            color: Color(0xff10ac91), size: 26),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(widget.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                    color: ink))),
                        IconButton(
                            tooltip: l('Close', 'Tutup'),
                            onPressed:
                                busy ? null : () => Navigator.of(context).pop(),
                            icon:
                                const Icon(Icons.keyboard_arrow_down_rounded)),
                      ]),
                      TextField(
                          controller: c,
                          focusNode: focus,
                          readOnly: busy,
                          autofocus: true,
                          minLines: 2,
                          maxLines: 6,
                          autocorrect: false,
                          enableSuggestions: false,
                          enableIMEPersonalizedLearning: false,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          keyboardAppearance:
                              MediaQuery.platformBrightnessOf(context),
                          onChanged: (_) => setState(() => status = null),
                          decoration: InputDecoration(
                              hintText: l(
                                  'Write or dictate with the iPad keyboard…',
                                  'Tulis atau dikte lewat keyboard iPad…'),
                              filled: true,
                              fillColor: ink.withOpacity(.055),
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none))),
                      const SizedBox(height: 10),
                      Text(
                          status ??
                              (widget.onInsert == null
                                  ? l('Draft only. Tap an editable field on the PC, then reopen.',
                                      'Draf saja. Ketuk kolom di PC lalu buka kembali.')
                                  : widget.terminal
                                      ? l('Terminal · Single line, no Enter',
                                          'Terminal · Satu baris tanpa Enter')
                                      : !widget.modern
                                          ? l('Legacy host · Single line up to 60 KiB',
                                              'Host lama · Satu baris hingga 60 KiB')
                                          : l('Paste only · Review on the PC before sending',
                                              'Hanya tempel · Periksa di PC sebelum mengirim')),
                          style: TextStyle(
                              fontSize: 13, color: ink.withOpacity(.74))),
                      const SizedBox(height: 6),
                      Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 5,
                          children: [
                            TextButton(
                                onPressed: busy
                                    ? null
                                    : () {
                                        final range = c.selection.isValid
                                            ? c.selection
                                            : TextSelection.collapsed(
                                                offset: c.text.length);
                                        c.value = c.value.replaced(range,
                                            '\u0060\u0060\u0060\n\n\u0060\u0060\u0060');
                                        c.selection = TextSelection.collapsed(
                                            offset: range.start + 4);
                                        focus.requestFocus();
                                        setState(() {});
                                      },
                                child: const Text('</>')),
                            IconButton(
                                tooltip: l('Copy to iPad', 'Salin ke iPad'),
                                icon: const Icon(Icons.copy_rounded),
                                onPressed: busy || c.text.isEmpty
                                    ? null
                                    : () => _send(copy: true)),
                            FilledButton.icon(
                                style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xff00766e),
                                    foregroundColor: Colors.white),
                                icon: busy
                                    ? const SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))
                                    : const Icon(Icons.content_paste_go_rounded,
                                        size: 19),
                                onPressed: busy ||
                                        widget.onInsert == null ||
                                        !RuangDraft.allowed(c.text,
                                            modern: widget.modern,
                                            terminal: widget.terminal)
                                    ? null
                                    : () => _send(),
                                label: Text(l('Insert', 'Sisipkan'))),
                          ])
                    ]))));
  }
}
