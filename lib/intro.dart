import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Açılış animasyonu: logo parlar, kedi yürüyüp logoya sürtünür, ekrana pati atar,
/// tırnak izleri ekranı yırtar ve uygulama arayüzü açılır. Dokununca atlanır.
class IntroOverlay extends StatefulWidget {
  final VoidCallback onDone;
  const IntroOverlay({super.key, required this.onDone});

  @override
  State<IntroOverlay> createState() => _IntroOverlayState();
}

// Zaman çizelgesi (saniye).
const double _tLogoIn = 1.1;
const double _tWalk0 = 1.0, _tWalk1 = 3.6;
const double _tRub0 = 3.6, _tRub1 = 5.6;
const double _tNear0 = 5.6, _tNear1 = 6.7;
const double _tSwipe0 = 6.5, _tImpact = 7.0;
const double _tClaw0 = 6.95, _tClaw1 = 7.4;
const double _tTear0 = 7.4, _tTear1 = 8.8;
const double _total = 8.8;

double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);
double _easeOut(double x) => 1 - math.pow(1 - x, 3).toDouble();
double _easeIn(double x) => x * x * x;
double _easeInOut(double x) =>
    x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3).toDouble() / 2;
double _lerp(double a, double b, double t) => a + (b - a) * t;

class _IntroOverlayState extends State<IntroOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_total * 1000).round()),
  );
  bool _started = false;
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      await Future.wait([
        precacheImage(const AssetImage('assets/intro/cat.png'), context),
        precacheImage(const AssetImage('assets/intro/logo.png'), context),
      ]);
    } catch (_) {}
    if (!mounted) return;
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) _finish();
    });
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

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      child: LayoutBuilder(builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        return AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value * _total;
            if (t < _tTear0) {
              return ClipRect(child: _Scene(size: size, t: t));
            }
            return _tear(size, t);
          },
        );
      }),
    );
  }

  Widget _tear(Size size, double t) {
    final u = _seg(t, _tTear0, _tTear1);
    final lines = _slashLines(size);
    final pieces = <Widget>[];
    // Arkadan öne: parçalar birbirinden ayrılıp düşer.
    const dxs = [-0.60, -0.10, 0.10, 0.60];
    const dys = [0.30, 1.10, 1.20, 0.35];
    const rots = [-0.20, -0.10, 0.12, 0.22];
    final e = math.pow(u, 1.7).toDouble();
    final fade = 1 - _seg(u, 0.7, 1.0);
    for (var j = 0; j < 4; j++) {
      final left = j == 0 ? null : lines[j - 1];
      final right = j == 3 ? null : lines[j];
      final path = _piecePath(size, left, right);
      pieces.add(Opacity(
        opacity: fade,
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..translate(dxs[j] * size.width * e, dys[j] * size.height * e)
            ..rotateZ(rots[j] * e),
          child: CustomPaint(
            foregroundPainter: _RimPainter(left: left, right: right),
            child: ClipPath(
              clipper: _PathClipper(path),
              child: _Scene(size: size, t: _tTear0),
            ),
          ),
        ),
      ));
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        // Yırtığın arkasından hafif karanlık ve ışık sızar.
        IgnorePointer(
          child: Container(
            color: Colors.black.withOpacity(0.35 * (1 - u)),
          ),
        ),
        ...pieces,
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Tırnak izi çizgileri (ekranın sağ üstünden sol altına, 3 adet)
// ---------------------------------------------------------------------------

List<List<Offset>> _slashLines(Size s) {
  final out = <List<Offset>>[];
  for (var k = 0; k < 3; k++) {
    final rnd = math.Random(11 + k * 7);
    final topX = s.width * (0.54 + 0.16 * k);
    final botX = topX - s.width * 0.42;
    const n = 18;
    final pts = <Offset>[];
    for (var i = 0; i <= n; i++) {
      final f = i / n;
      final y = _lerp(-s.height * 0.08, s.height * 1.08, f);
      final x = _lerp(topX, botX, f);
      final jag = (i == 0 || i == n) ? 0.0 : (rnd.nextDouble() - 0.5) * s.width * 0.02;
      pts.add(Offset(x + jag, y));
    }
    out.add(pts);
  }
  return out;
}

Path _piecePath(Size s, List<Offset>? left, List<Offset>? right) {
  final p = Path();
  final m = 60.0;
  final l = left ??
      [Offset(-m, -s.height * 0.08), Offset(-m, s.height * 1.08)];
  final r = right ??
      [Offset(s.width + m, -s.height * 0.08), Offset(s.width + m, s.height * 1.08)];
  p.moveTo(l.first.dx, l.first.dy);
  for (final o in l.skip(1)) {
    p.lineTo(o.dx, o.dy);
  }
  for (final o in r.reversed) {
    p.lineTo(o.dx, o.dy);
  }
  p.close();
  return p;
}

class _PathClipper extends CustomClipper<Path> {
  final Path path;
  _PathClipper(this.path);
  @override
  Path getClip(Size size) => path;
  @override
  bool shouldReclip(covariant _PathClipper old) => old.path != path;
}

/// Yırtık kenarlarda parlak "kağıt lifi" çizgisi.
class _RimPainter extends CustomPainter {
  final List<Offset>? left;
  final List<Offset>? right;
  _RimPainter({this.left, this.right});

  @override
  void paint(Canvas canvas, Size size) {
    void edge(List<Offset> pts) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final o in pts.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..color = kLight.withOpacity(0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = Colors.white.withOpacity(0.95),
      );
    }

    if (left != null) edge(left!);
    if (right != null) edge(right!);
  }

  @override
  bool shouldRepaint(covariant _RimPainter old) => false;
}

