import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Açılış animasyonu: ortada sabit AYBK logosu, üzerinden geçen ışık yansıması,
/// sonra logo Y ekseninde dönerek ekrana yaklaşır, ekranı kaplar ve arayüz açılır.
/// Dokununca atlanır.
class IntroOverlay extends StatefulWidget {
  final VoidCallback onDone;
  const IntroOverlay({super.key, required this.onDone});

  @override
  State<IntroOverlay> createState() => _IntroOverlayState();
}

// Zaman çizelgesi (saniye).
const double _total = 5.4;
const double _tFade = 0.6; // logo yumuşakça belirir
const double _tSheen0 = 0.7, _tSheen1 = 1.7; // birinci ışık geçişi
const double _tSheen2a = 2.0, _tSheen2b = 2.9; // ikinci ışık geçişi
const double _tFly0 = 3.0, _tFly1 = 4.5; // dönerek yaklaşma
const double _tOpen0 = 4.05, _tOpen1 = 5.1; // arayüz açılır

double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);
double _easeInOut(double x) =>
    x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3).toDouble() / 2;
double _easeIn(double x) => x * x * x;

class _Slide extends GradientTransform {
  final double dx;
  const _Slide(this.dx);
  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * dx, 0, 0);
}

class _IntroOverlayState extends State<IntroOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_total * 1000).round()),
  );
  bool _started = false;
  bool _done = false;
  bool _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      await precacheImage(const AssetImage('assets/intro/logo.png'), context);
    } catch (_) {}
    if (!mounted) return;
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) _finish();
    });
    setState(() => _ready = true);
    _c.forward();
  }

  void _finish() {
    if (_done) return;
    _done = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _logo(double size, {double sheen = -2}) {
    final img = Image.asset('assets/intro/logo.png',
        width: size, height: size, fit: BoxFit.contain, filterQuality: FilterQuality.high);
    if (sheen < -1.5) return img;
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (r) => LinearGradient(
        begin: const Alignment(-1, -0.7),
        end: const Alignment(1, 0.7),
        colors: [
          Colors.white.withOpacity(0),
          Colors.white.withOpacity(0),
          Colors.white.withOpacity(0.95),
          Colors.white.withOpacity(0),
          Colors.white.withOpacity(0),
        ],
        stops: const [0.0, 0.38, 0.5, 0.62, 1.0],
        transform: _Slide(sheen),
      ).createShader(r),
      child: img,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const SizedBox.expand(child: ColoredBox(color: Color(0xFF050B1E)));
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value * _total;
          final size = MediaQuery.of(context).size;
          final base = math.min(size.width, size.height) * 0.46;

          final fadeIn = _seg(t, 0, _tFade);
          final fly = _easeInOut(_seg(t, _tFly0, _tFly1));
          final open = _seg(t, _tOpen0, _tOpen1);

          // Işık yansıması: iki geçiş (-1 → +1 aralığında kayar).
          double sheen = -2;
          if (t >= _tSheen0 && t <= _tSheen1) {
            sheen = -1.3 + 2.6 * _easeInOut(_seg(t, _tSheen0, _tSheen1));
          } else if (t >= _tSheen2a && t <= _tSheen2b) {
            sheen = -1.3 + 2.6 * _easeInOut(_seg(t, _tSheen2a, _tSheen2b));
          }
          if (fly > 0) sheen = -2;

          // Logo ekrana yaklaşır ve Y ekseninde bir tam tur döner.
          final fill = math.max(size.width, size.height) / (base * 0.62) * 1.25;
          final scale = 1 + (fill - 1) * _easeIn(fly);
          final angle = fly * 2 * math.pi;
          final m = Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(angle)
            ..scale(scale, scale, 1);

          // Arka plan ve logo, arayüz açılırken silinir.
          final backAlpha = 1 - _easeInOut(open);
          final logoAlpha = fadeIn * (1 - _easeInOut(_seg(t, 4.3, 5.0)));

          return Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: backAlpha,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF0B2A66),
                        Color(0xFF0A1A44),
                        Color(0xFF1B1658),
                        Color(0xFF062B45),
                        Color(0xFF050B1E),
                      ],
                      stops: [0.0, 0.3, 0.55, 0.8, 1.0],
                    ),
                  ),
                ),
              ),
              Opacity(
                opacity: backAlpha * fadeIn,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 0.7,
                      colors: [
                        const Color(0xFF2F7BFF).withOpacity(0.28),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              Center(
                child: Opacity(
                  opacity: logoAlpha.clamp(0.0, 1.0),
                  child: Transform(
                    alignment: Alignment.center,
                    transform: m,
                    child: _logo(base, sheen: sheen),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
