import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Ausgang der Partie in Comicschrift über dem Brett. Ploppt auf und pulsiert,
/// bis ein Tipp es schließt.
class ResultBanner extends StatefulWidget {
  final String text;
  final Color color;
  final VoidCallback onClose;
  const ResultBanner({
    super.key,
    required this.text,
    required this.color,
    required this.onClose,
  });

  @override
  State<ResultBanner> createState() => _ResultBannerState();
}

class _ResultBannerState extends State<ResultBanner>
    with TickerProviderStateMixin {
  late final _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pop.value = 1;
      _pulse.reset();
    } else if (!_pulse.isAnimating) {
      _pop.forward();
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    liveRegion: true,
    label: widget.text,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onClose,
      child: AnimatedBuilder(
        animation: Listenable.merge([_pop, _pulse]),
        builder: (context, child) => DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(
              alpha: 0.5 * (_pop.value * 4).clamp(0, 1),
            ),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Transform.scale(
            scale:
                Curves.elasticOut.transform(_pop.value) *
                (1 + 0.06 * math.sin(2 * math.pi * _pulse.value)),
            child: child,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: FittedBox(
            child: CustomPaint(
              size: _LettersPainter.sizeOf(widget.text),
              painter: _LettersPainter(widget.text, widget.color),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Dicke, abwechselnd gekippte Buchstaben mit weißem und dunklem Rand.
class _LettersPainter extends CustomPainter {
  static const _size = 100.0, _margin = 24.0;

  final String text;
  final Color color;
  const _LettersPainter(this.text, this.color);

  static TextPainter _letter(String letter, Paint paint) => TextPainter(
    text: TextSpan(
      text: letter,
      style: TextStyle(
        fontFamily: 'Nunito',
        fontSize: _size,
        height: 1,
        fontWeight: FontWeight.w900,
        fontVariations: const [FontVariation.weight(1000)],
        foreground: paint,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  static double _widthOf(String letter) {
    final painter = _letter(letter, Paint());
    final width = painter.width;
    painter.dispose();
    return width + 4;
  }

  static Size sizeOf(String text) => Size(
    text.split('').fold(2 * _margin, (sum, letter) => sum + _widthOf(letter)),
    _size + 2 * _margin,
  );

  @override
  void paint(Canvas canvas, Size size) {
    Paint edge(double width, Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    const dark = Color(0xFF05080B);
    final deep = Color.lerp(color, Colors.black, 0.35)!;
    // Schicht für Schicht, damit kein Rand den Nachbarbuchstaben verdeckt.
    for (final (offset, paint) in [
      (9.0, edge(30, dark)),
      (0.0, edge(30, dark)),
      (0.0, edge(18, Colors.white)),
      (5.0, Paint()..color = deep),
      (0.0, Paint()..color = color),
    ]) {
      var x = _margin;
      for (final (index, letter) in text.split('').indexed) {
        final side = index.isEven ? -1 : 1;
        final painter = _letter(letter, paint);
        canvas
          ..save()
          ..translate(x + painter.width / 2, size.height / 2 + side * 4)
          ..rotate(side * 0.06);
        painter.paint(
          canvas,
          Offset(-painter.width / 2, offset - painter.height / 2),
        );
        canvas.restore();
        x += painter.width + 4;
        painter.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(_LettersPainter old) =>
      old.text != text || old.color != color;
}