// ---------------------------------------------------------------------------
// Sahne: arka plan + logo + kedi + tırnak izleri
// ---------------------------------------------------------------------------

class _Scene extends StatelessWidget {
  final Size size;
  final double t;
  const _Scene({required this.size, required this.t});

  @override
  Widget build(BuildContext context) {
    final w = size.width, h = size.height;
    final S = math.min(w, h);
    final L = S * 0.5; // logo kenarı
    final cx = w / 2;
    final cy = h * 0.44;

    // --- Logo ---
    final logoIn = _seg(t, 0, _tLogoIn);
    final inScale = 0.6 + 0.4 * _easeOutBack(logoIn);
    final near = _easeInOut(_seg(t, _tNear0, _tNear1));
    final rubR = _seg(t, _tRub0, _tRub1);
    // Sürtünme: iki kez yaklaşıp uzaklaşır.
    final push = rubR <= 0 || rubR >= 1
        ? 0.0
        : math.pow(math.sin(math.pi * 2 * rubR), 2).toDouble() *
            math.sin(math.pi * rubR).clamp(0.0, 1.0);
    final logoScale = inScale * (1 - 0.25 * near);
    final logoOpacity = (logoIn * 1.4).clamp(0.0, 1.0) * (1 - 0.55 * near);
    final logoRot = -0.03 * push;
    final logoDx = -0.02 * L * push;

    final pulse = 0.5 + 0.5 * math.sin(t * 2.2);

    // --- Kedi ---
    final catH = L * 0.82;
    final catW = catH * 720 / 1162;
    final baseY0 = cy + L * 0.52;
    final walk = _easeOut(_seg(t, _tWalk0, _tWalk1));
    final farX = cx + L * 0.58;
    final nearX = cx + L * 0.30;
    final startX = w + catW;
    double x = _lerp(startX, farX, walk);
    if (t >= _tRub0) x = _lerp(farX, nearX, push);
    x = _lerp(x, cx - L * 0.02, near);
    final baseY = _lerp(baseY0, h * 1.13, near);
    var scale = _lerp(1.0, 2.55, near);

    // Yürüyüş sallanması
    final walking = t > _tWalk0 && t < _tWalk1 + 0.2;
    final stepPhase = t * 7.0;
    var bob = 0.0, tilt = 0.0;
    if (walking) {
      final speed = 1 - walk * 0.85; // yaklaştıkça yavaşlar
      bob = -(math.sin(stepPhase)).abs() * catH * 0.022 * speed;
      tilt = math.sin(stepPhase) * 0.025 * speed;
    }
    if (t >= _tRub0 && t < _tNear0) {
      tilt = -0.05 * push + math.sin(t * 6) * 0.006;
    }
    final squashX = 1 - 0.035 * push;

    // Pati darbesi
    final sw = _seg(t, _tSwipe0, _tImpact);
    var swRot = 0.0, swDx = 0.0, swDy = 0.0, swScale = 1.0;
    if (sw > 0) {
      if (sw < 0.45) {
        final a = _easeOut(sw / 0.45);
        swRot = 0.09 * a;
        swDy = -0.02 * h * a;
        swScale = 1 - 0.02 * a;
      } else {
        final a = _easeIn((sw - 0.45) / 0.55);
        swRot = _lerp(0.09, -0.17, a);
        swDx = -0.07 * w * a;
        swDy = _lerp(-0.02 * h, 0.07 * h, a);
        swScale = _lerp(0.98, 1.12, a);
      }
    }
    scale *= swScale;

    // Çarpma sarsıntısı
    final shakeP = _seg(t, _tImpact, _tImpact + 0.5);
    final shake = (t >= _tImpact && shakeP < 1)
        ? Offset(math.sin(t * 95) * 9, math.cos(t * 83) * 7) * (1 - shakeP)
        : Offset.zero;
    final flash = t >= _tImpact
        ? (1 - _seg(t, _tImpact, _tImpact + 0.4)) * 0.6
        : 0.0;

    final claw = _seg(t, _tClaw0, _tClaw1);

    final catWidget = Positioned(
      left: x - catW / 2,
      top: baseY - catH,
      width: catW,
      height: catH,
      child: Transform(
        alignment: Alignment.bottomCenter,
        transform: Matrix4.identity()
          ..translate(swDx, swDy + bob)
          ..rotateZ(tilt + swRot)
          ..scale(scale * squashX, scale, 1.0),
        child: Image.asset(
          'assets/intro/cat.png',
          fit: BoxFit.fill,
          filterQuality: FilterQuality.high,
        ),
      ),
    );

    // Kedinin yer gölgesi
    final shadowOpacity = (1 - near) * 0.5 * _seg(t, _tWalk0, _tWalk0 + 0.6);
    final shadow = Positioned(
      left: x - catW * 0.5,
      top: baseY - catH * 0.04,
      width: catW,
      height: catH * 0.08,
      child: Opacity(
        opacity: shadowOpacity,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: const RadialGradient(
              colors: [Color(0xFF000000), Color(0x00000000)],
            ),
          ),
        ),
      ),
    );

    return Transform.translate(
      offset: shake,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Arka plan
          CustomPaint(painter: _BgPainter(t: t, center: Offset(cx, cy))),
          // Logonun arkasındaki mavi hâle
          Positioned(
            left: cx - L * 0.95,
            top: cy - L * 0.95,
            width: L * 1.9,
            height: L * 1.9,
            child: Opacity(
              opacity: logoOpacity * (0.55 + 0.25 * pulse),
              child: Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [Color(0x662F7BFF), Color(0x00050B1E)],
                  ),
                ),
              ),
            ),
          ),
          // Logo
          Positioned(
            left: cx - L / 2 + logoDx,
            top: cy - L / 2,
            width: L,
            height: L,
            child: Opacity(
              opacity: logoOpacity,
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..rotateZ(logoRot)
                  ..scale(logoScale, logoScale, 1.0),
                child: _glassLogo(L),
              ),
            ),
          ),
          shadow,
          catWidget,
          // Koyulaşan kenarlar (vinyet)
          IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 0.95,
                  colors: [
                    Colors.transparent,
                    Colors.black.withOpacity(0.55 + 0.2 * near),
                  ],
                  stops: const [0.55, 1.0],
                ),
              ),
            ),
          ),
          // Tırnak izleri
          if (claw > 0)
            CustomPaint(painter: _ClawPainter(progress: claw, lines: _slashLines(size))),
          // Çarpma parlaması
          if (flash > 0)
            IgnorePointer(
              child: Container(color: const Color(0xFFBFE3FF).withOpacity(flash)),
            ),
        ],
      ),
    );
  }

  /// Camdan ışık geçiyormuş gibi: iki kez çapraz parlama + kenarlarda yıldız parıltıları.
  Widget _glassLogo(double L) {
    final s1 = _seg(t, 0.9, 2.1);
    final rubGlint = _seg(t, 3.9, 5.5);
    Widget logo = Image.asset(
      'assets/intro/logo.png',
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
    );
    Widget sheen(Widget child, double p, double strength) {
      if (p <= 0 || p >= 1) return child;
      return ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (r) => LinearGradient(
          begin: Alignment(-2.2 + 4.4 * p, -1.0),
          end: Alignment(-1.2 + 4.4 * p, 1.0),
          colors: [
            Colors.white.withOpacity(0),
            Colors.white.withOpacity(strength),
            Colors.white.withOpacity(0),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(r),
        child: child,
      );
    }

    logo = sheen(logo, s1, 0.95);
    // Sürtünme sırasında tekrar parlar.
    logo = sheen(logo, rubGlint, 0.8);
    return Stack(
      fit: StackFit.expand,
      children: [
        logo,
        CustomPaint(painter: _SparklePainter(t: t)),
      ],
    );
  }
}

