import 'package:flutter_test/flutter_test.dart';
import 'package:vibess/chess/position.dart';

int perft(Position p, int depth) {
  var nodes = 0;
  for (final move in p.pseudoMoves()) {
    if (p.make(move)) nodes += depth == 1 ? 1 : perft(p, depth - 1);
    p.unmake();
  }
  return nodes;
}

/// Sucht einen Zug wie „e2e4“ oder „e7e8d“.
int find(Position p, String text) => p.legalMoves().firstWhere(
  (move) =>
      squareName(moveFrom(move)) +
          squareName(moveTo(move)) +
          ['', '', 's', 'l', 't', 'd', ''][movePromotion(move)] ==
      text,
);

void play(Position p, String moves) {
  for (final move in moves.split(' ')) {
    p.make(find(p, move));
  }
}

void main() {
  // Bekannte Zahlen aus der Schachprogrammierung.
  const cases = {
    Position.startFen: [20, 400, 8902, 197281],
    'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1': [
      48,
      2039,
      97862,
    ],
    '8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1': [14, 191, 2812, 43238],
    'r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1': [
      6,
      264,
      9467,
    ],
    'rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8': [
      44,
      1486,
      62379,
    ],
  };
  cases.forEach((fen, counts) {
    test('Zugerzeugung $fen', () {
      final p = Position.fromFen(fen);
      final hash = p.hash, score = p.evaluate();
      for (var d = 0; d < counts.length; d++) {
        expect(perft(p, d + 1), counts[d]);
      }
      expect((p.hash, p.evaluate(), p.toFen()), (hash, score, fen));
    });
  });

  test('Hash hängt nur von der Stellung ab', () {
    final p = Position.start();
    play(p, 'e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 e1g1 d7d5 e4d5');
    final copy = Position.fromFen(p.toFen());
    expect((p.hash, p.evaluate()), (copy.hash, copy.evaluate()));
  });

  test('Wiederholung auch über ein FEN hinweg', () {
    final p = Position.start();
    play(p, 'g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1');
    expect(p.repetitions, 1);
    final copy = Position.fromFen(p.toFen(), earlier: p.pastHashes);
    play(copy, 'f6g8');
    expect(copy.repetitions, 2);
  });

  test('Zu wenig Material', () {
    bool dead(String pieces) =>
        Position.fromFen('$pieces w - - 0 1').insufficientMaterial;
    expect(dead('4k3/8/8/8/8/8/8/4K3'), isTrue);
    expect(dead('4k3/8/8/8/8/8/8/4KN2'), isTrue);
    expect(dead('4kb2/8/8/8/8/8/8/2B1K3'), isTrue);
    expect(dead('2b1k3/8/8/8/8/8/8/2B1K3'), isFalse);
    expect(dead('4k3/8/8/8/8/8/4P3/4K3'), isFalse);
  });

  test('Deutsche Notation', () {
    String note(String fen, String move) {
      final p = Position.fromFen(fen);
      return p.notation(find(p, move));
    }

    expect(note(Position.startFen, 'g1f3'), 'Sf3');
    expect(note('4k3/8/8/8/8/8/8/R3K2R w KQ - 0 1', 'e1g1'), 'O-O');
    expect(note('4k3/8/8/8/8/2N5/8/4K1N1 w - - 0 1', 'c3e2'), 'Sce2');
    expect(note('3r2k1/4Pppp/8/8/8/8/8/4K3 w - - 0 1', 'e7d8d'), 'exd8D#');
  });
}
