import 'package:flutter_test/flutter_test.dart';
import 'package:vibess/chess/position.dart';
import 'package:vibess/services/brain.dart';

import 'position_test.dart' as chess;

/// Mit echter Engine in eigenen Isolates.
void main() {
  const brain = Brain();

  test('Antwort in jeder Stärke rechtzeitig', () async {
    final p = Position.start();
    chess.play(p, 'e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 d2d3 f8c5');
    for (final elo in [400, 1200, 2000]) {
      final watch = Stopwatch()..start();
      expect(p.legalMoves(), contains(await brain.chooseReply(p, elo)));
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    }
  });

  test('Analyse findet das übersehene Schäfermatt', () async {
    final p = Position.start();
    chess.play(p, 'e2e4 e7e5 f1c4 b8c6 d1h5 g8f6');
    final review = await brain.review(
      p.toFen(),
      p.pastHashes,
      chess.find(p, 'h5e5'),
    );
    expect(review.comment, 'Dxf7# wäre Matt gewesen!');
  });
}
