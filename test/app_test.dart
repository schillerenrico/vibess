import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibess/chess/game.dart';
import 'package:vibess/chess/position.dart';
import 'package:vibess/chess/review.dart';
import 'package:vibess/main.dart';
import 'package:vibess/services/brain.dart';
import 'package:vibess/services/live/duel.dart';
import 'package:vibess/services/live/live.dart';
import 'package:vibess/services/live/network.dart';
import 'package:vibess/services/profile.dart';
import 'package:vibess/services/sounds.dart';
import 'package:vibess/ui/board_view.dart';
import 'package:vibess/ui/live_dialogs.dart';
import 'package:vibess/ui/result_banner.dart';
import 'package:vibess/ui/vibi.dart';
import 'package:vibess/ui/widgets.dart' show Logo;

import 'fake_network.dart';
import 'live_test.dart' show stateOf;
import 'position_test.dart' as chess;

/// Spielt vorgegebene Antworten und bemängelt vorgegebene Züge.
class FakeBrain extends Brain {
  final List<String> replies;
  final Map<int, String> better;
  final asked = <int>[];
  FakeBrain(this.replies, {this.better = const {}});

  @override
  Future<int> chooseReply(Position position, int elo) async {
    asked.add(elo);
    return chess.find(position, replies.removeAt(0));
  }

  @override
  Future<MoveReview> review(String fen, List<int> earlier, int played) async {
    final position = Position.fromFen(fen);
    final move = better[position.fullmoves];
    if (move != null) {
      return MoveReview(
        grade: Grade.blunder,
        better: chess.find(position, move),
        comment: 'Besser: $move',
      );
    }
    return position.isCapture(played)
        ? const MoveReview(grade: Grade.excellent, comment: 'Lob')
        : const MoveReview();
  }
}

/// Merkt sich, was zu hören wäre.
class FakeSounds extends Sounds {
  final played = <Sound>[];
  FakeSounds({required super.isOn});

  @override
  void start(Sound sound) => played.add(sound);
}

