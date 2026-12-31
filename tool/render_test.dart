// ignore_for_file: invalid_use_of_visible_for_testing_member
// Rendert Ansichten als PNG nach build/render/ und die Bilder der README nach
// docs/:
//   flutter test tool/render_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibess/chess/game.dart';
import 'package:vibess/chess/position.dart';
import 'package:vibess/chess/review.dart';
import 'package:vibess/main.dart';
import 'package:vibess/services/live/duel.dart';
import 'package:vibess/services/live/live.dart';
import 'package:vibess/services/profile.dart';
import 'package:vibess/services/sounds.dart';
import 'package:vibess/ui/analysis_screen.dart';
import 'package:vibess/ui/board_view.dart';
import 'package:vibess/ui/live_dialogs.dart';
import 'package:vibess/ui/theme.dart';
import 'package:vibess/ui/vibi.dart';
import 'package:vibess/ui/widgets.dart' show AppVersion;

import '../test/app_test.dart' show FakeBrain;
import '../test/fake_network.dart';
import '../test/live_test.dart' show stateOf;
import '../test/position_test.dart' as chess;

/// Antwortet nach Vorgabe, analysiert aber wirklich.
class _ReviewingBrain extends FakeBrain {
  _ReviewingBrain(super.replies);

  @override
  Future<MoveReview> review(String fen, List<int> earlier, int played) async =>
      reviewMove(fen, earlier, played);
}

