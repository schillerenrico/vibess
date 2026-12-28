import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../chess/position.dart';

/// Farbrollen; Weiß und Schwarz nutzen dieselben Formen.
enum _Tone { body, high, deep, crown, collar }

const _whiteTones = {
  _Tone.body: Color(0xFFC5D4E2),
  _Tone.high: Color(0xFFF3FBFF),
  _Tone.deep: Color(0xFF7594A7),
  _Tone.crown: Color(0xFFF3FBFF),
  _Tone.collar: Color(0xFF7594A7),
};
const _blackTones = {
  _Tone.body: Color(0xFF3B4C60),
  _Tone.high: Color(0xFF566D86),
  _Tone.deep: Color(0xFF111820),
  _Tone.crown: Color(0xFF566D86),
  _Tone.collar: Color(0xFF111820),
};

/// Kontur der schwarzen Figuren.
const _outline = Color(0xFF8298AF);

class _Layer {
  final Path path;
  final _Tone tone;

  /// 0 füllt die Form, sonst ist es eine Linie dieser Breite.
  final double stroke;
  const _Layer(this.path, this.tone, [this.stroke = 0]);
}

class _Shape {
  final List<_Layer> layers;

  /// Umriss für die Kontur.
  final Path silhouette;

  /// Kreuz des Königs, liegt mit eigener Kontur über allem.
  final Path? cross;
  const _Shape(this.silhouette, this.layers, [this.cross]);
}

/// Seitenlänge des Feldes, in dem die Formen gezeichnet sind.
const _unit = 405.0;

/// Zeichnet die Figur in das Feld [cell].
void paintPiece(Canvas canvas, int piece, Rect cell, {bool shadow = true}) {
  final kind = kindOf(piece);
  final isBlack = colorOf(piece) == black;
  final tones = isBlack ? _blackTones : _whiteTones;
  final shape = _shapes[kind]!;
  canvas
    ..save()
    ..translate(cell.left, cell.top)
    ..scale(cell.width / _unit);
  if (shadow) {
    canvas.drawOval(
      const Rect.fromLTRB(98, 240, 312, 384),
      Paint()..color = const Color(0x3D000000),
    );
  }
  for (final layer in shape.layers) {
    final paint = Paint()..color = tones[layer.tone]!;
    if (layer.stroke > 0) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = layer.stroke
        ..strokeCap = StrokeCap.round;
    }
    canvas.drawPath(layer.path, paint);
  }
  final contour = Paint()
    ..color = _outline
    ..style = PaintingStyle.stroke
    ..strokeWidth = 14
    ..strokeJoin = StrokeJoin.round;
  if (isBlack) canvas.drawPath(shape.silhouette, contour);
  if (shape.cross case final cross?) {
    if (isBlack) {
      canvas.drawPath(cross, contour..strokeWidth = 24);
    } else {
      canvas.drawPath(
        cross.shift(const Offset(0, -18)),
        Paint()..color = tones[_Tone.high]!,
      );
    }
    canvas.drawPath(cross, Paint()..color = tones[_Tone.deep]!);
  }
  canvas.restore();
}

/// Helle und dunkle Farbe der Bruchstücke eines Königs.
({Color light, Color dark}) rubbleTones(int color) => color == black
    ? (light: _outline, dark: _blackTones[_Tone.body]!)
    : (light: _whiteTones[_Tone.body]!, dark: _whiteTones[_Tone.deep]!);

/// Figur als eigenes Widget, etwa für die Farbwahl.
class PieceView extends StatelessWidget {
  final int piece;
  final double size;
  const PieceView(this.piece, {super.key, required this.size});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _PiecePainter(piece));
}

class _PiecePainter extends CustomPainter {
  final int piece;
  const _PiecePainter(this.piece);

  @override
  void paint(Canvas canvas, Size size) =>
      paintPiece(canvas, piece, Offset.zero & size);

  @override
  bool shouldRepaint(_PiecePainter old) => old.piece != piece;
}

