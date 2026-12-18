import 'package:flutter/material.dart';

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

  @override
  Widget build(BuildContext context) {
    return InkWell(
      autofocus: widget.autofocus,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      borderRadius: widget.radius,
      focusColor: Colors.transparent,
      onFocusChange: (v) => setState(() => _focused = v),
      child: AnimatedScale(
        scale: _focused ? 1.05 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: widget.radius,
            border: Border.all(
              color: _focused ? Colors.white : Colors.transparent,
              width: 2,
            ),
          ),
          child: widget.builder(context, _focused),
        ),
      ),
    );
  }
}
