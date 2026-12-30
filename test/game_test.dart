import 'dart:math';

import 'package:flutter_test/flutter_test.dart' hide find;
import 'package:vibess/chess/game.dart';
import 'package:vibess/chess/opponent.dart';
import 'package:vibess/chess/position.dart';
import 'package:vibess/chess/review.dart';
import 'package:vibess/chess/tactics.dart';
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

    test('bloßes Schlagen ist kein Lob wert', () {
      const fen = '4k3/pp6/8/3r4/8/2N5/PP6/4K3 w - - 0 1';
      expect(review(fen, 'c3d5').grade, Grade.normal);
    });

    // Stellung, Zug mit Motiv, Lob, belangloser Zug, Hinweis.
    for (final (name, fen, move, praise, other, missed) in const [
      (
        'Gabel',
        'r3k3/pp3ppp/8/1N6/8/8/PP3PPP/4K3 w - - 0 1',
        'b5c7',
        'Gabel! Dein Springer greift König und Turm gleichzeitig an.',
        'a2a3',
        'Mit Sc7+ konntest du König und Turm gabeln.',
      ),
      (
        'Fesselung',
        '4k3/pp6/8/4q3/8/8/PP3PP1/R4K2 w - - 0 1',
        'a1e1',
        'Fesselung! Die Dame darf nicht weg, dahinter steht der König.',
        'a2a3',
        'Mit Te1 konntest du die Dame an den König fesseln.',
      ),
      (
        'Spieß',
        '4q3/pp6/8/4k3/8/8/PP3PP1/R4K2 w - - 0 1',
        'a1e1',
        'Spieß! Weicht der König aus, fällt die Dame dahinter.',
        'a2a3',
        'Mit Te1+ war ein Spieß drin: Hinter dem König steht die Dame.',
      ),
      (
        'Doppelschach',
        '4k3/1q4pp/8/8/4N3/8/5PPP/4R1K1 w - - 0 1',
        'e4d6',
        'Doppelschach! Da hilft nur ein Zug mit dem König.',
        'h2h3',
        'Mit Sd6+ war ein Doppelschach möglich.',
      ),
    ]) {
      test(name, () {
        final found = review(fen, move);
        expect((found.grade, found.comment), (Grade.excellent, praise));
        final not = review(fen, other);
        expect(not.better, find(Position.fromFen(fen), move));
        expect(not.comment, missed);
      });
    }

    test('Abzugsangriff', () {
      final p = Position.fromFen('3qk3/pp4pp/8/8/3B4/8/5PPP/3R2K1 w - - 0 1');
      final tactic = tacticsOf(p, find(p, 'd4g7')).first;
      expect(tactic.motif, Motif.discovery);
      expect(tactic.targets, [queen]);
      expect(
        tactic.praise,
        'Abzugsangriff! Jetzt greift dein Turm die Dame an.',
      );
    });

    test('Opfer zum erstickten Matt', () {
      final r = review('r4r1k/6pp/7N/8/8/1Q6/6PP/6K1 w - - 0 1', 'b3g8');
      expect(r.grade, Grade.excellent);
      expect(r.comment, 'Starkes Opfer! Die Dame zu nehmen, wird teuer.');
    });

    test('En passant', () {
      const fen = '4k3/pp6/8/3pP3/8/8/PP6/4K3 w - d6 0 2';
      final r = review(fen, 'e5d6');
      expect(
        (r.grade, r.comment),
        (Grade.good, 'En passant! Diesen Schlag übersehen viele.'),
      );
    });

    test('Lästige Fesselung ohne Gewinn', () {
      final r = review(
        'r1bqkbnr/ppp2ppp/2np4/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 4',
        'f1b5',
      );
      expect(r.grade, Grade.good);
      expect(r.comment, startsWith('Fesselung! Der Springer darf nicht weg'));
    });

    test('Scheingabel bekommt kein Lob', () {
      // Der Springer auf c7 geht an die Dame verloren.
      const fen = 'r2qk3/pp3ppp/8/1N6/8/8/PP3PPP/4K3 w - - 0 1';
      final p = Position.fromFen(fen);
      expect(
        tacticsOf(p, find(p, 'b5c7')).map((t) => t.motif),
        contains(Motif.fork),
      );
      expect(review(fen, 'b5c7').grade.praised, isFalse);
    });

    test('Verteidiger schlagen', () {
      final p = Position.fromFen(
        '6k1/pp3ppp/5n2/3b2B1/8/P4P2/1P4PP/3R2K1 w - - 0 1',
      );
      final found = tacticsOf(p, find(p, 'g5f6'));
      expect(found.first.motif, Motif.removal);
      expect(found.first.targets, [bishop]);
      expect(p.toFen(), startsWith('6k1/pp3ppp/5n2/3b2B1/8/P4P2'));
    });

    test('guter Zug wird nicht bemängelt', () {
      expect(review(Position.startFen, 'e2e4').better, isNull);
    });
  });
}