final _shapes = {
  pawn: _pawnShape(),
  knight: _knightShape(),
  bishop: _bishopShape(),
  rook: _rookShape(),
  queen: _queenShape(),
  king: _kingShape(),
};

Path _circle(double x, double y, double radius) =>
    Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: radius));

Path _join(Path a, Path b) => Path.combine(PathOperation.union, a, b);

/// Durchhängender Bogen, etwa der Hals.
Path _sag(double left, double right, double y, double depth) => Path()
  ..moveTo(left, y)
  ..quadraticBezierTo((left + right) / 2, y + depth * 2, right, y);

/// Stehender Sockel mit runder Unterkante.
Path _foot(double left, double right, double top, double side, double low) =>
    Path()
      ..moveTo(left, top)
      ..lineTo(left, side)
      ..cubicTo(left, low, right, low, right, side)
      ..lineTo(right, top)
      ..close();

Path _mirrored(Path path) => _join(
  path,
  path.transform(
    (Matrix4.identity()
          ..translateByDouble(406, 0, 0, 1)
          ..scaleByDouble(-1, 1, 1, 1))
        .storage,
  ),
);

_Shape _pawnShape() {
  final body = Path()
    ..moveTo(160, 185)
    ..lineTo(128, 240)
    ..cubicTo(118, 258, 114, 272, 114, 285)
    ..cubicTo(114, 377, 291, 377, 291, 285)
    ..cubicTo(291, 272, 287, 258, 277, 240)
    ..lineTo(245, 185)
    ..close();
  final all = _join(body, _circle(202, 138, 69));
  return _Shape(all, [
    _Layer(all, _Tone.body),
    _Layer(_circle(188, 121, 27), _Tone.high),
    _Layer(_sag(172, 234, 200, 8), _Tone.deep, 13),
  ]);
}

_Shape _knightShape() {
  final all = Path()
    ..moveTo(119, 45)
    ..quadraticBezierTo(120, 24, 134, 33)
    ..lineTo(171, 57)
    ..quadraticBezierTo(200, 40, 245, 40)
    ..cubicTo(295, 40, 315, 75, 315, 110)
    ..lineTo(315, 300)
    ..cubicTo(315, 377, 125, 377, 125, 290)
    ..cubicTo(125, 250, 140, 225, 166, 206)
    ..cubicTo(140, 232, 104, 226, 85, 203)
    ..cubicTo(70, 186, 60, 165, 64, 145)
    ..quadraticBezierTo(66, 133, 80, 123)
    ..lineTo(122, 91)
    ..close();
  final mane = Path()
    ..moveTo(119, 45)
    ..quadraticBezierTo(120, 24, 134, 33)
    ..lineTo(171, 57)
    ..quadraticBezierTo(200, 40, 245, 40)
    ..cubicTo(295, 40, 315, 75, 315, 125)
    ..cubicTo(300, 88, 280, 82, 245, 82)
    ..lineTo(180, 82)
    ..cubicTo(162, 80, 148, 70, 139, 60)
    ..quadraticBezierTo(133, 80, 140, 100)
    ..lineTo(122, 91)
    ..close();
  final muzzle = Path()
    ..moveTo(122, 91)
    ..lineTo(80, 123)
    ..quadraticBezierTo(66, 133, 64, 145)
    ..cubicTo(60, 165, 68, 184, 80, 197)
    ..quadraticBezierTo(86, 180, 104, 162)
    ..lineTo(141, 124)
    ..quadraticBezierTo(146, 104, 122, 91)
    ..close();
  final eye = Path()
    ..addRRect(RRect.fromLTRBR(174, 128, 198, 166, const Radius.circular(12)));
  return _Shape(all, [
    _Layer(all, _Tone.body),
    _Layer(mane, _Tone.high),
    _Layer(muzzle, _Tone.high),
    _Layer(eye, _Tone.deep),
    _Layer(
      Path()
        ..moveTo(178, 212)
        ..quadraticBezierTo(228, 246, 270, 201),
      _Tone.deep,
      13,
    ),
  ]);
}