double _easeOutBack(double x) {
  const c1 = 1.70158, c3 = c1 + 1;
  return 1 + c3 * math.pow(x - 1, 3).toDouble() + c1 * math.pow(x - 1, 2).toDouble();
}

// ---------------------------------------------------------------------------
// Arka plan: lacivert palet, ışık hüzmeleri ve süzülen ışık noktaları
// ---------------------------------------------------------------------------

class _BgPainter extends CustomPainter {
  final double t;
  final Offset center;
  _BgPainter({required this.t, required this.center});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(
              (center.dx / size.width) * 2 - 1, (center.dy / size.height) * 2 - 1),
          radius: 1.1,
          colors: const [Color(0xFF173A86), kSurface2, kBg2, kBg],
          stops: const [0.0, 0.35, 0.7, 1.0],
        ).createShader(rect),
    );
    // Yavaş dönen ışık hüzmeleri
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(t * 0.12);
    for (var i = 0; i < 6; i++) {
      canvas.rotate(math.pi / 3);
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(size.longestSide, -size.longestSide * 0.07)
        ..lineTo(size.longestSide, size.longestSide * 0.07)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            colors: [kLight.withOpacity(0.10), kLight.withOpacity(0)],
          ).createShader(Rect.fromLTWH(0, -50, size.longestSide, 100)),
      );
    }
    canvas.restore();
    // Süzülen ışık noktaları
    final rnd = math.Random(5);
    for (var i = 0; i < 34; i++) {
      final bx = rnd.nextDouble() * size.width;
      final by = rnd.nextDouble() * size.height;
      final sp = 12 + rnd.nextDouble() * 24;
      final r = 2 + rnd.nextDouble() * 5;
      final y = (by - t * sp) % (size.height + 20);
      final a = 0.10 + 0.10 * math.sin(t * 1.5 + i);
      canvas.drawCircle(
        Offset(bx, y),
        r,
        Paint()
          ..color = kLight.withOpacity(a.clamp(0.02, 0.25))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BgPainter old) => old.t != t;
}

