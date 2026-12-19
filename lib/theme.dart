import 'dart:ui';

import 'package:flutter/material.dart';

import 'perf.dart';

// Koyu lacivert zemin + mavi vurgu + açık mavi ışıltı.
const kBg = Color(0xFF050B1E);
const kBg2 = Color(0xFF0A1530);
const kSurface = Color(0xFF0F1D40);
const kSurface2 = Color(0xFF16275A);
const kAccent = Color(0xFF2F7BFF);
const kLight = Color(0xFF8FD0FF);

ThemeData buildTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    colorSchemeSeed: kAccent,
  );
  ButtonStyle tvBtn() => ButtonStyle(
        side: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.focused)
            ? const BorderSide(color: Colors.white, width: 3)
            : null),
        backgroundColor: WidgetStateProperty.resolveWith((st) =>
            st.contains(WidgetState.focused) ? kAccent : null),
        overlayColor: WidgetStateProperty.resolveWith((st) =>
            st.contains(WidgetState.focused)
                ? kLight.withOpacity(0.35)
                : null),
        elevation: WidgetStateProperty.resolveWith(
            (st) => st.contains(WidgetState.focused) ? 8 : null),
        shadowColor: const WidgetStatePropertyAll(kLight),
      );
  return base.copyWith(
    focusColor: kTv ? kLight.withOpacity(0.35) : null,
    iconButtonTheme: kTv ? IconButtonThemeData(style: tvBtn()) : null,
    filledButtonTheme: kTv ? FilledButtonThemeData(style: tvBtn()) : null,
    textButtonTheme: kTv ? TextButtonThemeData(style: tvBtn()) : null,
    outlinedButtonTheme: kTv ? OutlinedButtonThemeData(style: tvBtn()) : null,
    listTileTheme: kTv
        ? ListTileThemeData(
            selectedColor: kLight,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)))
        : null,
    scaffoldBackgroundColor: kBg,
    canvasColor: kBg2,
    cardColor: kSurface,
    dialogBackgroundColor: kBg2,
    textTheme: base.textTheme.apply(bodyColor: Colors.white, displayColor: Colors.white),
    popupMenuTheme: PopupMenuThemeData(
      color: const Color(0xF2101E44),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0x33FFFFFF)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0x33FFFFFF),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: const BorderSide(color: Color(0x33FFFFFF)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: const BorderSide(color: Color(0x22FFFFFF)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: const BorderSide(color: kLight, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    ),
  );
}

/// AYBK logosundaki gibi cam yüzey: bulanıklık, koyu lacivert ton, parlak üst yansıma
/// ve çift ince ışık kenarı. [blur] 0 verilirse bulanıklık atlanır (çok sayıda kartta hız için).
class GlassBox extends StatelessWidget {
  final Widget child;
  final BorderRadius radius;
  final EdgeInsetsGeometry padding;
  final double blur;
  final Color tint;
  final bool selected;

  const GlassBox({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(14)),
    this.padding = EdgeInsets.zero,
    this.blur = 14,
    this.tint = const Color(0x990A1634),
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final body = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: selected
              ? [const Color(0xCC2F7BFF), const Color(0xB31B4FB8)]
              : [tint, Color.alphaBlend(const Color(0x14FFFFFF), tint)],
        ),
        border: Border.all(
          color: selected ? kLight.withOpacity(0.85) : const Color(0x44BFE3FF),
          width: 1,
        ),
        boxShadow: selected
            ? (kLite ? null : [BoxShadow(color: kAccent.withOpacity(0.45), blurRadius: 16)])
            : null,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment(0.2, 0.1),
          colors: [Color(0x40FFFFFF), Color(0x00FFFFFF)],
        ),
      ),
      child: child,
    );
    return ClipRRect(
      borderRadius: radius,
      child: (blur <= 0 || kLite)
          ? body
          : BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: body,
            ),
    );
  }
}

/// Afişin üstüne cam kenar ve üst yansıma ekler (tıklamayı engellemez).
class GlassFrame extends StatelessWidget {
  final BorderRadius radius;
  const GlassFrame({super.key, this.radius = const BorderRadius.all(Radius.circular(12))});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: const Color(0x66BFE3FF), width: 1.2),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment(0.1, -0.1),
              colors: [Color(0x38FFFFFF), Color(0x00FFFFFF)],
            ),
          ),
        ),
      );
}
