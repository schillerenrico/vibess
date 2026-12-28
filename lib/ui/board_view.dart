import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../chess/game.dart';
import '../chess/position.dart';
import 'pieces.dart';
import 'rubble.dart';
import 'theme.dart';

/// Schachbrett. Unterscheidet sich das neue Brett vom alten, gleiten die
/// Figuren an ihren neuen Platz.
class BoardView extends StatefulWidget {
  final Uint8List board;

  /// Aus Sicht von Schwarz.
  final bool flipped;
  final int? selected;

  /// Felder mit Punkt: Dorthin darf die gewählte Figur.
  final Set<int> allowed;

  /// Felder mit Kreuz: Dorthin könnte sie, darf aber gerade nicht.
  final Set<int> forbidden;

  /// In [markColor] hervorgehobene Felder.
  final Set<int> marked;
  final Color markColor;

  /// König im Schach.
  final int? check;

  /// Vorgeschlagener Zug als weißer Pfeil.
  final (int, int)? arrow;

  /// Feld des besiegten Königs, er zerbröckelt.
  final int? fallen;

  /// Eine Figur zieht los; [captured] ist die geschlagene Figur oder 0.
  final void Function(int captured)? onMoved;

  /// Zeigt beim Schlagen, was es dem Spieler unten bringt oder ihn kostet.
  final bool showGains;

  final void Function(int square)? onTap;

  /// Darf diese Figur mit dem Finger gezogen werden?
  final bool Function(int square)? canDrag;

  /// Losgelassen; ohne Ziel, wenn das neben dem Brett war.
  final void Function(int from, int? to)? onDrop;