/// Cam kenarlarında dönüp sönen 4 uçlu yıldız parıltıları.
class _SparklePainter extends CustomPainter {
  final double t;
  _SparklePainter({required this.t});

  @override
  void paint(Canvas canvas, Size size) {
    const spots = [
      Offset(0.10, 0.12),
      Offset(0.90, 0.16),
      Offset(0.88, 0.88),
      Offset(0.14, 0.86),
      Offset(0.50, 0.04),
    ];
    for (var i = 0; i < spots.length; i++) {
      final ph = (t * 0.9 + i * 0.37) % 1.0;
      final a = math.sin(math.pi * ph);
      if (a <= 0.02) continue;
      final c = Offset(spots[i].dx * size.width, spots[i].dy * size.height);
      final r = size.width * 0.05 * a;
      final paint = Paint()
        ..color = Colors.white.withOpacity(0.9 * a)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(c - Offset(r, 0), c + Offset(r, 0), paint);
      canvas.drawLine(c - Offset(0, r), c + Offset(0, r), paint);
      canvas.drawCircle(
        c,
        r * 0.35,
        Paint()
          ..color = kLight.withOpacity(0.6 * a)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SparklePainter old) => old.t != t;
}

/// Pati darbesinden kalan üç tırnak izi: sağ üstten sol alta çizilir.
class _ClawPainter extends CustomPainter {
  final double progress;
  final List<List<Offset>> lines;
  _ClawPainter({required this.progress, required this.lines});

  @override
  void paint(Canvas canvas, Size size) {
    for (var k = 0; k < lines.length; k++) {
      // Her iz biraz farklı zamanda başlar.
      final p = ((progress * 1.4) - k * 0.12).clamp(0.0, 1.0);
      if (p <= 0) continue;
      final pts = lines[k];
      final cut = (pts.length - 1) * p;
      final last = cut.floor();
      final used = <Offset>[...pts.take(last + 1)];
      if (last < pts.length - 1) {
        final f = cut - last;
        used.add(Offset.lerp(pts[last], pts[last + 1], f)!);
      }
      if (used.length < 2) continue;
      // Çizgi boyunca incelen-kalınlaşan şerit
      final left = <Offset>[], right = <Offset>[];
      for (var i = 0; i < used.length; i++) {
        final a = used[math.max(0, i - 1)];
        final b = used[math.min(used.length - 1, i + 1)];
        final d = b - a;
        final len = d.distance == 0 ? 1.0 : d.distance;
        final nrm = Offset(-d.dy / len, d.dx / len);
        final f = i / (pts.length - 1);
        final wd = size.width * 0.011 * math.pow(math.sin(math.pi * f.clamp(0.02, 0.98)), 0.6);
        left.add(used[i] + nrm * wd);
        right.add(used[i] - nrm * wd);
      }
      final path = Path()..moveTo(left.first.dx, left.first.dy);
      for (final o in left.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      for (final o in right.reversed) {
        path.lineTo(o.dx, o.dy);
      }
      path.close();
      canvas.drawPath(
        path,
        Paint()
          ..color = kLight.withOpacity(0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
      canvas.drawPath(path, Paint()..color = const Color(0xFF02040E));
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withOpacity(0.9),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ClawPainter old) => old.progress != progress;
}