void main() {
  late Profile profile;
  late FakeSounds sounds;
  late FakeNetwork network;

  Future<void> open(
    WidgetTester tester,
    Brain brain, {
    Map<String, Object> stored = const {},
  }) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    SharedPreferences.setMockInitialValues(stored);
    profile = await Profile.load();
    sounds = FakeSounds(isOn: () => profile.soundOn);
    network = FakeNetwork();
    await tester.pumpWidget(
      VibessApp(
        profile: profile,
        brain: brain,
        sounds: sounds,
        network: network,
      ),
    );
  }

  BoardView board(WidgetTester tester) => tester.widget(find.byType(BoardView));

  Offset center(WidgetTester tester, String name) {
    final box = tester.getRect(find.byType(BoardView));
    var column = 'abcdefgh'.indexOf(name[0]);
    var row = 8 - int.parse(name[1]);
    if (board(tester).flipped) {
      column = 7 - column;
      row = 7 - row;
    }
    final cell = box.width / 8;
    return box.topLeft + Offset((column + 0.5) * cell, (row + 0.5) * cell);
  }

  Future<void> tapSquare(WidgetTester tester, String name) async {
    await tester.tapAt(center(tester, name));
    await tester.pump();
  }

  /// Eigener Zug, dann Vibis Antwort abwarten.
  Future<void> move(WidgetTester tester, String from, String to) async {
    await tapSquare(tester, from);
    await tapSquare(tester, to);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> start(WidgetTester tester, String color) async {
    await tester.tap(find.text(color));
    await tester.pumpAndSettle();
    await tester.tap(find.text('STARTEN'));
    await tester.pumpAndSettle();
  }

  Set<String> names(Set<int> squares) => squares.map(squareName).toSet();

  testWidgets('Partie als Weiß bis zum Matt, dann Analyse', (tester) async {
    final brain = FakeBrain(['e7e5', 'b8c6', 'g8f6'], better: {2: 'g1f3'});
    await open(tester, brain);
    expect(find.text('Möchtest du Weiß oder Schwarz spielen?'), findsOneWidget);
    await start(tester, 'Weiß');

    await tapSquare(tester, 'e2');
    expect(names(board(tester).allowed), {'e3', 'e4'});
    await tapSquare(tester, 'e4');
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Ich spiele e5. Du bist dran.'), findsOneWidget);

    await move(tester, 'd1', 'h5');
    await move(tester, 'f1', 'c4');
    await move(tester, 'h5', 'f7');
    expect(find.text('Schachmatt! Stark gespielt.'), findsOneWidget);
    expect(find.text('+20'), findsOneWidget);
    // Der König fällt schon mit dem Mattzug, der Bauer auf f7 zählt.
    expect(squareName(board(tester).fallen!), 'e8');
    expect(find.text('1 PUNKT'), findsOneWidget);
    expect((profile.elo, profile.games, brain.asked.first), (120, 1, 100));

    // Der Ausgang ploppt auf und bleibt, bis man ihn wegklickt.
    ResultBanner banner() => tester.widget(find.byType(ResultBanner));
    expect(banner().text, 'SIEG!');
    expect(sounds.played.last, Sound.win);
    sounds.played.clear();
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byType(ResultBanner));
    await tester.pump();
    expect(find.byType(ResultBanner), findsNothing);

    await tester.tap(find.text('ANALYSE'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    // Hält vor dem zweiten Zug und zeigt den besseren.
    expect(find.text('Besser: g1f3'), findsOneWidget);
    expect(find.text('Großer Fehler'), findsOneWidget);
    expect(sounds.played, [Sound.move, Sound.move, Sound.wrong]);
    final arrow = board(tester).arrow!;
    expect((squareName(arrow.$1), squareName(arrow.$2)), ('g1', 'f3'));

    await tester.tap(find.text('WEITER'));
    await tester.pump();
    expect(board(tester).arrow, isNull);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(
      find.text('Das war die Partie. An einer Stelle ging es besser.'),
      findsOneWidget,
    );
    // Der Mattzug klingt als Schach, danach das gute Ende.
    expect(sounds.played.sublist(sounds.played.length - 2), [
      Sound.check,
      Sound.correct,
    ]);
    await tester.tap(find.text('WEITER'));
    await tester.pumpAndSettle();
    expect(find.text('Schwarz'), findsOneWidget);
  });

  testWidgets('Als Schwarz beginnt Vibi, Kreuze im Schach', (tester) async {
    await open(tester, FakeBrain(['e2e4', 'd1h5', 'h5e5']));
    await start(tester, 'Schwarz');
    await tester.pump(const Duration(seconds: 2));
    expect(board(tester).flipped, isTrue);
    await move(tester, 'e7', 'e5');
    await move(tester, 'a7', 'a6');
    expect(find.textContaining('Schach!'), findsOneWidget);
    expect(squareName(board(tester).check!), 'e8');

    await tapSquare(tester, 'b8');
    expect(board(tester).allowed, isEmpty);
    expect(names(board(tester).forbidden), {'c6'});
    await tapSquare(tester, 'c6');
    expect(
      find.text('Das geht nicht: Dein König steht im Schach.'),
      findsOneWidget,
    );

    await tester.tap(find.text('AUFGEBEN'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AUFGEBEN').last);
    await tester.pumpAndSettle();
    // Unter den Startwert fällt die Elo nicht.
    expect(profile.elo, 100);
    expect(find.text('±0'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(squareName(board(tester).fallen!), 'e8');
  });

  testWidgets('Logo führt mit Rückfrage zurück zum Start', (tester) async {
    await open(tester, FakeBrain(['e7e5', 'b8c6'], better: {2: 'g1f3'}));
    Future<void> tap(String text) async {
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    // Schon vor dem ersten Zug mit Rückfrage; ohne Wertung ändert sich nichts.
    await start(tester, 'Weiß');
    await tap('Vibess');
    await tap('PARTIE NICHT WERTEN');
    expect(find.text('Schwarz'), findsOneWidget);
    expect((profile.elo, profile.games), (100, 0));

    await start(tester, 'Weiß');
    await move(tester, 'e2', 'e4');
    await tap('Vibess');
    expect(find.text('Partie beenden?'), findsOneWidget);
    await tap('WEITERSPIELEN');
    expect(profile.games, 0);
    await move(tester, 'd1', 'h5');
    await tap('AUFGEBEN');
    await tap('AUFGEBEN');
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(ResultBanner), findsNothing);
    await tap('ANALYSE');
    await tap('Vibess');
    expect(find.text('Analyse beenden?'), findsOneWidget);
    await tap('WEITER ANSEHEN');
    expect(find.text('Partieanalyse'), findsOneWidget);
    await tap('Vibess');
    await tap('WEITER ANSEHEN');
    await tester.tap(find.byTooltip('Schließen'));
    await tester.pumpAndSettle();
    await tap('BEENDEN');
    expect(find.text('Schwarz'), findsOneWidget);
    expect(profile.games, 1);
  });

  testWidgets('Nicht gewertet, auch wenn Vibi gerade mattsetzt', (
    tester,
  ) async {
    await open(
      tester,
      FakeBrain(['e7e5', 'd8h4']),
      stored: {'ratingVersion': 2, 'elo': 300, 'games': 9, 'wins': 4},
    );
    await start(tester, 'Weiß');
    await move(tester, 'f2', 'f3');
    await tapSquare(tester, 'g2');
    await tapSquare(tester, 'g4');
    // Vibi denkt noch, während die Partie verlassen wird.
    await tester.tap(find.text('AUFGEBEN'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('PARTIE NICHT WERTEN'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Schwarz'), findsOneWidget);
    expect((profile.elo, profile.games, profile.wins), (300, 9, 4));
  });

  testWidgets('Vibi staunt, wenn eine Figur geschlagen wird', (tester) async {
    await open(tester, FakeBrain(['d7d5', 'd8d5']));
    VibiMood mood() => tester.widget<VibiView>(find.byType(VibiView)).mood;
    await start(tester, 'Weiß');
    await move(tester, 'e2', 'e4');
    await tapSquare(tester, 'e4');
    await tapSquare(tester, 'd5');
    await tester.pump(const Duration(milliseconds: 100));
    expect(mood(), VibiMood.surprised);
    // Vibis eigenes Schlagen löst nichts aus.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(mood(), VibiMood.idle);
  });

  testWidgets('Ziehen mit dem Finger', (tester) async {
    await open(tester, FakeBrain(['e7e5']));
    await start(tester, 'Weiß');
    final from = center(tester, 'g1');
    await tester.dragFrom(from, center(tester, 'f3') - from);
    await tester.pump(const Duration(seconds: 2));
    expect(board(tester).board[squareOf(5, 2)], knight);
  });

  testWidgets('Wischen einer anderen Figur wechselt nur die Auswahl', (
    tester,
  ) async {
    await open(tester, FakeBrain(['e7e5']));
    await start(tester, 'Weiß');
    Future<void> swipe(String from, String to) async {
      final start = center(tester, from);
      await tester.dragFrom(start, center(tester, to) - start);
      await tester.pump(const Duration(seconds: 2));
    }

    await tapSquare(tester, 'e2');
    await swipe('g1', 'f3');
    expect(board(tester).board[squareOf(6, 0)], knight);
    expect(squareName(board(tester).selected!), 'g1');
    await swipe('g1', 'f3');
    expect(board(tester).board[squareOf(5, 2)], knight);
    expect(board(tester).marked, isEmpty);
  });

  testWidgets('Elo bleibt gespeichert, alte Wertung beginnt neu', (
    tester,
  ) async {
    await open(tester, FakeBrain([]), stored: {'elo': 760, 'games': 2});
    expect((profile.elo, profile.games), (100, 0));
    profile.recordGame(opponent: 100, score: 1);
    final reopened = await Profile.load();
    expect((reopened.elo, reopened.games, reopened.wins), (120, 1, 1));
  });

  testWidgets('Startseite: Zahlen und Hinweis auf Vibis Stärke', (
    tester,
  ) async {
    // Aus einer Version, die Siege noch nicht zählte.
    await open(
      tester,
      FakeBrain([]),
      stored: {
        'ratingVersion': 2,
        'elo': 200,
        'games': 6,
        'autoElo': false,
        'chosenElo': 750,
        'minutesWhite': 0,
      },
    );
    expect((profile.wins, profile.games), (5, 6));
    expect(find.text('Siege'), findsOneWidget);
    expect(find.text('Vibis Elo'), findsNothing);
    await tester.tap(find.text('Weiß'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Elo von 750'), findsOneWidget);
    await tester.tap(find.text('ZURÜCK'));
    await tester.pumpAndSettle();
    expect(find.byType(BoardView), findsNothing);
    await start(tester, 'Weiß');
    expect(find.text('∞'), findsOneWidget);
  });

  testWidgets('Vibi ekelt sich kurz, wenn man es antippt', (tester) async {
    await open(tester, FakeBrain([]));
    const question = 'Möchtest du Weiß oder Schwarz spielen?';
    Future<void> poke(String usual) async {
      expect(find.text(usual), findsOneWidget);
      await tester.tap(find.byType(VibiView));
      await tester.pump();
      expect(find.text('Eww... Brother ewww...'), findsOneWidget);
      expect(
        tester.widget<VibiView>(find.byType(VibiView)).mood,
        VibiMood.disgusted,
      );
      await tester.pump(const Duration(seconds: 3));
      expect(find.text(usual), findsOneWidget);
    }

    await poke(question);
    await start(tester, 'Weiß');
    await poke('Viel Erfolg! Du bist am Zug.');
  });

  testWidgets('Ton aus und Vibi stumm', (tester) async {
    await open(tester, FakeBrain(['e7e5']));
    await tester.tap(find.byTooltip('Einstellungen'));
    await tester.pumpAndSettle();
    for (final index in [1, 2]) {
      final toggle = find.byType(Switch).at(index);
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('Schließen'));
    await tester.pumpAndSettle();
    final stored = await Profile.load();
    expect((stored.soundOn, stored.vibiMuted), (false, true));

    expect(find.text('Mmh-mmh mmmh Mh...'), findsOneWidget);
    expect(find.text('Vibi ist stumm geschaltet'), findsOneWidget);
    // Angetippt nuschelt es jedes Mal etwas anderes.
    final said = <String>[];
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.byType(VibiView));
      await tester.pump();
      final text = tester.widget<Text>(
        find.textContaining(RegExp('^(M|H)[mh]')),
      );
      if (said.isNotEmpty) expect(text.data, isNot(said.last));
      said.add(text.data!);
    }
    expect(said, isNot(contains('Mmh-mmh mmmh Mh...')));
    // Das letzte bleibt stehen.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text(said.last), findsOneWidget);
    expect(tester.widget<VibiView>(find.byType(VibiView)).sacked, isTrue);
    await start(tester, 'Weiß');
    expect(find.byType(VibiView), findsNothing);
    await move(tester, 'e2', 'e4');
    await tester.tap(find.text('AUFGEBEN'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AUFGEBEN').last);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('ANALYSE'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Partieanalyse'), findsOneWidget);
    expect(find.byType(VibiView), findsNothing);
    expect(sounds.played, isEmpty);
  });

  testWidgets('Uhr je Farbe, Zeitablauf verliert', (tester) async {
    await open(
      tester,
      FakeBrain([]),
      stored: {'minutesWhite': 1, 'minutesBlack': 30},
    );
    expect(find.text('1 Min.'), findsOneWidget);
    expect(find.text('30 Min.'), findsOneWidget);
    await start(tester, 'Weiß');
    await tester.pump(const Duration(seconds: 30));
    expect(find.textContaining(RegExp(r'^0:(29|30)$')), findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    expect(find.text('Deine Zeit ist um. Ich gewinne.'), findsOneWidget);
    expect(profile.elo, 100);
  });

  testWidgets('Einstellungen: feste Elo', (tester) async {
    await open(tester, FakeBrain([]));
    await tester.tap(find.byTooltip('Einstellungen'));
    await tester.pumpAndSettle();
    // Als Fenster, der Startbildschirm bleibt dahinter sichtbar.
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Schwarz'), findsOneWidget);
    TextField field() => tester.widget(find.byType(TextField));
    expect(field().enabled, isFalse);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    // Außerhalb des Bereichs gilt die Grenze.
    await tester.enterText(find.byType(TextField), '9000');
    expect(profile.opponentElo, 2000);
    await tester.enterText(find.byType(TextField), '1500');
    await tester.pumpAndSettle();
    expect((profile.autoElo, profile.opponentElo), (false, 1500));
    await tester.tap(find.text('10 Min.').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 Min.').last);
    await tester.pumpAndSettle();
    expect(profile.minutes, [10, 30]);
    expect((await Profile.load()).opponentElo, 1500);
  });

  testWidgets('Umwandlung fragt nach der Figur', (tester) async {
    await open(tester, FakeBrain(['h7h5', 'h5h4', 'h4h3', 'h3g2', 'g8f6']));
    await start(tester, 'Weiß');
    await move(tester, 'a2', 'a4');
    await move(tester, 'a4', 'a5');
    await move(tester, 'a5', 'a6');
    await move(tester, 'a6', 'b7');
    await tapSquare(tester, 'b7');
    await tapSquare(tester, 'a8');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Springer'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(board(tester).board[squareOf(0, 7)], knight);
  });

  testWidgets('Logo mittig, Einstellungen rechts, Knöpfe unten', (
    tester,
  ) async {
    await open(tester, FakeBrain([]));
    await start(tester, 'Weiß');
    final parts = [
      find.text('Vibess'),
      find.byType(VibiView),
      find.byType(BoardView),
      find.text('0 PUNKTE'),
      find.text('AUFGEBEN'),
    ].map((part) => tester.getRect(part)).toList();
    for (var i = 1; i < parts.length; i++) {
      expect(parts[i].top, greaterThanOrEqualTo(parts[i - 1].bottom - 1));
    }
    // Die Version neben dem Namen verschiebt das Logo nicht.
    final logo = tester.getRect(find.byType(Logo));
    expect((logo.left + parts.first.right) / 2, closeTo(200, 1));
    final label = tester.getRect(find.textContaining(RegExp(r'v\d*$')));
    expect(label.top, parts.first.top + 1);
    expect(label.right, greaterThan(parts.first.right));
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byTooltip('Einstellungen')).right,
      greaterThan(1180),
    );
    expect(find.text('ELO 100'), findsOneWidget);
  });

  testWidgets('Version steht auf dem Startbildschirm', (tester) async {
    await open(tester, FakeBrain([]));
    final version = await loadAppVersion();
    expect(version, matches(r'^\d+\.\d+\.\d+$'));
    await tester.pumpWidget(
      VibessApp(
        profile: profile,
        brain: FakeBrain([]),
        network: network,
        version: version,
      ),
    );
    expect(find.textContaining('v$version'), findsOneWidget);
  });

  testWidgets('Passt auch auf kleine Geräte', (tester) async {
    await open(tester, FakeBrain([]));
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    // Was nicht auf den Schirm passt, lässt sich herscrollen.
    await tester.ensureVisible(find.text('Weiß'));
    await tester.pumpAndSettle();
    await start(tester, 'Weiß');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Partie übertragen', (tester) async {
    await open(tester, FakeBrain(['e7e5', 'b8c6']));
    await start(tester, 'Weiß');
    expect(find.text('Vibi (100):'), findsOneWidget);
    await tester.tap(find.byTooltip('Zuschauer'));
    await tester.pumpAndSettle();
    // Der Code steht schon da, gilt aber noch nicht.
    final code = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(CodeBoxes),
            matching: find.byType(Text),
          ),
        )
        .map((digit) => digit.data)
        .join();
    expect(code, matches(r'^\d{5}$'));
    await expectLater(
      LiveWatch.join(network, code),
      throwsA(LiveError.invalidCode),
    );
    await tester.tap(find.text('ZUSCHAUEN ERLAUBEN'));
    await tester.pumpAndSettle();
    expect(find.text('ZUSCHAUEN BEENDEN'), findsOneWidget);
    final watch = await LiveWatch.join(network, code);
    // Ein Klick daneben schließt das Fenster.
    await tester.tapAt(const Offset(5, 850));
    await tester.pumpAndSettle();
    expect(find.byType(CodeBoxes), findsNothing);
    expect(find.text('1'), findsOneWidget);

    // Auswählen allein sieht niemand, den Zug und Vibis Antwort schon.
    final before = watch.state.value;
    await tapSquare(tester, 'e2');
    expect(watch.state.value, same(before));
    await tapSquare(tester, 'e4');
    await tester.pump(const Duration(seconds: 2));
    expect(watch.state.value.moves, hasLength(2));
    expect(watch.state.value.message, 'Ich spiele e5. Du bist dran.');
    expect(watch.state.value.ticking, isTrue);

    // Verlässt der Spieler die Partie, ist Schluss.
    await tester.tap(find.text('AUFGEBEN'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PARTIE NICHT WERTEN'));
    await tester.pumpAndSettle();
    expect(await watch.ended, LiveError.ended);
  });

  testWidgets('Zuschauen', (tester) async {
    await open(tester, FakeBrain([]));
    final host = LiveHost(network)
      ..code = '12345'
      ..update(stateOf('e2e4 e7e5', message: 'Ich spiele e5. Du bist dran.'));
    await host.start();
    await tester.tap(find.bySemanticsLabel('Partie zuschauen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '54321');
    await tester.pumpAndSettle();
    expect(find.text('Ungültiger Code'), findsOneWidget);
    host.admitting = false;
    await tester.enterText(find.byType(TextField), '12345');
    await tester.pumpAndSettle();
    expect(find.text('Ungültiger Code'), findsOneWidget);
    host.admitting = true;
    await tester.enterText(find.byType(TextField), '12345');
    await tester.pumpAndSettle();

    expect(find.text('Vibi (700):'), findsOneWidget);
    expect(find.text('ELO 640'), findsOneWidget);
    expect(find.text('Ich spiele e5. Du bist dran.'), findsOneWidget);
    expect(names(board(tester).marked), {'e7', 'e5'});
    // Tippen auf das Brett bewirkt nichts.
    await tapSquare(tester, 'd2');
    expect(board(tester).selected, isNull);

    host.update(stateOf('e2e4 e7e5 d1h5 b8c6 f1c4 g8f6'));
    await tester.pumpAndSettle();
    host.update(
      stateOf(
        'e2e4 e7e5 d1h5 b8c6 f1c4 g8f6 h5f7',
        message: 'Schachmatt! Stark gespielt.',
        ending: Ending.checkmate,
      ),
    );
    await tester.pumpAndSettle();
    expect(names(board(tester).marked), {'h5', 'f7'});
    expect(squareName(board(tester).fallen!), 'e8');
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(ResultBanner), findsOneWidget);
    expect(find.text('+10'), findsOneWidget);
    expect(sounds.played.last, Sound.win);

    host.stop();
    await tester.pumpAndSettle();
    expect(find.text('Die Übertragung wurde beendet.'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Weiß'), findsOneWidget);

    // Selbst gehen, ohne Meldung.
    await host.start();
    await tester.tap(find.bySemanticsLabel('Partie zuschauen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '12345');
    await tester.pumpAndSettle();
    expect(host.viewers, 1);
    await tester.tap(find.text('ZUSCHAUEN BEENDEN'));
    await tester.pumpAndSettle();
    expect(host.viewers, 0);
    expect(find.text('Zuschauen beendet'), findsNothing);
    expect(find.text('Weiß'), findsOneWidget);
    expect(profile.games, 0);
    host.dispose();
  });

  testWidgets('Ohne Internet', (tester) async {
    await open(tester, FakeBrain([]));
    network.online.value = false;
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.tv_off_rounded), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Gegen Menschen spielen'));
    await tester.pumpAndSettle();
    expect(find.text('Kein Internet'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Partie zuschauen'));
    await tester.pumpAndSettle();
    expect(find.text('Kein Internet'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await start(tester, 'Weiß');
    expect(find.byIcon(Icons.tv_off_rounded), findsOneWidget);
    await tester.tap(find.byTooltip('Zuschauer'));
    await tester.pumpAndSettle();
    expect(find.text('Kein Internet'), findsOneWidget);
  });

  String shownCode(WidgetTester tester) => tester
      .widgetList<Text>(
        find.descendant(
          of: find.byType(CodeBoxes),
          matching: find.byType(Text),
        ),
      )
      .map((digit) => digit.data)
      .join();

  testWidgets('Gegen Menschen als Host', (tester) async {
    await open(tester, FakeBrain([]), stored: {'minutesWhite': 5});
    await tester.tap(find.bySemanticsLabel('Gegen Menschen spielen'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Warte auf Mitspieler …'), findsOneWidget);
    final code = shownCode(tester);
    // Als Zuschauer kommt man damit nicht hinein.
    await expectLater(
      LiveWatch.join(network, code),
      throwsA(LiveError.invalidCode),
    );
    final guest = await Duel.join(network, code);
    DuelGame? game;
    guest.onStart = (started) => game = started;
    await tester.pumpAndSettle();

    // Zurück auf der Startseite; ohne bereiten Gast geht es nicht los.
    expect(find.byType(CodeBoxes), findsNothing);
    expect(find.text('WARTE AUF MITSPIELER …'), findsOneWidget);
    expect(guest.hostMinutes, [5, 10]);
    await tester.tap(find.text('Weiß'));
    await tester.pumpAndSettle();
    expect(find.text('Noch einen Moment'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    guest.announce(ready: true);
    await tester.pumpAndSettle();
    expect(find.text('MIT SPIELER VERBUNDEN'), findsOne);
    expect(
      find.textContaining('Heute spielst du gegen einen echten Spieler.'),
      findsOne,
    );
    await tester.tap(find.text('Weiß'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bedenkzeit für jeden: 5 Min.'), findsOne);
    await tester.tap(find.text('STARTEN'));
    await tester.pumpAndSettle();
    expect((game!.playerColor, game!.minutes), (black, 5));
    final events = <DuelEvent>[];
    game!.events.listen(events.add);

    expect(find.text('Vibi:'), findsOneWidget);
    await tapSquare(tester, 'e2');
    expect(names(board(tester).allowed), {'e3', 'e4'});
    await tapSquare(tester, 'e4');
    await tester.pumpAndSettle();
    final position = Position.start();
    final sent = events.single as DuelMove;
    expect((sent.ply, sent.move), (0, chess.find(position, 'e2e4')));
    position.make(sent.move);
    expect(find.text('Dein Mitspieler überlegt …'), findsOneWidget);
    // Solange der andere dran ist, geht nichts.
    await tapSquare(tester, 'd2');
    expect(board(tester).selected, isNull);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('GEGNER 4:57'), findsOneWidget);
    // Die stehende Uhr ist abgeblendet.
    double shown(String name) => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.textContaining(RegExp('^$name ')),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(shown('GEGNER'), 1);
    expect(shown('DU'), lessThan(1));

    game!.sendMove(
      1,
      chess.find(position, 'e7e5'),
      const Duration(minutes: 4, seconds: 30),
    );
    await tester.pumpAndSettle();
    expect(find.text('Dein Mitspieler spielt e5. Du bist dran.'), findsOne);
    expect(find.text('GEGNER 4:30'), findsOneWidget);
    expect(shown('GEGNER'), lessThan(1));
    expect(shown('DU'), 1);
    expect(names(board(tester).marked), {'e7', 'e5'});

    // Einstellungen halten die Uhr gegen einen Menschen nicht an.
    await tester.tap(find.byTooltip('Einstellungen'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    await tester.tap(find.byTooltip('Schließen'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^DU 4:(39|40)$')), findsOneWidget);

    await tester.tap(find.text('AUFGEBEN'));
    await tester.pumpAndSettle();
    expect(find.text('PARTIE NICHT WERTEN'), findsNothing);
    await tester.tap(find.text('AUFGEBEN').last);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(events.last, isA<DuelResigned>());
    expect((profile.elo, profile.games), (100, 0));
    await tester.tap(find.text('WEITER'));
    await tester.pumpAndSettle();

    // Die Verbindung bleibt für die nächste Partie.
    expect(find.text('WARTE AUF MITSPIELER …'), findsOneWidget);
    guest.leave();
    await tester.pumpAndSettle();
    expect(
      find.text('Dein Mitspieler hat die Verbindung getrennt.'),
      findsOneWidget,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Gegen Menschen spielen'), findsOneWidget);
  });

  testWidgets('Gegen Menschen als Gast', (tester) async {
    await open(tester, FakeBrain([]));
    Duel? host;
    final lobby = DuelLobby(network, (duel) => host = duel);
    await lobby.start();
    Future<void> connect() async {
      // Im selben Test teilen sich beide Seiten den gemerkten Code.
      final code = lobby.code;
      await tester.tap(find.bySemanticsLabel('Gegen Menschen spielen'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Code eingeben'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), code);
      await tester.pumpAndSettle();
    }

    await connect();
    host!.announce(ready: true, minutes: [3, 0]);
    await tester.pumpAndSettle();
    expect(host!.partnerReady, isTrue);
    expect(find.text('WARTE AUF HOST …'), findsOneWidget);
    // Der Gast sieht die Zeiten des Hosts und kann nur trennen.
    expect(find.text('3 Min.'), findsOneWidget);
    expect(find.text('Kein Zeitlimit'), findsOneWidget);
    expect(find.byTooltip('Einstellungen'), findsNothing);
    await tester.tap(find.text('Weiß'));
    await tester.pumpAndSettle();
    expect(find.text('STARTEN'), findsNothing);

    var game = host!.start(white, 3);
    await tester.pumpAndSettle();
    expect(board(tester).flipped, isTrue);
    expect(find.text('Viel Erfolg! Dein Mitspieler beginnt.'), findsOneWidget);
    final position = Position.start();
    for (final (ply, move) in ['f2f3', 'g2g4'].indexed) {
      final found = chess.find(position, move);
      game.sendMove(ply * 2, found, const Duration(minutes: 2));
      position.make(found);
      await tester.pumpAndSettle();
      final (from, to) = ply == 0 ? ('e7', 'e5') : ('d8', 'h4');
      await tapSquare(tester, from);
      await tapSquare(tester, to);
      await tester.pumpAndSettle();
      position.make(chess.find(position, '$from$to'));
    }
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Schachmatt! Stark gespielt.'), findsOneWidget);
    expect(find.byType(ResultBanner), findsOneWidget);
    expect(profile.games, 0);
    expect(host!.partnerReady, isFalse);
    await tester.tap(find.byType(ResultBanner));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WEITER'));
    await tester.pumpAndSettle();
    expect(host!.partnerReady, isTrue);

    // Zweite Partie: Der Host lässt seine Zeit ablaufen.
    game = host!.start(white, 1);
    await tester.pumpAndSettle();
    game.sendTimedOut();
    await tester.pumpAndSettle();
    expect(
      find.text('Die Zeit deines Mitspielers ist um. Du gewinnst!'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byType(ResultBanner));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WEITER'));
    await tester.pumpAndSettle();

    // Dritte Partie: Ein unmöglicher Zug beendet sie.
    game = host!.start(white, 0);
    await tester.pumpAndSettle();
    game.sendMove(0, chess.find(Position.start(), 'e2e4') + 1, null);
    await tester.pumpAndSettle();
    expect(find.text('Verbindung beendet'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(BoardView), findsNothing);

    // Selbst trennen, ohne Meldung.
    await lobby.start();
    await connect();
    final last = host!;
    await tester.tap(find.text('VERBINDUNG TRENNEN'));
    await tester.pumpAndSettle();
    expect(await last.ended, LiveError.ended);
    expect(find.text('Verbindung beendet'), findsNothing);
    expect(find.bySemanticsLabel('Gegen Menschen spielen'), findsOneWidget);
    lobby.dispose();
  });

  testWidgets('Mitspieler verschwindet mitten in der Partie', (tester) async {
    await open(tester, FakeBrain([]));
    await tester.tap(find.bySemanticsLabel('Gegen Menschen spielen'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final guest = await Duel.join(network, shownCode(tester));
    guest.announce(ready: true);
    await tester.pumpAndSettle();
    await start(tester, 'Schwarz');
    expect(find.byType(BoardView), findsOneWidget);
    guest.leave();
    await tester.pumpAndSettle();
    expect(find.byType(BoardView), findsNothing);
    expect(find.text('Verbindung beendet'), findsOneWidget);
    expect(profile.games, 0);
  });

  testWidgets('Zuschauer einer Partie zwischen Menschen', (tester) async {
    await open(tester, FakeBrain([]));
    final host = LiveHost(network)
      ..update(
        LiveState(
          moves: const [],
          playerColor: black,
          elo: 500,
          vibiElo: null,
          message: 'Dein Mitspieler gibt auf. Du gewinnst!',
          left: const Duration(minutes: 3),
          otherLeft: const Duration(minutes: 2),
          ending: Ending.resigned,
          score: 1,
        ),
      );
    await host.start();
    await tester.tap(find.bySemanticsLabel('Partie zuschauen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), host.code);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Vibi:'), findsOneWidget);
    expect(find.text('GEGNER 2:00'), findsOneWidget);
    expect(find.text('SPIELER 3:00'), findsOneWidget);
    expect(sounds.played.last, Sound.win);
    host.dispose();
  });
}
