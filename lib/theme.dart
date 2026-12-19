import 'dart:ui';

import 'package:flutter/material.dart';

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
  return base.copyWith(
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

/// Liquid Glass benzeri yüzey: bulanıklık + koyu lacivert tonlama + ince ışık kenarı.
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
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: selected
                  ? [const Color(0xCC2F7BFF), const Color(0xB31B4FB8)]
                  : [
                      tint,
                      Color.alphaBlend(const Color(0x14FFFFFF), tint),
                    ],
            ),
            border: Border.all(
              color: selected ? kLight.withOpacity(0.8) : const Color(0x33FFFFFF),
              width: 1,
            ),
            boxShadow: selected
                ? [BoxShadow(color: kAccent.withOpacity(0.45), blurRadius: 16)]
                : null,
          ),
          child: child,
        ),
      ),
    );
  }
}
