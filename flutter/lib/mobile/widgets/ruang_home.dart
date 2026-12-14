import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common/formatter/id_formatter.dart';

const _indigo = Color(0xFF635BEB);
const _lilac = Color(0xFFA9A5FF);
const _ink = Color(0xFF191C29);

Color _canvas(bool dark) =>
    dark ? const Color(0xFF14171F) : const Color(0xFFF4F5FA);

Color _surface(bool dark) => dark ? const Color(0xFF212631) : Colors.white;

class RuangHome extends StatelessWidget {
  const RuangHome({
    super.key,
    required this.settingsLabel,
    required this.onSettings,
    required this.child,
  });

  final String settingsLabel;
  final VoidCallback onSettings;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : _ink;
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 520;
    final padding = compact
        ? 14.0
        : width < 1000
            ? 28.0
            : 40.0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: _canvas(dark),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1440),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: padding),
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: compact ? 8 : 18),
                      child: Row(
                        children: [
                          Container(
                            height: 36,
                            width: 36,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(11),
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color(0xFF948BFF),
                                  _indigo,
                                  Color(0xFF463DC9),
                                ],
                              ),
                            ),
                            child: Row(
                              children: [
                                _pane(7, Colors.white70),
                                const SizedBox(width: 3),
                                _pane(10, Colors.white),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Ruang',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 23,
                                letterSpacing: -.7,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                          ),
                          Material(
                            shape: const CircleBorder(),
                            color: _surface(dark),
                            child: IconButton(
                              onPressed: onSettings,
                              tooltip: settingsLabel,
                              constraints: const BoxConstraints.tightFor(
                                  width: 48, height: 48),
                              icon: Icon(Icons.settings_outlined,
                                  color: ink, size: 25),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        excludeFromSemantics: true,
                        behavior: HitTestBehavior.translucent,
                        onTap: () => FocusScope.of(context).unfocus(),
                        child: child,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pane(double width, Color color) => Container(
        width: width,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2.5),
        ),
      );
}

class RuangConnection extends StatelessWidget {
  const RuangConnection({
    super.key,
    required this.controller,
    required this.onConnect,
    required this.field,
    required this.title,
    required this.connectLabel,
    required this.peersTitle,
    required this.peers,
  });

  final TextEditingController controller;
  final VoidCallback onConnect;
  final Widget field;
  final String title;
  final String connectLabel;
  final Widget peersTitle;
  final Widget peers;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : _ink;
    return LayoutBuilder(
      builder: (context, size) {
        // Leave room for the full peer toolbar, including its expanded search field.
        final wide = size.maxWidth >= 920;
        final compact = size.maxHeight < 470 || size.maxWidth < 500;
        final inset = compact ? 18.0 : 28.0;
        final form = Container(
          padding: EdgeInsets.all(inset),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            color: _surface(dark),
            boxShadow: const [
              BoxShadow(
                color: Color(0x080F1238),
                offset: Offset(0, 8),
                blurRadius: 32,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!compact)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: SizedBox(
                    height:
                        wide ? (size.maxHeight * .32).clamp(148.0, 236.0) : 152,
                    child: const CustomPaint(painter: _WorkspaceArt()),
                  ),
                ),
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: compact ? 24 : 30,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.8,
                    color: ink,
                  ),
                ),
              ),
              SizedBox(height: compact ? 16 : 22),
              field,
              const SizedBox(height: 14),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, value, child) => FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 56),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    backgroundColor: _indigo,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: dark
                        ? const Color(0xFF383951)
                        : const Color(0xFFE7E6FF),
                    disabledForegroundColor:
                        dark ? _lilac : const Color(0xFF57529A),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: trimID(value.text).isEmpty ? null : onConnect,
                  child: child,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        connectLabel,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Icon(Icons.arrow_forward_rounded, size: 21),
                  ],
                ),
              ),
            ],
          ),
        );

        final library = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: DefaultTextStyle(
                style: TextStyle(
                  fontSize: 24,
                  height: 1.18,
                  letterSpacing: -.6,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
                child: peersTitle,
              ),
            ),
            const SizedBox(height: 16),
            Expanded(child: peers),
          ],
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: math.min(480.0, size.maxWidth * .41),
                child: SingleChildScrollView(
                  primary: false,
                  padding: const EdgeInsets.only(bottom: 20),
                  child: form,
                ),
              ),
              const SizedBox(width: 36),
              Expanded(
                child: SingleChildScrollView(
                  primary: false,
                  padding: const EdgeInsets.only(top: 12),
                  child: SizedBox(
                    height: math.max(340.0, size.maxHeight - 12),
                    child: library,
                  ),
                ),
              ),
            ],
          );
        }

        return CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(child: form),
            SliverToBoxAdapter(child: SizedBox(height: compact ? 22 : 32)),
            SliverLayoutBuilder(
              builder: (context, constraints) => SliverToBoxAdapter(
                child: SizedBox(
                  height: math.max(
                    340.0,
                    constraints.viewportMainAxisExtent -
                        constraints.precedingScrollExtent,
                  ),
                  child: library,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class RuangIdField extends StatelessWidget {
  const RuangIdField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onConnect,
    required this.hint,
    required this.clearLabel,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onConnect;
  final String hint;
  final String clearLabel;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = dark ? const Color(0xFFADB3C5) : const Color(0xFF646A7C);
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: dark ? Colors.white12 : Colors.black12),
    );
    return TextField(
      keyboardAppearance: MediaQuery.platformBrightnessOf(context),
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      onSubmitted: (value) {
        if (trimID(value).isNotEmpty) onConnect();
      },
      textInputAction: TextInputAction.go,
      keyboardType: TextInputType.visiblePassword,
      autocorrect: false,
      enableSuggestions: false,
      inputFormatters: [IDTextInputFormatter()],
      scrollPadding: const EdgeInsets.only(bottom: 132),
      cursorColor: dark ? _lilac : _indigo,
      style: TextStyle(
        fontSize: 23,
        fontWeight: FontWeight.w600,
        color: dark ? Colors.white : _ink,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: _canvas(dark),
        enabledBorder: outline,
        focusedBorder: outline.copyWith(
          borderSide: BorderSide(color: dark ? _lilac : _indigo, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        hintText: hint,
        hintStyle: TextStyle(
          color: muted,
          fontSize: 17,
          fontWeight: FontWeight.w400,
        ),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: clearLabel,
                  icon: Icon(Icons.cancel_rounded, color: muted, size: 21),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                    focusNode.requestFocus();
                  },
                ),
        ),
      ),
    );
  }
}

