import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

enum VibiMood { idle, thinking, happy, sad, surprised, disgusted }

/// Vibi, das weiße Männchen aus Vibify, hier mit Brille. Es wippt und blinzelt;
/// beim Nachdenken schaut es umher. Gewinnt der Spieler, freut es sich mit,
/// sonst schaut es betrübt; schlägt er eine Figur, staunt es.
/// Angeekelt kneift es die Augen zusammen.
class VibiView extends StatefulWidget {
  final VibiMood mood;
  final double size;

  /// Hat einen Sack über dem Kopf.
  final bool sacked;

  const VibiView({
    super.key,
    this.mood = VibiMood.idle,
    required this.size,
    this.sacked = false,
  });

  @override
  State<VibiView> createState() => _VibiViewState();
}

class _VibiViewState extends State<VibiView> with TickerProviderStateMixin {
  late final _time = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4400),
  );

  AnimationController _blend(VibiMood mood) => AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
    value: widget.mood == mood ? 1 : 0,
  );

  /// Je 1, solange diese Stimmung gilt.
  late final _thinking = _blend(VibiMood.thinking);
  late final _happy = _blend(VibiMood.happy);
  late final _sad = _blend(VibiMood.sad);
  late final _surprised = _blend(VibiMood.surprised);
  late final _disgusted = _blend(VibiMood.disgusted);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Wer Animationen im System abschaltet, sieht ein ruhendes Männchen.
    if (MediaQuery.disableAnimationsOf(context)) {
      _time.stop();
    } else if (!_time.isAnimating) {
      _time.repeat();
    }
  }

  @override
  void didUpdateWidget(VibiView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood == widget.mood) return;
    _thinking.animateTo(widget.mood == VibiMood.thinking ? 1 : 0);
    _happy.animateTo(widget.mood == VibiMood.happy ? 1 : 0);
    _sad.animateTo(widget.mood == VibiMood.sad ? 1 : 0);
    for (final (blend, mood) in [
      (_surprised, VibiMood.surprised),
      (_disgusted, VibiMood.disgusted),
    ]) {
      blend.animateTo(
        widget.mood == mood ? 1 : 0,
        duration: const Duration(milliseconds: 160),
      );
    }
  }

  @override
  void dispose() {
    _time.dispose();
    _thinking.dispose();
    _happy.dispose();
    _sad.dispose();
    _surprised.dispose();
    _disgusted.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size(widget.size, widget.size * 16 / 24),
          painter: VibiPainter(
            _time,
            _thinking,
            _happy,
            _sad,
            _surprised,
            _disgusted,
            sacked: widget.sacked,
          ),
        ),
      ),
    );
  }
}

/// Zeichnet in einem 24 Einheiten breiten Feld. Der Nullpunkt liegt unten in
/// der Mitte auf dem Boden, nach oben wird y kleiner.
class VibiPainter extends CustomPainter {
  static const _white = Colors.white;

  static const _dark = Color(0xFF11161C);

  /// Zeitpunkte im Durchlauf, zu denen es blinzelt.
  static const _blinks = [0.28, 0.35, 0.8];

  static const _frame = Color(0xFF0B0E12);

  /// Setzt den schwarzen Rahmen vom dunklen Hintergrund ab.
  static const _frameEdge = Color(0xFF66727F);

  final Animation<double> time;
  final Animation<double> thinking;
  final Animation<double> happy;
  final Animation<double> sad;
  final Animation<double> surprised;
  final Animation<double> disgusted;
  final bool sacked;

  VibiPainter(
    this.time,
    this.thinking,
    this.happy,
    this.sad,
    this.surprised,
    this.disgusted, {
    this.sacked = false,
  }) : super(
         repaint: Listenable.merge([
           time,
           thinking,
           happy,
           sad,
           surprised,
           disgusted,
         ]),
       );

