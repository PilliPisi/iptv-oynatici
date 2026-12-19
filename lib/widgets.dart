import 'package:flutter/material.dart';

import 'theme.dart';

/// Dokunmayla, fareyle ve TV kumandasıyla çalışan, odaklanınca büyüyen düğme.
class Pressable extends StatefulWidget {
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget Function(BuildContext context, bool focused) builder;
  final BorderRadius radius;
  final bool autofocus;

  const Pressable({
    super.key,
    required this.onTap,
    required this.builder,
    this.onLongPress,
    this.autofocus = false,
    this.radius = const BorderRadius.all(Radius.circular(12)),
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _focused = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final lit = _focused || _hover;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        autofocus: widget.autofocus,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        borderRadius: widget.radius,
        focusColor: Colors.transparent,
        hoverColor: Colors.transparent,
        splashColor: kLight.withOpacity(0.15),
        onFocusChange: (v) => setState(() => _focused = v),
        child: AnimatedScale(
          scale: _focused ? 1.05 : (_hover ? 1.02 : 1.0),
          duration: const Duration(milliseconds: 140),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              borderRadius: widget.radius,
              border: Border.all(
                color: lit ? kLight : Colors.transparent,
                width: 2,
              ),
              boxShadow: lit
                  ? [
                      BoxShadow(
                          color: kAccent.withOpacity(0.55),
                          blurRadius: 22,
                          spreadRadius: 1),
                    ]
                  : null,
            ),
            child: widget.builder(context, lit),
          ),
        ),
      ),
    );
  }
}

/// Cam görünümlü (Liquid Glass) düğme: ikon + yazı, isteğe bağlı seçili hali.
class GlassButton extends StatelessWidget {
  final IconData? icon;
  final String? label;
  final VoidCallback onTap;
  final bool selected;
  final double height;
  final String? tooltip;

  const GlassButton({
    super.key,
    required this.onTap,
    this.icon,
    this.label,
    this.selected = false,
    this.height = 38,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final w = Pressable(
      onTap: onTap,
      radius: BorderRadius.circular(height / 2),
      builder: (_, __) => GlassBox(
        radius: BorderRadius.circular(height / 2),
        selected: selected,
        padding: EdgeInsets.symmetric(horizontal: label == null ? 10 : 16),
        child: SizedBox(
          height: height,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) Icon(icon, size: 19, color: Colors.white),
              if (icon != null && label != null) const SizedBox(width: 7),
              if (label != null)
                Flexible(
                  child: Text(label!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 14)),
                ),
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? w : Tooltip(message: tooltip!, child: w);
  }
}
