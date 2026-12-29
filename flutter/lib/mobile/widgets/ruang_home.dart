import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common/formatter/id_formatter.dart';

import '../../common/widgets/ruang_brand.dart';

const _indigo = ruangTeal;
const _lilac = ruangMint;
const _ink = Color(0xFF102E32);

Color _canvas(bool dark) =>
    dark ? const Color(0xFF08181D) : const Color(0xFFF0F6F5);
Color _surface(bool dark) => dark ? const Color(0xFF14292D) : Colors.white;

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
                          const Expanded(
                              child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: RuangBrand())),
                          Material(
                            shape: const CircleBorder(),
                            color: _surface(dark),
                            child: IconButton(
                              onPressed: onSettings,
                              tooltip: settingsLabel,
                              constraints: const BoxConstraints.tightFor(
                                  width: 48, height: 48),
                              icon: Icon(Icons.tune_rounded,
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
}

class RuangConnection extends StatelessWidget {
  const RuangConnection({
    super.key,
    required this.controller,
    required this.onConnect,
    required this.peersEmpty,
    required this.field,
    required this.title,
    required this.connectLabel,
    required this.peersTitle,
    required this.peers,
  });

  final TextEditingController controller;
  final VoidCallback onConnect;
  final bool peersEmpty;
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
          clipBehavior: Clip.antiAlias,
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
                SizedBox(
                    height:
                        wide ? (size.maxHeight * .34).clamp(160.0, 265.0) : 162,
                    child: const CustomPaint(painter: RuangHorizon())),
              Padding(
                  padding: EdgeInsets.all(inset),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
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
                            key: const ValueKey('ruang-connect-button'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 56),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              backgroundColor: _indigo,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: dark
                                  ? const Color(0xFF20413F)
                                  : const Color(0xFFD8EEE9),
                              disabledForegroundColor:
                                  dark ? _lilac : const Color(0xFF366E68),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed:
                                trimID(value.text).isEmpty ? null : onConnect,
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
                      ])),
            ],
          ),
        );

        final emptyCard = Semantics(
          container: true,
          child: Container(
            key: const ValueKey('ruang-empty-card'),
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _surface(dark),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: dark ? Colors.white12 : const Color(0x1A102E32),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Belum ada sesi tersimpan',
                    key: const ValueKey('ruang-empty-title'),
                    style: TextStyle(
                      fontSize: 20,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Masukkan ID atau alamat IP di atas untuk memulai.',
                  key: const ValueKey('ruang-empty-hint'),
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.35,
                    color: dark
                        ? const Color(0xFFB9CCCA)
                        : const Color(0xFF596B6A),
                  ),
                ),
              ],
            ),
          ),
        );

        final library = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.devices_rounded, color: ink, size: 25),
              const SizedBox(width: 10),
              Expanded(
                  child: Semantics(
                header: true,
                child: DefaultTextStyle(
                  style: TextStyle(
                    fontFamily:
                        Theme.of(context).textTheme.bodyMedium?.fontFamily,
                    fontSize: 24,
                    height: 1.18,
                    letterSpacing: -.6,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                  child: peersTitle,
                ),
              ))
            ]),
            const SizedBox(height: 16),
            if (peersEmpty) ...[
              // Keep the peer page mounted and expose its 32px tab switcher
              // so an empty Recent tab can still load another peer source.
              // The remaining space covers its centered empty icon and text,
              // plus the peer view's six-pixel vertical margins.
              SizedBox(height: 128, child: peers),
              emptyCard,
            ] else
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
              const SizedBox(width: 28),
              Expanded(
                child: SingleChildScrollView(
                  primary: false,
                  padding: const EdgeInsets.only(top: 12),
                  child: peersEmpty
                      ? library
                      : SizedBox(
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
                child: peersEmpty
                    ? library
                    : SizedBox(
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