class _WorkspaceArt extends CustomPainter {
  const _WorkspaceArt();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 320, size.height / 180);
    canvas.translate(
      (size.width - 320 * scale) / 2,
      (size.height - 180 * scale) / 2,
    );
    canvas.scale(scale);
    final paint = Paint();
    void panel(Rect bounds, double radius, Color color) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(bounds, Radius.circular(radius)),
        paint..color = color,
      );
    }

    void screen(Rect bounds, double radius) {
      final clip = RRect.fromRectAndRadius(bounds, Radius.circular(radius));
      canvas.save();
      canvas.clipRRect(clip);
      canvas.translate(bounds.left, bounds.top);
      canvas.scale(bounds.width / 200, bounds.height / 120);
      const wallpaper = Rect.fromLTWH(0, 0, 200, 120);
      canvas.drawRect(
        wallpaper,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFD7D6FF), _lilac, _indigo],
          ).createShader(wallpaper),
      );
      for (var i = 0; i < 3; i++) {
        canvas.drawPath(
          Path()
            ..moveTo(0, 76)
            ..cubicTo(82, 73, 72, -12, 200, 20)
            ..lineTo(200, 120)
            ..lineTo(0, 120)
            ..close(),
          paint
            ..color = const [_indigo, Color(0xFF443ABA), Color(0xFF261E78)][i],
        );
        canvas.translate(0, 25);
      }
      canvas.restore();
    }

    panel(const Rect.fromLTWH(119, 123, 34, 29), 3, const Color(0xFF797C9A));
    panel(const Rect.fromLTWH(89, 150, 94, 5), 2.5, const Color(0xFF9498B4));
    panel(const Rect.fromLTWH(30, 8, 212, 127), 11, const Color(0xFF474962));
    screen(const Rect.fromLTWH(36, 14, 200, 115), 6);

    final tablet = RRect.fromRectAndRadius(
      const Rect.fromLTWH(167, 77, 133, 95),
      const Radius.circular(12),
    );
    canvas.drawShadow(
      Path()..addRRect(tablet),
      const Color(0xAA0C0B39),
      9,
      false,
    );
    canvas.drawRRect(tablet, paint..color = _ink);
    canvas.drawRRect(
      tablet,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFF999DC0),
    );
    screen(const Rect.fromLTWH(173, 83, 121, 83), 7);
    panel(const Rect.fromLTWH(215, 161, 37, 2), 1, Colors.white);

    final pointer = Path()
      ..moveTo(118, 53)
      ..lineTo(128, 84)
      ..lineTo(134, 73)
      ..lineTo(146, 70)
      ..close();
    canvas.drawShadow(pointer, _ink, 4, false);
    canvas.drawPath(pointer, paint..color = Colors.white);
  }

  @override
  bool shouldRepaint(_WorkspaceArt oldDelegate) => false;
}