_Shape _bishopShape() {
  final ball = Path()..addOval(const Rect.fromLTRB(168, 26, 236, 84));
  final body = Path()
    ..moveTo(180, 76)
    ..lineTo(225, 76)
    ..lineTo(263, 118)
    ..quadraticBezierTo(271, 127, 266, 138)
    ..lineTo(228, 216)
    ..lineTo(283, 160)
    ..quadraticBezierTo(292, 151, 301, 162)
    ..cubicTo(318, 182, 326, 205, 326, 230)
    ..cubicTo(326, 290, 270, 327, 203, 327)
    ..cubicTo(130, 327, 78, 285, 78, 225)
    ..cubicTo(78, 195, 90, 174, 108, 155)
    ..close();
  final notch = Path()
    ..moveTo(228, 216)
    ..lineTo(283, 160)
    ..quadraticBezierTo(292, 151, 302, 164)
    ..quadraticBezierTo(303, 172, 294, 177)
    ..close();
  final foot = _foot(128, 278, 295, 315, 374);
  return _Shape(_join(_join(ball, body), foot), [
    _Layer(foot, _Tone.deep),
    _Layer(body, _Tone.body),
    _Layer(ball, _Tone.body),
    _Layer(_sag(187, 218, 80, 4), _Tone.deep, 13),
    _Layer(notch, _Tone.deep),
    _Layer(
      Path()
        ..moveTo(135, 186)
        ..lineTo(187, 127),
      _Tone.high,
      30,
    ),
  ]);
}

_Shape _rookShape() {
  final all = Path()
    ..moveTo(83, 120)
    ..cubicTo(85, 90, 105, 65, 122, 55)
    ..quadraticBezierTo(130, 52, 135, 62)
    ..lineTo(143, 80)
    ..lineTo(157, 78)
    ..lineTo(157, 45)
    ..quadraticBezierTo(157, 35, 167, 35)
    ..lineTo(238, 35)
    ..quadraticBezierTo(248, 35, 248, 45)
    ..lineTo(248, 78)
    ..lineTo(263, 80)
    ..lineTo(271, 62)
    ..quadraticBezierTo(276, 52, 284, 55)
    ..cubicTo(301, 65, 321, 90, 323, 120)
    ..lineTo(323, 180)
    ..cubicTo(323, 225, 301, 238, 290, 248)
    ..lineTo(290, 300)
    ..cubicTo(290, 373, 116, 373, 116, 300)
    ..lineTo(116, 248)
    ..cubicTo(105, 238, 83, 225, 83, 180)
    ..close();
  final sides = _mirrored(
    Path()
      ..moveTo(83, 120)
      ..cubicTo(85, 90, 105, 65, 122, 55)
      ..quadraticBezierTo(130, 52, 135, 62)
      ..lineTo(143, 82)
      ..cubicTo(122, 100, 118, 122, 134, 138)
      ..lineTo(122, 160)
      ..quadraticBezierTo(113, 172, 100, 164)
      ..cubicTo(86, 152, 83, 140, 83, 120)
      ..close(),
  );
  final back = Path()
    ..moveTo(157, 45)
    ..quadraticBezierTo(157, 35, 167, 35)
    ..lineTo(238, 35)
    ..quadraticBezierTo(248, 35, 248, 45)
    ..lineTo(248, 80)
    ..quadraticBezierTo(203, 68, 157, 80)
    ..close();
  final front = Path()
    ..moveTo(152, 164)
    ..quadraticBezierTo(203, 180, 254, 164)
    ..lineTo(262, 194)
    ..quadraticBezierTo(262, 200, 254, 201)
    ..quadraticBezierTo(203, 208, 152, 201)
    ..quadraticBezierTo(144, 200, 145, 194)
    ..close();
  return _Shape(all, [
    _Layer(all, _Tone.body),
    _Layer(sides, _Tone.high),
    _Layer(back, _Tone.high),
    _Layer(
      Path()..addOval(const Rect.fromLTRB(142, 110, 264, 184)),
      _Tone.deep,
    ),
    _Layer(front, _Tone.high),
    _Layer(_sag(138, 268, 258, 6), _Tone.deep, 13),
  ]);
}