void main() {
  final key = GlobalKey();

  Future<void> save(
    WidgetTester tester,
    String name, {
    double ratio = 2,
    String folder = 'build/render',
  }) => tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$folder/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data!.buffer.asUint8List());
  });

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(400, 860),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(key: key, child: child));
    await tester.pump(const Duration(milliseconds: 600));
  }

  Widget app(Widget home) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    builder: (_, child) => AppVersion(version: '1.11.1', child: child!),
    home: home,
  );

  setUpAll(() async {
    Future<void> font(String family, String path) async =>
        (FontLoader(family)..addFont(rootBundle.load(path))).load();
    await font('Nunito', 'assets/fonts/Nunito.ttf');
    await font('MaterialIcons', 'fonts/MaterialIcons-Regular.otf');
    SharedPreferences.setMockInitialValues({'minutesBlack': 5});
  });

  testWidgets('Start, Partie und Einstellungen', (tester) async {
    final profile = await Profile.load();
    await show(
      tester,
      VibessApp(
        profile: profile,
        network: FakeNetwork(),
        brain: FakeBrain(['e7e5']),
        version: await loadAppVersion(),
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/logo.png'),
        tester.element(find.byType(Image)),
      ),
    );
    await tester.pump();
    await save(tester, 'start');
    tester.view.physicalSize = const Size(320, 568);
    await tester.pump();
    await save(tester, 'start_klein');
    tester.view.physicalSize = const Size(400, 860);
    await tester.pump();
    await tester.tap(find.byType(VibiView));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await save(tester, 'eww');
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('Weiß'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await save(tester, 'hinweis');
    await tester.tap(find.text('STARTEN'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await save(tester, 'partie');
    await tester.tap(find.byTooltip('Einstellungen'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await save(tester, 'einstellungen');
  });

  testWidgets('Vibi stumm', (tester) async {
    SharedPreferences.setMockInitialValues({'vibiMuted': true});
    await show(
      tester,
      VibessApp(
        profile: await Profile.load(),
        network: FakeNetwork(),
        brain: FakeBrain(['e7e5']),
        version: '1.11.1',
      ),
    );
    await save(tester, 'stumm_start');
    await tester.tap(find.byType(VibiView));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await save(tester, 'stumm_klick');
    await tester.tap(find.text('Weiß'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('STARTEN'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await save(tester, 'stumm_partie');
    await tester.tap(find.text('Vibess'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await save(tester, 'beenden');
  });

  testWidgets('Matt und kleines Gerät', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await show(
      tester,
      VibessApp(
        profile: await Profile.load(),
        network: FakeNetwork(),
        brain: FakeBrain(['e7e5', 'b8c6', 'g8f6']),
        version: '1.11.1',
      ),
    );
    await tester.tap(find.text('Weiß'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await save(tester, 'hinweis');
    await tester.tap(find.text('STARTEN'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    Future<void> tap(String name) async {
      final box = tester.getRect(find.byType(BoardView));
      final cell = box.width / 8;
      await tester.tapAt(
        box.topLeft +
            Offset(
              ('abcdefgh'.indexOf(name[0]) + 0.5) * cell,
              (8.5 - int.parse(name[1])) * cell,
            ),
      );
      await tester.pump();
    }

    for (final (from, to) in [('e2', 'e4'), ('d1', 'h5'), ('f1', 'c4')]) {
      await tap(from);
      await tap(to);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
    tester.view.physicalSize = const Size(320, 568);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await save(tester, 'klein');
    tester.view.physicalSize = const Size(1000, 640);
    await tester.pump();
    await save(tester, 'fenster');
    tester.view.physicalSize = const Size(400, 860);
    await tester.pump();
    await tap('h5');
    await tester.pump(const Duration(milliseconds: 100));
    await save(tester, 'wahl');
    await tap('f7');
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await save(tester, 'matt$i');
    }
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await save(tester, 'sieg$i');
    }
    await tester.pump(const Duration(seconds: 1));
    tester.view.physicalSize = const Size(1000, 640);
    await tester.pump();
    await save(tester, 'fenster_ende');
  });

  testWidgets('Analyse', (tester) async {
    final position = Position.start();
    chess.play(position, 'e2e4 e7e5 f1c4 b8c6 d1h5 g8f6 h5f7');
    final replay = Position.start();
    final moves = <int>[];
    for (final text in 'e2e4 e7e5 f1c4 b8c6 d1h5 g8f6 h5f7'.split(' ')) {
      final move = chess.find(replay, text);
      moves.add(move);
      replay.make(move);
    }
    await show(
      tester,
      app(
        AnalysisScreen(
          moves: moves,
          playerColor: white,
          brain: FakeBrain([], better: {3: 'g1f3'}),
          sounds: Sounds(isOn: () => false),
          vibiElo: 640,
          playerScore: 1,
          ending: Ending.checkmate,
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await save(tester, 'analyse');
    await tester.tap(find.text('WEITER'));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    await save(tester, 'ende');
  });

  testWidgets('Brett mit Punkten und Kreuzen', (tester) async {
    Widget board(String fen, int from, {(int, int)? arrow}) {
      final p = Position.fromFen(fen);
      final t = targetsOf(p, from);
      return SizedBox(
        width: 480,
        child: BoardView(
          board: boardOf(p),
          selected: from,
          allowed: t.allowed,
          forbidden: t.forbidden,
          check: p.inCheck ? p.kings[p.side] : null,
          arrow: arrow,
        ),
      );
    }

    await show(
      tester,
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            board(
              'r1bqk2r/pppp1ppp/2n2n2/4p3/1bB1P3/2NP1N2/PPP2PPP/R1BQK2R w KQkq - 0 1',
              squareOf(2, 3),
              arrow: (squareOf(6, 0), squareOf(6, 4)),
            ),
            board(
              'rnb1kbnr/pppp1ppp/8/4p3/4P2q/3P1P2/PPP3PP/RNBQKBNR w KQkq - 0 1',
              squareOf(4, 0),
            ),
          ],
        ),
      ),
      size: const Size(960, 480),
    );
    await save(tester, 'brett', ratio: 1.5);
  });

  testWidgets('König zerbröckelt', (tester) async {
    final p = Position.fromFen('4k3/8/8/8/8/8/8/4K3 w - - 0 1');
    Widget row(bool fallen) => Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        children: [
          for (final color in const [white, black])
            SizedBox(
              width: 800,
              child: BoardView(
                board: boardOf(p),
                fallen: fallen ? p.kings[color] : null,
              ),
            ),
        ],
      ),
    );
    await show(tester, row(false), size: const Size(1600, 800));
    await tester.pumpWidget(RepaintBoundary(key: key, child: row(true)));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await save(tester, 'bruch$i', ratio: 1);
    }
  });

  testWidgets('Vibis Stimmungen', (tester) async {
    await show(
      tester,
      Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: Palette.background,
          child: Row(
            children: [
              for (final mood in VibiMood.values)
                VibiView(mood: mood, size: 200),
            ],
          ),
        ),
      ),
      size: const Size(1200, 134),
    );
    await save(tester, 'vibi');
  });

  testWidgets('Bilder der README', (tester) async {
    // Zwischengespeichertes aus anderen Tests würde hier ewig warten.
    rootBundle.clear();
    imageCache.clear();
    const phone = Size(400, 740), window = Size(1000, 640);
    Future<void> shot(String name) => save(tester, name, folder: 'docs');
    Future<void> wait([int ms = 1000]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
    }

    SharedPreferences.setMockInitialValues({
      'ratingVersion': 2,
      'elo': 640,
      'games': 34,
      'wins': 21,
    });
    await show(
      tester,
      VibessApp(
        profile: await Profile.load(),
        network: FakeNetwork(),
        brain: FakeBrain(['e7e5', 'b8c6', 'g8f6']),
        version: await loadAppVersion(),
      ),
      size: phone,
    );
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/logo.png'),
        tester.element(find.byType(Image)),
      ),
    );
    await wait();
    await shot('start');
    await tester.tap(find.byTooltip('Einstellungen'));
    await wait();
    await shot('einstellungen');
    await tester.tapAt(const Offset(5, 5));
    await wait();
    await tester.tap(find.text('Weiß'));
    await wait();
    await tester.tap(find.text('STARTEN'));
    await wait();
    Future<void> tap(String name) async {
      final box = tester.getRect(find.byType(BoardView));
      final cell = box.width / 8;
      await tester.tapAt(
        box.topLeft +
            Offset(
              ('abcdefgh'.indexOf(name[0]) + 0.5) * cell,
              (8.5 - int.parse(name[1])) * cell,
            ),
      );
      await tester.pump();
    }

    for (final (from, to) in [('e2', 'e4'), ('d1', 'h5'), ('f1', 'c4')]) {
      await tap(from);
      await tap(to);
      await wait();
      await wait();
    }
    await tap('h5');
    await wait(100);
    await shot('partie');
    tester.view.physicalSize = window;
    await wait(100);
    await shot('windows');
    tester.view.physicalSize = phone;
    await wait(100);
    await tap('f7');
    for (var i = 0; i < 18; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await shot('sieg');

    // Übertragen und zuschauen.
    final network = FakeNetwork();
    await tester.pumpWidget(const SizedBox());
    await show(
      tester,
      VibessApp(
        profile: await Profile.load(),
        network: network,
        brain: FakeBrain(['e7e5']),
        version: await loadAppVersion(),
      ),
      size: phone,
    );
    final host = LiveHost(network)
      ..code = '59173'
      ..update(
        stateOf(
          'e2e4 e7e5 g1f3 b8c6 f1c4',
          message: 'Hm, lass mich überlegen …',
          left: const Duration(minutes: 8, seconds: 41),
        ),
      );
    await host.start();
    await tester.tap(find.bySemanticsLabel('Partie zuschauen'));
    await wait();
    await tester.enterText(find.byType(TextField), '591');
    await wait();
    await shot('code');
    await tester.enterText(find.byType(TextField), '59172');
    await wait();
    await save(tester, 'code_falsch');
    await tester.enterText(find.byType(TextField), '59173');
    await wait();
    await wait();
    await shot('zuschauen');
    await tester.tap(find.text('ZUSCHAUEN BEENDEN'));
    await wait();
    host.dispose();
    await tester.tap(find.text('Weiß'));
    await wait();
    await tester.tap(find.text('STARTEN'));
    await wait();
    await save(tester, 'fernseher_aus');
    await tester.tap(find.byTooltip('Zuschauer'));
    await wait();
    await save(tester, 'zuschauer_aus');
    await tester.tap(find.text('ZUSCHAUEN ERLAUBEN'));
    await wait();
    await shot('uebertragen');
    tester.view.physicalSize = const Size(320, 568);
    await wait();
    await save(tester, 'uebertragen_klein');
    await tester.tapAt(const Offset(3, 3));
    await wait();
    await save(tester, 'fernseher_an');
    await tester.pumpWidget(const SizedBox());

    // Gegen einen Menschen, erst als Host.
    SharedPreferences.setMockInitialValues({'elo': 640, 'ratingVersion': 2});
    Future<void> fresh() async {
      await tester.pumpWidget(const SizedBox());
      await show(
        tester,
        VibessApp(
          profile: await Profile.load(),
          network: network,
          brain: FakeBrain([]),
          version: await loadAppVersion(),
        ),
        size: phone,
      );
    }

    await fresh();
    await tester.tap(find.bySemanticsLabel('Gegen Menschen spielen'));
    await wait();
    await wait();
    await shot('mitspieler');
    await tester.tap(find.text('Code eingeben'));
    await wait();
    await save(tester, 'mitspieler_code');
    await tester.tap(find.text('Mein Code'));
    await wait();
    final code = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(CodeBoxes),
            matching: find.byType(Text),
          ),
        )
        .map((digit) => digit.data)
        .join();
    final guest = await Duel.join(network, code);
    DuelGame? duel;
    guest
      ..onStart = ((game) => duel = game)
      ..announce(ready: true);
    await wait();
    await wait();
    await save(tester, 'host');
    tester.view.physicalSize = const Size(320, 568);
    await wait();
    await save(tester, 'host_klein');
    tester.view.physicalSize = phone;
    await wait();
    await tester.tap(find.text('Weiß'));
    await wait();
    await tester.tap(find.text('STARTEN'));
    await wait();
    final shared = Position.start();
    for (final (ply, (from, to)) in [
      ('e2', 'e4'),
      ('e7', 'e5'),
      ('g1', 'f3'),
      ('b8', 'c6'),
    ].indexed) {
      if (ply.isEven) {
        await tap(from);
        await tap(to);
      } else {
        duel!.sendMove(
          ply,
          chess.find(shared, '$from$to'),
          Duration(minutes: 9, seconds: 50 - ply * 4),
        );
      }
      shared.make(chess.find(shared, '$from$to'));
      await wait(3000);
      if (ply == 2) await save(tester, 'duell_gegner');
    }
    await tap('f1');
    await wait(100);
    await shot('duell');
    guest.leave();
    await wait();
    await save(tester, 'getrennt');

    // Und als Gast.
    await fresh();
    Duel? host2;
    final lobby = DuelLobby(network, (duel) => host2 = duel);
    await lobby.start();
    final hostCode = lobby.code;
    await tester.tap(find.bySemanticsLabel('Gegen Menschen spielen'));
    await wait();
    await tester.tap(find.text('Code eingeben'));
    await wait();
    await tester.enterText(find.byType(TextField), hostCode);
    await wait();
    await wait();
    host2!.announce(ready: true, minutes: [5, 10]);
    await wait();
    await shot('gast');
    tester.view.physicalSize = const Size(320, 568);
    await wait();
    await save(tester, 'gast_klein');
    await tester.pumpWidget(const SizedBox());
    lobby.dispose();

    // Weiß übersieht, dass die Dame auf h4 ungedeckt steht.
    final replay = Position.start();
    final moves = <int>[];
    for (final text in 'e2e4 e7e5 g1f3 d8h4 b1c3 h4g4 h2h3 g4g6'.split(' ')) {
      final move = chess.find(replay, text);
      moves.add(move);
      replay.make(move);
    }
    await show(
      tester,
      app(
        AnalysisScreen(
          moves: moves,
          playerColor: white,
          brain: _ReviewingBrain([]),
          sounds: Sounds(isOn: () => false),
          vibiElo: 640,
          playerScore: 0,
          ending: Ending.resigned,
        ),
      ),
      size: phone,
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await shot('analyse');

    // Der Springer gabelt auf c7 König und Turm.
    final fork = Position.start();
    final forkMoves = <int>[];
    for (final text
        in 'd2d4 d7d5 c1f4 b8c6 b1c3 c8f5 c3b5 d8d7 b5c7 e8d8'.split(' ')) {
      final move = chess.find(fork, text);
      forkMoves.add(move);
      fork.make(move);
    }
    await tester.pumpWidget(const SizedBox());
    await show(
      tester,
      app(
        AnalysisScreen(
          moves: forkMoves,
          playerColor: white,
          brain: _ReviewingBrain([]),
          sounds: Sounds(isOn: () => false),
          vibiElo: 640,
          playerScore: 0,
          ending: Ending.resigned,
        ),
      ),
      size: phone,
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 1));
      if (find.text('Exzellenter Zug!').evaluate().isNotEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Exzellenter Zug!'), findsOneWidget);
    await save(tester, 'gabel');

    // Schach durch die Dame: Der König darf nicht überall hin.
    final p = Position.fromFen(
      'rnb1kbnr/pppp1ppp/8/4p3/4P2q/3P1P2/PPP3PP/RNBQKBNR w KQkq - 0 1',
    );
    final targets = targetsOf(p, squareOf(4, 0));
    await show(
      tester,
      Directionality(
        textDirection: TextDirection.ltr,
        child: BoardView(
          board: boardOf(p),
          selected: squareOf(4, 0),
          allowed: targets.allowed,
          forbidden: targets.forbidden,
          check: p.kings[white],
        ),
      ),
      size: const Size(400, 400),
    );
    await shot('kreuze');
  });
}
