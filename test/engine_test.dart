import 'package:flutter_test/flutter_test.dart';
import 'package:vibess/chess/engine.dart';
import 'package:vibess/chess/position.dart';

void main() {
  SearchResult solve(String fen, int depth) =>
      Engine(Position.fromFen(fen)).search(depth: depth, timeMs: 20000);

  test('findet Matt in einem Zug', () {
    final r = solve('6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1', 3);
    expect(squareName(moveTo(r.move)), 'a8');
    expect(r.score, mateScore - 1);
  });

  test('findet Matt in zwei Zügen', () {
    final r = solve('kbK5/pp6/1P6/8/8/8/8/R7 w - - 0 1', 5);
    expect(squareName(moveTo(r.move)), 'a6');
    expect(r.score, mateScore - 3);
  });

  test('schlägt die hängende Dame', () {
    final r = solve('4k3/8/8/3q4/8/2N5/8/4K3 w - - 0 1', 4);
    expect(squareName(moveTo(r.move)), 'd5');
  });

  test('lässt die Stellung unverändert, auch bei Zeitablauf', () {
    final p = Position.start();
    final fen = p.toFen();
    final r = Engine(p).search(timeMs: 200);
    expect(p.legalMoves(), contains(r.move));
    expect(p.toFen(), fen);
  });
}
