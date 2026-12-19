import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// "İçerikler yükleniyor…" yazısı ve kayan yıldızlar.
class StarLoader extends StatefulWidget {
  final String text;
  final String? sub;
  const StarLoader({super.key, this.text = 'İçerikler yükleniyor…', this.sub});

  @override
  State<StarLoader> createState() => _StarLoaderState();
}

class _StarLoaderState extends State<StarLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: _c,
          builder: (_, __) =>
              CustomPaint(painter: _StarPainter(_c.value * 6.0)),
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.auto_awesome, color: kLight, size: 30),
              const SizedBox(height: 12),
              Text(widget.text,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700)),
              if (widget.sub != null) ...[
                const SizedBox(height: 6),
                Text(widget.sub!,
                    style:
                        const TextStyle(fontSize: 13, color: Colors.white70)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _StarPainter extends CustomPainter {
  final double t; // saniye
  _StarPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(3);
    // Sabit minik yıldızlar (yanıp söner)
    for (var i = 0; i < 60; i++) {
      final p = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      final a = 0.15 + 0.35 * (0.5 + 0.5 * math.sin(t * 2 + i));
      canvas.drawCircle(p, 1.2 + rnd.nextDouble() * 1.2,
          Paint()..color = Colors.white.withOpacity(a));
    }
    // Kayan yıldızlar: sağ üstten sol alta
    for (var i = 0; i < 14; i++) {
      final speed = 0.25 + rnd.nextDouble() * 0.35;
      final off = rnd.nextDouble();
      final y0 = rnd.nextDouble() * size.height * 0.9;
      final phase = (t * speed + off) % 1.0;
      final len = 70 + rnd.nextDouble() * 90;
      final head = Offset(
        size.width * 1.1 - phase * (size.width * 1.4),
        y0 - 40 + phase * size.height * 0.8,
      );
      final dir = const Offset(0.82, -0.57); // kuyruk yönü
      final tail = head + dir * len;
      final fade = math.sin(math.pi * phase);
      canvas.drawLine(
        tail,
        head,
        Paint()
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(colors: [
            kLight.withOpacity(0),
            Colors.white.withOpacity(0.9 * fade),
          ]).createShader(Rect.fromPoints(tail, head)),
      );
      canvas.drawCircle(
        head,
        3,
        Paint()
          ..color = Colors.white.withOpacity(fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StarPainter old) => old.t != t;
}
