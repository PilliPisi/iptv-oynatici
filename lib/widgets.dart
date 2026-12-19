import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'perf.dart';
import 'theme.dart';

/// TV kumandası için: metin kutusundayken yukarı/aşağı tuşları bir önceki/sonraki
/// öğeye geçirir, ortadaki (Tamam) tuşu ekran klavyesini açar.
class TvField extends StatelessWidget {
  final Widget child;
  const TvField({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, e) {
        if (e is! KeyDownEvent) return KeyEventResult.ignored;
        final k = e.logicalKey;
        final f = FocusManager.instance.primaryFocus;
        if (k == LogicalKeyboardKey.arrowDown) {
          f?.focusInDirection(TraversalDirection.down);
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.arrowUp) {
          f?.focusInDirection(TraversalDirection.up);
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.select) {
          SystemChannels.textInput.invokeMethod('TextInput.show');
          return KeyEventResult.ignored;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }
}

/// Sol üstteki AYBK yazısı: cam (liquid glass) görünümlü.
class AybkMark extends StatelessWidget {
  const AybkMark({super.key});

  @override
  Widget build(BuildContext context) {
    return GlassBox(
      radius: BorderRadius.circular(16),
      blur: 10,
      tint: const Color(0x66FFFFFF).withOpacity(0.10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFBFE3FF), Color(0xFF5FA8FF)],
          stops: [0.0, 0.5, 1.0],
        ).createShader(r),
        child: Text(
          'AYBK',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
            letterSpacing: 1.5,
            color: Colors.white,
            shadows: [
              Shadow(color: kAccent.withOpacity(0.8), blurRadius: 14),
            ],
          ),
        ),
      ),
    );
  }
}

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
          scale: _focused
              ? (kTv ? 1.1 : 1.05)
              : (kLite ? 1.0 : (_hover ? 1.02 : 1.0)),
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              borderRadius: widget.radius,
              border: Border.all(
                color: lit ? (kTv && _focused ? Colors.white : kLight) : Colors.transparent,
                width: kLite ? 3 : 2,
              ),
              boxShadow: (lit && (!kLite || _focused))
                  ? [
                      BoxShadow(
                          color: kLight.withOpacity(kTv ? 0.75 : 0.55),
                          blurRadius: kTv ? 28 : 22,
                          spreadRadius: kTv ? 3 : 1),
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
/// Alt kategori seçicisi: ana sekme butonlarından farklı, düz ve küçük bir hap.
class SubChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const SubChip(
      {super.key,
      required this.label,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      radius: BorderRadius.circular(8),
      builder: (_, __) => Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: selected ? Colors.white : const Color(0x22FFFFFF),
        ),
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected ? kBg : Colors.white70,
          ),
        ),
      ),
    );
  }
}

class GlassButton extends StatelessWidget {
  final IconData? icon;
  final String? label;
  final VoidCallback onTap;
  final bool selected;
  final double height;
  final String? tooltip;
  final bool autofocus;

  const GlassButton({
    super.key,
    required this.onTap,
    this.icon,
    this.label,
    this.selected = false,
    this.height = 38,
    this.tooltip,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final w = Pressable(
      autofocus: autofocus,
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

/// Kumandayla da rahat kullanılan seçim penceresi (sıralama, kategori vb.).
Future<T?> pickOne<T>(BuildContext context, String title,
    List<MapEntry<T, String>> options, T current) {
  return showDialog<T>(
    context: context,
    builder: (c) => Dialog(
      backgroundColor: const Color(0xFF0A1530),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final o in options)
                    ListTile(
                      autofocus: o.key == current,
                      selected: o.key == current,
                      selectedColor: kLight,
                      focusColor: kAccent.withOpacity(0.55),
                      title: Text(o.value, maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      trailing:
                          o.key == current ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.pop(c, o.key),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
