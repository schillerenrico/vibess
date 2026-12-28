import 'dart:math';

import 'package:flutter_test/flutter_test.dart' hide find;
import 'package:vibess/chess/game.dart';
import 'package:vibess/chess/opponent.dart';
import 'package:vibess/chess/position.dart';
import 'package:vibess/chess/review.dart';
import 'package:vibess/services/profile.dart';

import 'position_test.dart' show find;

void main() {
  void playAll(ChessGame game, String moves) {
    for (final move in moves.split(' ')) {
      game.play(find(game.position, move));
    }
  }

  Set<String> names(Set<int> squares) => squares.map(squareName).toSet();

  test('Narrenmatt', () {
    final game = ChessGame(black);
    playAll(game, 'f2f3 e7e5 g2g4 d8h4');
    expect((game.ending, game.playerScore), (Ending.checkmate, 1));
  });

  test('Dreifache Wiederholung', () {
    final game = ChessGame(white);
    playAll(game, 'g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1');
    expect(game.isOver, isFalse);
    playAll(game, 'f6g8');
    expect((game.ending, game.playerScore), (Ending.repetition, 0.5));
  });

  test('Zeit abgelaufen', () {
    final game = ChessGame(white)..runOutOfTime();
    expect((game.ending, game.playerScore), (Ending.timeout, 0));
  });

  test('Gefesselte Figur bekommt nur Kreuze', () {
    final p = Position.fromFen('4r1k1/8/8/8/8/8/4N3/4K3 w - - 0 1');
    final t = targetsOf(p, squareOf(4, 1));
    expect(t.allowed, isEmpty);
    expect(names(t.forbidden), {'c1', 'g1', 'c3', 'g3', 'd4', 'f4'});
  });

  test('Im Schach sind nur helfende Züge erlaubt', () {
    final p = Position.fromFen('4r1k1/8/8/8/8/8/3B4/4K3 w - - 0 1');
    final t = targetsOf(p, squareOf(3, 1));
    expect(names(t.allowed), {'e3'});
    expect(t.forbidden, isNotEmpty);
  });

  test('Rochade durch ein angegriffenes Feld ist ein Kreuz', () {
    final p = Position.fromFen('5rk1/8/8/8/8/8/8/R3K2R w KQ - 0 1');
    final t = targetsOf(p, squareOf(4, 0));
    expect(names(t.allowed), {'c1', 'd1', 'd2', 'e2'});
    expect(names(t.forbidden), {'g1', 'f1', 'f2'});
  });

  test('Elo steigt und fällt', () {
    expect(eloChange(800, 800, 1, 0), 20);
    expect(eloChange(800, 800, 0, 0), -20);
    expect(eloChange(800, 800, 1, 30), 10);
    expect(eloChange(800, 1200, 1, 0), 36);
    expect(eloChange(1200, 800, 0.5, 0), -16);
  });

  test('Jede Elo ergibt einen erlaubten Zug', () {
    for (var elo = minElo; elo <= maxElo; elo += 200) {
      final p = Position.start();
      final move = chooseMove(p, Strength.ofElo(elo), Random(elo), timeMs: 300);
      expect(p.legalMoves(), contains(move));
    }
  });

  group('Analyse', () {
    MoveReview review(String fen, String move) => reviewMove(
      fen,
      const [],
      find(Position.fromFen(fen), move),
      depth: 5,
      timeMs: 20000,
    );

    test('verpasstes Matt', () {
      final r = review('6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1', 'a1a7');
      expect(squareName(moveTo(r.better!)), 'a8');
      expect(r.comment, 'Ta8# wäre Matt gewesen!');
    });

    test('verpasster Gewinn einer Figur', () {
      final r = review('4k3/pp6/8/3r4/8/2N5/PP6/4K3 w - - 0 1', 'a2a3');
      expect(r.comment, 'Mit Sxd5 konntest du einen Turm gewinnen.');
    });

    test('eingestellte Dame', () {
      final r = review(
        'rnbqkbnr/ppp1pppp/3p4/8/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
        'd1g4',
      );
      expect(r.comment, startsWith('Nach deinem Zug hängt deine Dame.'));
    });

    test('Lob für gewonnene Figur, nicht fürs Zurückschlagen', () {
      const fen = '4k3/pp6/8/3r4/8/2N5/PP6/4K3 w - - 0 1';
      expect(review(fen, 'c3d5').grade, Grade.excellent);
      final back = reviewMove(
        fen,
        const [],
        find(Position.fromFen(fen), 'c3d5'),
        recapture: squareOf(3, 4),
        depth: 5,
        timeMs: 20000,
      );
      expect(back.grade, Grade.normal);
    });

    test('guter Zug wird nicht bemängelt', () {
      expect(review(Position.startFen, 'e2e4').better, isNull);
    });
  });
}