  /// Schwingung von -1 bis 1, [times]-mal pro Durchlauf. Nur ganze Zahlen,
  /// sonst ruckelt es am Ende des Durchlaufs.
  double _wave(int times) => math.sin(2 * math.pi * time.value * times);

  /// Blickrichtung beim Nachdenken: -1 links, 1 rechts, dazwischen geradeaus.
  double _glance() {
    double turned(double from, double to) =>
        _ramp(time.value, from) - _ramp(time.value, to);
    return turned(0.5, 0.8) - turned(0.02, 0.3);
  }

  /// Weicher Übergang von 0 auf 1 ab [start].
  static double _ramp(double value, double start) =>
      Curves.easeInOut.transform(((value - start) / 0.05).clamp(0, 1));

  @override
  void paint(Canvas canvas, Size size) {
    final wait = Curves.easeInOut.transform(thinking.value);
    final joy = Curves.easeInOut.transform(happy.value);
    final gloom = Curves.easeInOut.transform(sad.value);
    final awe = Curves.easeOut.transform(surprised.value);
    final yuck = Curves.easeOut.transform(disgusted.value);
    double mix(double idle, double cheering, double impatient) =>
        lerpDouble(lerpDouble(idle, cheering, joy), impatient, wait)!;
    final glance = _glance() * wait;

    canvas
      ..save()
      ..scale(size.width / 24)
      ..translate(12, 15.5)
      ..drawOval(
        Rect.fromCenter(center: Offset.zero, width: 15, height: 1),
        _fill(Colors.black38),
      );

    // Unterkante des Körpers; er federt und reckt sich beim Staunen.
    final bottom =
        -3.6 +
        0.7 * gloom -
        1.7 * awe +
        mix(0.35 * _wave(2), 0.6 * _wave(6), 0.15 * _wave(2));
    // Reichen in den Körper hinein, damit beim Wiegen keine Lücke entsteht.
    for (final x in const [-5.4, -2.6, 2.6, 5.4]) {
      _box(canvas, x - 0.9, bottom - 1.8, x + 0.9, 0, _white);
    }

    canvas
      ..save()
      ..rotate(
        mix(0.02 * _wave(1), 0.075 * _wave(2), 0.03 * glance) +
            0.05 * yuck * _wave(16),
      )
      ..translate(0, bottom);
    if (sacked) {
      _box(canvas, -7, -9.2, 7, 0, _white);
      _sack(canvas);
      canvas
        ..restore()
        ..restore();
      return;
    }
    // Oberarme hinter dem Körper, Unterarme davor.
    Offset elbow(double side) =>
        Offset(side * mix(7.9, 10, 9.3), mix(-2.3, -5.2, -3.1) + 0.8 * awe);
    for (final side in const [-1.0, 1.0]) {
      canvas.drawLine(
        Offset(side * 6.6, -4.6),
        elbow(side),
        _stroke(_white, 2.2),
      );
    }
    _box(canvas, -7, -9.2, 7, 0, _white);
    if (awe > 0) {
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(0, -0.9),
          width: 2.2 * awe,
          height: 1.9 * awe,
        ),
        _fill(_dark),
      );
    }
    _glasses(canvas);
    _eyes(
      canvas,
      lerpDouble(_eyelids() * (1 - 0.35 * gloom), 1, awe)!,
      glance,
      joy,
      awe,
      yuck,
    );
    _shine(canvas);
    for (final side in const [-1.0, 1.0]) {
      canvas.drawLine(
        elbow(side),
        Offset(
          side * mix(8.2, 10.8, 9.7),
          mix(-1.6, -9.2 - 0.8 * _wave(6), -1.4) + 1.6 * awe,
        ),
        _stroke(_white, 2.2),
      );
    }
    canvas.restore();
    canvas.restore();
  }

  /// 1 offen, 0 geschlossen.
  double _eyelids() {
    var open = 1.0;
    for (final blink in _blinks) {
      open = math.min(open, (time.value - blink).abs() / 0.025);
    }
    return open;
  }

  void _eyes(
    Canvas canvas,
    double open,
    double glance,
    double joy,
    double awe,
    double yuck,
  ) {
    for (final x in [-_lensX + glance, _lensX + glance]) {
      if (yuck > 0.5) {
        // Zusammengekniffen: > <
        final inward = 1.3 * -x.sign;
        canvas.drawPath(
          Path()
            ..moveTo(x - inward, -6.8)
            ..lineTo(x + inward, -5.2)
            ..lineTo(x - inward, -3.6),
          _stroke(_dark, 0.95)..strokeJoin = StrokeJoin.round,
        );
      } else if (awe > 0.5) {
        // Große, runde Augen mit Glanzpunkt.
        canvas
          ..drawCircle(Offset(x, -5.2), 1.9 * awe, _fill(_dark))
          ..drawCircle(Offset(x + 0.6, -5.9), 0.6, _fill(_white));
      } else if (joy > 0.5) {
        // Lachende Augen.
        canvas.drawArc(
          Rect.fromCenter(center: Offset(x, -4.7), width: 2.8, height: 2.4),
          math.pi,
          math.pi,
          false,
          _stroke(_dark, 0.8),
        );
      } else if (open > 0.2) {
        final half = 1.4 * open;
        _box(canvas, x - 0.8, -5.2 - half, x + 0.8, -5.2 + half, _dark);
      } else {
        canvas.drawArc(
          Rect.fromCenter(center: Offset(x, -5.5), width: 2.8, height: 1.8),
          0,
          math.pi,
          false,
          _stroke(_dark, 0.7),
        );
      }
    }
  }

  static const _lensX = 4.15;

  /// Gläser mit weichen Ecken, außen etwas breiter als der Kopf.
  static final _lenses = [
    for (final x in const [-_lensX, _lensX])
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, -5.2), width: 6.2, height: 5.5),
        const Radius.circular(2.1),
      ),
  ];

  /// Schwarze Brille, die links und rechts über den Kopf hinausragt.
  void _glasses(Canvas canvas) {
    for (final lens in _lenses) {
      canvas
        ..drawRRect(lens, _stroke(_frameEdge, 1.3))
        ..drawRRect(lens, _fill(const Color(0xFFE9F3FC)));
    }
    canvas.drawLine(
      const Offset(-1.2, -5.9),
      const Offset(1.2, -5.9),
      _stroke(_frame, 0.9),
    );
    for (final lens in _lenses) {
      canvas.drawRRect(lens, _stroke(_frame, 0.9));
    }
  }

  /// Glanz, der ab und zu über die Gläser läuft.
  void _shine(Canvas canvas) {
    final shine = (time.value - 0.5) / 0.14;
    if (shine <= 0 || shine >= 1) return;
    for (final lens in _lenses) {
      final at = lens.center.dx - 6 + 12 * shine;
      canvas
        ..save()
        ..clipRRect(lens.deflate(0.5))
        ..drawLine(
          Offset(at + 1.5, -8.4),
          Offset(at - 1.5, -2),
          _stroke(Colors.white70, 1),
        )
        ..restore();
    }
  }

  /// Umgestülpter Jutesack bis zum unteren Körper, unten zugeschnürt.
  void _sack(Canvas canvas) {
    const cloth = Color(0xFF93663F), fold = Color(0xFF6D4827);
    final bag = Path()
      ..moveTo(-7.9, -3.2)
      ..cubicTo(-9.2, -5.5, -8.9, -8.2, -8.2, -9.6)
      ..quadraticBezierTo(-8.9, -11.6, -7, -11.2)
      ..quadraticBezierTo(-3.4, -10.2, 0, -10.8)
      ..quadraticBezierTo(3.6, -11.4, 6.8, -11)
      ..quadraticBezierTo(8.8, -11.5, 8.2, -9.4)
      ..cubicTo(8.9, -8, 9.2, -5.4, 7.9, -3.2)
      ..close();
    // Saum unter der Schnur, in Falten.
    final hem = Path()
      ..moveTo(-7.7, -3.2)
      ..lineTo(-8.5, -1.7)
      ..quadraticBezierTo(-6.9, -0.9, -5.5, -1.7)
      ..quadraticBezierTo(-3.8, -0.8, -2, -1.6)
      ..quadraticBezierTo(0, -0.8, 1.9, -1.6)
      ..quadraticBezierTo(3.8, -0.8, 5.5, -1.7)
      ..quadraticBezierTo(7, -0.9, 8.5, -1.7)
      ..lineTo(7.7, -3.2)
      ..close();
    final crease = _stroke(fold, 0.45);
    canvas
      ..drawPath(hem, _fill(const Color(0xFF7F5633)))
      ..drawPath(bag, _fill(cloth))
      ..save()
      ..clipPath(bag)
      // Schatten rechts, damit der Sack rund wirkt.
      ..drawPath(
        Path()
          ..moveTo(6.4, -12)
          ..quadraticBezierTo(5, -7, 6.2, -3)
          ..lineTo(10, -3)
          ..lineTo(10, -12)
          ..close(),
        _fill(const Color(0x336D4827)),
      )
      ..restore()
      ..drawPath(
        Path()
          ..moveTo(-6.9, -9.8)
          ..quadraticBezierTo(-5.6, -9.2, -4.9, -8)
          ..moveTo(6.9, -9.6)
          ..quadraticBezierTo(5.8, -9.1, 5.2, -8.1)
          ..moveTo(-5.2, -3.4)
          ..quadraticBezierTo(-5.4, -4.6, -4.7, -5.6)
          ..moveTo(-1, -3.4)
          ..quadraticBezierTo(-0.6, -4.4, -1, -5.2)
          ..moveTo(4.6, -3.4)
          ..quadraticBezierTo(5, -4.8, 4.2, -5.9),
        crease,
      )
      // Aufgenähter Flicken.
      ..save()
      ..translate(2.4, -7.6)
      ..rotate(0.14);
    _box(canvas, -1.5, -1.3, 1.5, 1.3, const Color(0xFFAF8152));
    for (final (from, to) in const [
      (Offset(-1.9, -0.6), Offset(-1.1, -0.6)),
      (Offset(-1.9, 0.6), Offset(-1.1, 0.6)),
      (Offset(1.1, -0.6), Offset(1.9, -0.6)),
      (Offset(1.1, 0.6), Offset(1.9, 0.6)),
      (Offset(-0.5, -1.7), Offset(-0.5, -0.9)),
      (Offset(0.6, -1.7), Offset(0.6, -0.9)),
      (Offset(-0.5, 0.9), Offset(-0.5, 1.7)),
      (Offset(0.6, 0.9), Offset(0.6, 1.7)),
    ]) {
      canvas.drawLine(from, to, _stroke(fold, 0.3));
    }
    canvas.restore();
    // Schnur mit Schleife.
    const rope = Color(0xFFD9B98A);
    canvas
      ..drawLine(
        const Offset(-7.8, -3.1),
        const Offset(7.8, -3.1),
        _stroke(rope, 0.8),
      )
      ..drawLine(
        const Offset(-3, -3),
        const Offset(-3.8, -1.2),
        _stroke(rope, 0.55),
      )
      ..drawLine(
        const Offset(-3, -3),
        const Offset(-2.3, -1.4),
        _stroke(rope, 0.55),
      )
      ..drawCircle(const Offset(-3, -3.1), 0.75, _fill(rope));
  }

  void _box(
    Canvas canvas,
    double left,
    double top,
    double right,
    double bottom,
    Color color,
  ) => canvas.drawRRect(
    RRect.fromLTRBR(left, top, right, bottom, const Radius.circular(0.35)),
    _fill(color),
  );

  Paint _fill(Color color) => Paint()..color = color;

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;

  @override
  bool shouldRepaint(VibiPainter old) =>
      old.time != time || old.sacked != sacked;
}
