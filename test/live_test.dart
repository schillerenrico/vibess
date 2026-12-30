import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vibess/chess/game.dart';
import 'package:vibess/chess/position.dart';
import 'package:vibess/services/live/live.dart';
import 'package:vibess/services/live/network.dart';

import 'fake_network.dart';
import 'position_test.dart' as chess;

List<int> movesOf(String text) {
  final position = Position.start();
  return [
    for (final name in text.split(' '))
      () {
        final move = chess.find(position, name);
        position.make(move);
        return move;
      }(),
  ];
}

LiveState stateOf(
  String moves, {
  String message = 'Hallo',
  Duration? left,
  Ending? ending,
}) => LiveState(
  moves: moves.isEmpty ? [] : movesOf(moves),
  playerColor: white,
  elo: 640,
  eloChange: 10,
  vibiElo: 700,
  message: message,
  left: left,
  ending: ending,
);

void main() {
  test('Stand übersteht die Übertragung', () {
    final state = stateOf(
      'e2e4 e7e5',
      left: const Duration(seconds: 90),
      ending: Ending.resigned,
    );
    final copy = LiveState.decode(jsonDecode(state.encode()) as Map)!;
    expect(copy.encode(), state.encode());
  });

  test('Unsinn von fremden Geräten wird verworfen', () {
    Map<String, dynamic> good() =>
        jsonDecode(stateOf('e2e4').encode()) as Map<String, dynamic>;
    expect(LiveState.decode(good()), isNotNull);
    for (final (key, value) in [
      ('moves', [1]),
      ('moves', ['x']),
      ('moves', movesOf('e2e4') + movesOf('e2e4')),
      ('color', 7),
      ('text', 'x' * 300),
      ('ending', 'quatsch'),
      ('v', 99),
      ('elo', null),
    ]) {
      expect(LiveState.decode(good()..[key] = value), isNull, reason: key);
    }
  });

  testWidgets('Zuschauer kommen, sehen Züge und gehen', (tester) async {
    final network = FakeNetwork();
    final host = LiveHost(network)..update(stateOf(''));
    expect(host.code, matches(r'^\d{5}$'));
    Future<void> refused() => expectLater(
      LiveWatch.join(network, host.code),
      throwsA(LiveError.invalidCode),
    );

    await refused();
    await host.start();
    final first = await LiveWatch.join(network, host.code);
    final second = await LiveWatch.join(network, host.code);
    expect(host.viewers, 2);
    host.update(stateOf('e2e4', message: 'Aha'));
    expect(first.state.value.moves, movesOf('e2e4'));
    expect(second.state.value.message, 'Aha');

    // Gesperrt gilt nur für neue.
    host.admitting = false;
    await refused();
    expect(host.viewers, 2);
    host.admitting = true;

    second.close();
    expect(host.viewers, 1);
    // Lebenszeichen halten die Verbindung auch ohne Züge.
    await tester.pump(const Duration(minutes: 2));
    expect(host.viewers, 1);

    host.stop();
    expect(await first.ended, LiveError.ended);
    expect(host.viewers, 0);
    await refused();

    // Mit demselben Code geht es weiter.
    await host.start();
    final again = await LiveWatch.join(network, host.code);
    expect(again.state.value.message, 'Aha');
    host.dispose();
    expect(await again.ended, LiveError.ended);
  });

  testWidgets('Verstummt eine Seite, gilt sie als weg', (tester) async {
    final network = FakeNetwork();
    final host = LiveHost(network)..update(stateOf(''));
    await host.start();
    // Dieser Zuschauer meldet sich nie.
    await network.join(Room.watch, host.code);
    expect(host.viewers, 1);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 5));
    }
    expect(host.viewers, 0);
    host.dispose();
  });

  test(
    'Vergebener Code wird gewechselt, ohne Netz gibt es einen Fehler',
    () async {
      final network = FakeNetwork()..taken = 2;
      final host = LiveHost(network);
      final before = host.code;
      await host.start();
      expect(host.active, isTrue);
      expect(host.code, isNot(before));
      host.stop();
      network.online.value = false;
      await host.start();
      expect((host.active, host.error), (false, LiveError.offline));
      host.dispose();
    },
  );
}