_Shape _queenShape() {
  final crown = Path()
    ..moveTo(55, 93)
    ..lineTo(107, 91)
    ..lineTo(107, 47)
    ..quadraticBezierTo(109, 34, 122, 40)
    ..lineTo(158, 56)
    ..lineTo(194, 25)
    ..quadraticBezierTo(203, 17, 212, 25)
    ..lineTo(248, 56)
    ..lineTo(284, 40)
    ..quadraticBezierTo(297, 34, 299, 47)
    ..lineTo(299, 91)
    ..lineTo(351, 93)
    ..lineTo(280, 200)
    ..lineTo(126, 200)
    ..close();
  final body = Path()
    ..moveTo(55, 94)
    ..quadraticBezierTo(38, 96, 46, 109)
    ..cubicTo(100, 160, 131, 215, 133, 282)
    ..cubicTo(133, 329, 273, 329, 273, 282)
    ..cubicTo(275, 215, 306, 160, 360, 109)
    ..quadraticBezierTo(368, 96, 351, 94)
    ..cubicTo(331, 108, 301, 130, 284, 140)
    ..lineTo(122, 140)
    ..cubicTo(105, 130, 75, 108, 55, 94)
    ..close();
  final opening = Path()
    ..moveTo(120, 148)
    ..cubicTo(145, 74, 261, 74, 286, 148)
    ..lineTo(262, 171)
    ..quadraticBezierTo(252, 179, 243, 167)
    ..quadraticBezierTo(203, 118, 163, 167)
    ..quadraticBezierTo(154, 179, 144, 171)
    ..close();
  final foot = _foot(133, 273, 280, 300, 358);
  return _Shape(_join(_join(crown, body), foot), [
    _Layer(crown, _Tone.crown),
    _Layer(foot, _Tone.deep),
    _Layer(body, _Tone.body),
    _Layer(opening, _Tone.collar),
    _Layer(
      Path()..addPolygon([
        for (var i = 0; i < 6; i++)
          const Offset(203, 264) +
              Offset.fromDirection(math.pi / 6 + i * math.pi / 3, 27),
      ], true),
      _Tone.high,
    ),
  ]);
}

_Shape _kingShape() {
  final body = Path()
    ..moveTo(110, 78)
    ..lineTo(295, 78)
    ..cubicTo(340, 78, 363, 120, 363, 158)
    ..cubicTo(363, 195, 340, 222, 318, 245)
    ..lineTo(256, 306)
    ..quadraticBezierTo(203, 348, 150, 306)
    ..lineTo(88, 245)
    ..cubicTo(66, 222, 43, 195, 43, 158)
    ..cubicTo(43, 120, 66, 78, 110, 78)
    ..close();
  final glow = Path()
    ..moveTo(88, 238)
    ..quadraticBezierTo(108, 254, 132, 256)
    ..cubicTo(142, 224, 180, 228, 203, 243)
    ..cubicTo(226, 228, 264, 224, 274, 256)
    ..quadraticBezierTo(298, 254, 318, 238)
    ..lineTo(318, 245)
    ..lineTo(256, 306)
    ..quadraticBezierTo(203, 348, 150, 306)
    ..lineTo(88, 245)
    ..close();
  final cross = Path()
    ..addRRect(RRect.fromLTRBR(185, 38, 221, 126, const Radius.circular(5)));
  final arms = Path()
    ..addRRect(RRect.fromLTRBR(151, 62, 255, 92, const Radius.circular(5)));
  final foot = _foot(125, 281, 285, 318, 376);
  final plus = _join(cross, arms);
  return _Shape(_join(body, foot), [
    _Layer(foot, _Tone.deep),
    _Layer(body, _Tone.body),
    _Layer(glow, _Tone.high),
    _Layer(
      Path()..addRRect(
        RRect.fromLTRBR(130, 92, 275, 156, const Radius.circular(30)),
      ),
      _Tone.high,
    ),
  ], plus);
}
