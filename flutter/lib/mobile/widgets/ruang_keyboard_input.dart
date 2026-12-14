import 'package:flutter/material.dart';

/// The keyboard client has to remain attached while the desktop, dock and
/// shortcut menu rebuild. Its activation does not change the canvas size.
class RuangKeyboardInput extends StatelessWidget {
  const RuangKeyboardInput({
    super.key,
    required this.editor,
    required this.controller,
    required this.focus,
    required this.onChanged,
  });

  final GlobalKey<EditableTextState> editor;
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 1,
    top: 1,
    width: 80,
    height: 24,
    child: ExcludeSemantics(
      child: IgnorePointer(
        child: Opacity(
          opacity: 0,
          child: EditableText(
            key: editor,
            controller: controller,
            focusNode: focus,
            style: const TextStyle(fontSize: 16, color: Colors.transparent),
            cursorColor: Colors.transparent,
            backgroundCursorColor: Colors.transparent,
            showCursor: false,
            enableInteractiveSelection: false,
            autocorrect: false,
            autofillHints: null,
            maxLines: null,
            keyboardAppearance: MediaQuery.platformBrightnessOf(context),
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            onTapOutside: (_) {},
            onChanged: onChanged,
          ),
        ),
      ),
    ),
  );
}