  const BoardView({
    super.key,
    required this.board,
    this.flipped = false,
    this.selected,
    this.allowed = const {},
    this.forbidden = const {},
    this.marked = const {},
    this.markColor = const Color(0x4DE0A060),
    this.check,
    this.arrow,
    this.fallen,
    this.onMoved,
    this.showGains = false,
    this.onTap,
    this.canDrag,
    this.onDrop,
  });

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> with TickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1,
  );

  late final _crumble = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
    value: widget.fallen == null ? 0 : 1,
  );

  /// Ring und Punkte nach dem Schlagen.
  late final _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
    value: 1,
  );
  int _burstSquare = 0, _burstPoints = 0;

  /// Zielfeld zu Startfeld der gerade gleitenden Figuren.
  Map<int, int> _slides = const {};

  int? _dragged;
  Offset _finger = Offset.zero;

  /// Von Hand abgelegte Figuren gleiten nicht noch einmal.
  int? _dropped;

  @override
  void didUpdateWidget(BoardView old) {
    super.didUpdateWidget(old);
    if (old.fallen != widget.fallen) {
      widget.fallen == null ? _crumble.value = 0 : _crumble.forward(from: 0);
    }
    final before = old.board, after = widget.board;
    final gone = <int>[], arrived = <int>[];
    for (var s = 0; s < 120; s++) {
      if (s & 0x88 != 0 || before[s] == after[s]) continue;
      if (before[s] != 0) gone.add(s);
      if (after[s] != 0) arrived.add(s);
    }
    if (arrived.isEmpty && gone.isEmpty) return;
    final slides = <int, int>{};
    for (final to in arrived) {
      if (to == _dropped) continue;
      // Zuerst dieselbe Figur, bei einer Umwandlung den Bauern.
      bool same(int from) => before[from] == after[to];
      bool promoted(int from) =>
          colorOf(before[from]) == colorOf(after[to]) &&
          (kindOf(before[from]) == pawn || kindOf(after[to]) == pawn);
      final source = gone.where(same).followedBy(gone.where(promoted));
      if (source.isNotEmpty && source.first != to) slides[to] = source.first;
    }
    _dropped = null;
    _slides = slides;
    slides.isEmpty ? _slide.value = 1 : _slide.forward(from: 0);

    final captured = _capturedIn(before, after, gone, arrived);
    if (captured != 0 && widget.showGains) {
      final own = widget.flipped ? black : white;
      _burstSquare = arrived.first;
      _burstPoints =
          pieceValues[kindOf(captured)] * (colorOf(captured) == own ? -1 : 1);
      _burst.forward(from: 0);
    }
    // Der Empfänger darf seinen Zustand ändern, das geht erst nach dem Aufbau.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onMoved?.call(captured);
    });
  }

  static int _capturedIn(
    Uint8List before,
    Uint8List after,
    List<int> gone,
    List<int> arrived,
  ) {
    int count(Uint8List board) => board.where((piece) => piece != 0).length;
    if (arrived.isEmpty || count(after) >= count(before)) return 0;
    final mover = colorOf(after[arrived.first]);
    // Auch en passant, wo das Zielfeld leer war.
    return gone
        .map((square) => before[square])
        .firstWhere((piece) => colorOf(piece) != mover, orElse: () => 0);
  }

  @override
  void dispose() {
    _slide.dispose();
    _crumble.dispose();
    _burst.dispose();
    super.dispose();
  }

  int? _squareAt(Offset at, double cell) {
    final column = (at.dx / cell).floor(), row = (at.dy / cell).floor();
    if (column < 0 || column > 7 || row < 0 || row > 7) return null;
    return widget.flipped
        ? squareOf(7 - column, row)
        : squareOf(column, 7 - row);
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, box) {
          final cell = box.maxWidth / 8;
          return GestureDetector(
            onTapUp: (details) {
              final square = _squareAt(details.localPosition, cell);
              if (square != null) widget.onTap?.call(square);
            },
            onPanDown: (details) => _finger = details.localPosition,
            onPanStart: (_) {
              final square = _squareAt(_finger, cell);
              if (square != null && (widget.canDrag?.call(square) ?? false)) {
                setState(() => _dragged = square);
              }
            },
            onPanUpdate: (details) {
              if (_dragged == null) return;
              setState(() => _finger = details.localPosition);
            },
            onPanCancel: () => setState(() => _dragged = null),
            onPanEnd: (_) {
              final from = _dragged;
              if (from == null) return;
              final to = _squareAt(_finger, cell);
              setState(() => _dragged = null);
              if (to == from) return;
              _dropped = widget.allowed.contains(to) ? to : null;
              widget.onDrop?.call(from, to);
            },
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.infinite,
                painter: _BoardPainter(this, widget),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BoardPainter extends CustomPainter {
  final BoardView view;
  final Animation<double> slide, crumble, burst;
  final int burstSquare, burstPoints;
  final Map<int, int> slides;
  final int? dragged;
  final Offset finger;

  _BoardPainter(_BoardViewState state, this.view)
    : slide = state._slide,
      crumble = state._crumble,
      burst = state._burst,
      burstSquare = state._burstSquare,
      burstPoints = state._burstPoints,
      slides = state._slides,
      dragged = state._dragged,
      finger = state._finger,
      super(
        repaint: Listenable.merge([state._slide, state._crumble, state._burst]),
      );

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 8;
    Rect rectOf(int square) {
      final file = fileOf(square), rank = rankOf(square);
      return Rect.fromLTWH(
        (view.flipped ? 7 - file : file) * cell,
        (view.flipped ? rank : 7 - rank) * cell,
        cell,
        cell,
      );
    }

    final squares = [
      for (var s = 0; s < 120; s++)
        if (s & 0x88 == 0) s,
    ];
    // Das Brett liegt mit runden Ecken im Rahmen.
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(cell * 0.2),
        ),
      );
    for (final square in squares) {
      final rect = rectOf(square);
      void fill(Color color) => canvas.drawRect(rect, Paint()..color = color);
      fill(
        (fileOf(square) + rankOf(square)).isOdd
            ? Palette.lightSquare
            : Palette.darkSquare,
      );
      if (view.marked.contains(square)) fill(view.markColor);
      // Schlagbare Figuren stehen auf einem helleren Feld statt auf einem Punkt.
      if (view.allowed.contains(square) && view.board[square] != 0) {
        fill(const Color(0x80566A80));
      }
      if (square == view.check) fill(const Color(0x80D9483F));
    }
    canvas.restore();

    final t = Curves.easeOutCubic.transform(slide.value);
    for (final square in squares) {
      final piece = view.board[square];
      if (piece == 0 ||
          square == dragged ||
          square == view.fallen ||
          slides.containsKey(square)) {
        continue;
      }
      paintPiece(canvas, piece, rectOf(square));
    }
    slides.forEach((to, from) {
      if (to == dragged || to == view.fallen) return;
      paintPiece(
        canvas,
        view.board[to],
        Rect.lerp(rectOf(from), rectOf(to), t)!,
      );
    });

    if (view.fallen case final square?) {
      final tones = rubbleTones(colorOf(view.board[square]));
      paintRubble(
        canvas,
        rectOf(square),
        crumble.value,
        light: tones.light,
        dark: tones.dark,
      );
    }

    for (final square in view.allowed) {
      if (view.board[square] != 0) continue;
      canvas.drawCircle(
        rectOf(square).center,
        cell * 0.095,
        Paint()..color = _marker,
      );
    }
    for (final square in view.forbidden) {
      _cross(canvas, rectOf(square));
    }
    if (burst.value < 1) _paintBurst(canvas, rectOf(burstSquare));
    if (view.arrow case (final from, final to)?) {
      _arrow(canvas, rectOf(from).center, rectOf(to).center, cell);
    }
    if (dragged case final square?) {
      final rect = Rect.fromCenter(
        center: finger - Offset(0, cell * 0.3),
        width: cell * _heldScale,
        height: cell * _heldScale,
      );
      paintPiece(canvas, view.board[square], rect, shadow: false);
    }
  }

  /// So groß ist eine Figur, während man sie hält.
  static const _heldScale = 1.3;

  /// Farbe von Punkten und Kreuzen.
  static const _marker = Color(0xFF566577);

  /// Zwei aufgehende Ringe, ein paar Funken und die gewonnenen Punkte.
  void _paintBurst(Canvas canvas, Rect cell) {
    // Beginnt, wenn die Figur ankommt.
    final time = (burst.value - 0.18) / 0.82;
    if (time <= 0) return;
    final size = cell.width, center = cell.center;
    final gain = burstPoints > 0;
    final color = gain ? const Color(0xFF3EE07A) : const Color(0xFFFF4D4D);
    void ring(double start, double alpha) {
      final t = ((time - start) / 0.6).clamp(0.0, 1.0);
      if (t <= 0 || t >= 1) return;
      final width = size * 0.17 * (1 - t);
      canvas.drawCircle(
        center,
        size * (0.3 + 0.52 * Curves.easeOutCubic.transform(t)) - width / 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = color.withValues(alpha: alpha),
      );
    }

    ring(0, 0.7);
    ring(0.2, 0.35);
    for (final (index, angle) in const [-0.45, 0.35, 3.3].indexed) {
      final t = Curves.easeOut.transform((time / 0.85).clamp(0, 1));
      final at = center + Offset.fromDirection(angle, size * (0.2 + 0.45 * t));
      final radius = size * 0.055 * math.sin(math.pi * t);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(index + t * 1.5)
        ..drawRect(
          Rect.fromCircle(center: Offset.zero, radius: radius),
          Paint()..color = color,
        )
        ..restore();
    }
    final rise = Curves.easeOutBack.transform((time / 0.25).clamp(0, 1));
    final fade = ((1 - time) / 0.15).clamp(0.0, 1.0);
    final text = TextPainter(
      text: TextSpan(
        text: '${gain ? '+' : '−'}${burstPoints.abs()}',
        style:
            textStyle(
              size * 0.3,
              weight: 900,
              color: color.withValues(alpha: fade),
            ).copyWith(
              fontFamily: 'Nunito',
              // Lesbar auch vor einer Figur.
              shadows: [
                for (final side in const [-1.0, 1.0])
                  for (final up in const [-1.0, 1.0])
                    Shadow(
                      color: Palette.background.withValues(alpha: fade),
                      offset: Offset(side, up) * (size * 0.03),
                    ),
              ],
            ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(
      canvas,
      center - Offset(text.width / 2, text.height / 2 + size * 0.6 * rise),
    );
    text.dispose();
  }

  void _cross(Canvas canvas, Rect cell) {
    final arm = cell.width * 0.078;
    final path = Path()
      ..moveTo(cell.center.dx - arm, cell.center.dy - arm)
      ..relativeLineTo(arm * 2, arm * 2)
      ..moveTo(cell.center.dx + arm, cell.center.dy - arm)
      ..relativeLineTo(-arm * 2, arm * 2);
    _line(canvas, path, cell.width * 0.095, _marker);
  }

  /// Beim Springer abgewinkelt wie sein Zug: erst der lange, dann der kurze
  /// Schenkel.
  void _arrow(Canvas canvas, Offset from, Offset to, double cell) {
    final way = to - from;
    final columns = (way.dx / cell).round().abs();
    final rows = (way.dy / cell).round().abs();
    final isKnight = columns + rows == 3 && columns > 0 && rows > 0;
    final corner = !isKnight
        ? from
        : (rows > columns ? Offset(from.dx, to.dy) : Offset(to.dx, from.dy));
    final firstWay = (isKnight ? corner : to) - from;
    final lastWay = to - corner;
    final direction = lastWay / lastWay.distance;
    final start = from + firstWay / firstWay.distance * cell * 0.36;
    final tip = to - direction * cell * 0.36;
    final side = Offset(-direction.dy, direction.dx);
    final path = Path()..moveTo(start.dx, start.dy);
    if (isKnight) path.lineTo(corner.dx, corner.dy);
    path.lineTo(tip.dx, tip.dy);
    final head = cell * 0.17;
    for (final s in const [1, -1]) {
      final end = tip - direction * head + side * head * s.toDouble();
      path
        ..moveTo(end.dx, end.dy)
        ..lineTo(tip.dx, tip.dy);
    }
    _line(canvas, path, cell * 0.17, Palette.background);
    _line(canvas, path, cell * 0.075, Colors.white);
  }

  void _line(Canvas canvas, Path path, double width, Color color) =>
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, width)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

  @override
  bool shouldRepaint(_BoardPainter old) => true;
}
