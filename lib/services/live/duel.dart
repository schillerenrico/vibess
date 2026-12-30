import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../../chess/position.dart';
import '../profile.dart';
import 'live.dart';
import 'network.dart';

/// Ändert sich, sobald alte Versionen nicht mehr mitspielen können.
const _version = 1;

/// Meldung zu einem Fehler beim Spiel gegen einen Menschen.
String duelText(LiveError error) => switch (error) {
  LiveError.full => 'Hier wird schon gespielt.',
  LiveError.ended => 'Dein Mitspieler hat die Verbindung getrennt.',
  LiveError.lost => 'Die Verbindung zum Mitspieler ist abgebrochen.',
  _ => error.text,
};

/// Wartet unter dem eigenen Code auf einen Mitspieler.
class DuelLobby extends ChangeNotifier {
  /// Bleibt gleich, solange die App läuft und niemand sonst ihn hat.
  static String _code = newCode();

  final LiveNetwork network;
  final void Function(Duel duel) onDuel;
  DuelLobby(this.network, this.onDuel);

  String get code => _code;

  /// Der Code gilt, ein Mitspieler kann kommen.
  bool open = false;
  LiveError? error;

  Door? _door;

  /// Zählt hoch, damit ein überholter Versuch nichts mehr öffnet.
  int _attempt = 0;
  Duel? _candidate;
  bool _disposed = false;

  Future<void> start() async {
    final attempt = ++_attempt;
    error = null;
    _notify();
    try {
      final door = await _openDoor(attempt);
      if (attempt != _attempt) return door.close();
      _door = door;
      open = true;
    } on LiveError catch (problem) {
      if (attempt != _attempt) return;
      error = network.online.value ? problem : LiveError.offline;
    }
    _notify();
  }

  Future<Door> _openDoor(int attempt) async {
    for (var tries = 0; tries < 5; tries++) {
      try {
        return await network.open(
          Room.play,
          _code,
          admits: () => _candidate != null ? LiveError.full : null,
          onLink: (link) => _welcome(link, attempt),
        );
      } on CodeTaken {
        if (attempt == _attempt) _code = newCode();
      }
    }
    throw LiveError.unreachable;
  }

  Future<void> _welcome(Link link, int attempt) async {
    if (attempt != _attempt || _candidate != null) return link.close();
    final duel = _candidate = Duel._(link, isHost: true);
    try {
      await duel._greeted;
    } on LiveError {
      // Der nächste darf es versuchen.
      if (_candidate == duel) _candidate = null;
      return;
    }
    if (attempt != _attempt) return duel.leave();
    stop(keep: true);
    onDuel(duel);
  }

  void stop({bool keep = false}) {
    _attempt++;
    _door?.close();
    _door = null;
    open = false;
    if (!keep) _candidate?.leave();
    _candidate = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}

/// Verbindung zweier Geräte, die beliebig viele Partien gegeneinander spielen.
/// Der Host bestimmt Farbe und Bedenkzeit.
class Duel extends ChangeNotifier {
  final Link _link;
  final bool isHost;

  /// Der andere ist auf der Startseite und bereit für die nächste Partie.
  bool partnerReady = false;

  /// Bedenkzeiten, die beim Host eingestellt sind; nur beim Gast.
  List<int>? hostMinutes;

  /// Der Host hat eine Partie begonnen; nur beim Gast.
  void Function(DuelGame game)? onStart;

  DuelGame? game;
  final _hello = Completer<void>();
  final _ended = Completer<LiveError>();
  late final Timer _timer;
  DateTime _seen = clock.now();
  bool _closed = false, _disposed = false;

  Future<void> get _greeted => _hello.future;

  /// Meldet sich, wenn die Verbindung ohne eigenes Zutun aufhört.
  Future<LiveError> get ended => _ended.future;

  Duel._(this._link, {required this.isHost}) {
    _hello.future.ignore();
    _timer = Timer.periodic(liveBeat, (_) {
      if (clock.now().difference(_seen) > liveSilence) {
        return _end(LiveError.lost);
      }
      _link.send(livePing);
    });
    _link
      ..onClosed = (() => _end(LiveError.lost))
      ..onMessage = _receive;
    _send({'t': 'hello', 'v': _version});
  }

  /// Verbindet sich als Gast. Wirft [LiveError].
  static Future<Duel> join(LiveNetwork network, String code) async {
    if (!network.online.value) throw LiveError.offline;
    final duel = Duel._(await network.join(Room.play, code), isHost: false);
    try {
      await duel._greeted.timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw LiveError.failed,
      );
      return duel;
    } on LiveError {
      duel.leave();
      rethrow;
    }
  }

  void _send(Map<String, Object?> message) => _link.send(jsonEncode(message));

  void _receive(String text) {
    if (_closed) return;
    _seen = clock.now();
    final data = readMessage(text);
    if (data == null) return;
    if (data['t'] == 'bye') return _end(LiveError.ended);
    if (!_hello.isCompleted) {
      if (data['t'] != 'hello') return;
      if (data['v'] != _version) return _end(LiveError.version);
      return _hello.complete();
    }
    switch (data) {
      case {'t': 'lobby', 'ready': final bool ready}:
        partnerReady = ready;
        if (data['minutes'] case [final int whites, final int blacks]
            when !isHost && _known(whites) && _known(blacks)) {
          hostMinutes = [whites, blacks];
        }
        _notify();
      case {
            't': 'start',
            'game': final int number,
            'color': final int color && (white || black),
            'minutes': final int minutes,
          }
          when !isHost && _known(minutes):
        game?._close();
        game = DuelGame._(this, number, color, minutes);
        onStart?.call(game!);
      case {'t': 'move' || 'over', 'game': final int number}
          when number == game?._number:
        game!._receive(data);
    }
  }

  static bool _known(int minutes) => Profile.minuteChoices.contains(minutes);

  /// Meldet, ob dieses Gerät für eine Partie bereit ist; der Host schickt
  /// seine Bedenkzeiten mit.
  void announce({required bool ready, List<int>? minutes}) =>
      _send({'t': 'lobby', 'ready': ready, 'minutes': minutes});

  /// Beginnt als Host eine Partie, in der er [color] spielt.
  DuelGame start(int color, int minutes) {
    final number = (game?._number ?? 0) + 1;
    game?._close();
    // Der Gast meldet sich zurück, wenn er wieder auf der Startseite ist.
    partnerReady = false;
    _send({
      't': 'start',
      'game': number,
      'color': color ^ 1,
      'minutes': minutes,
    });
    game = DuelGame._(this, number, color, minutes);
    _notify();
    return game!;
  }

  void _end(LiveError reason) {
    if (_closed) return;
    if (!_hello.isCompleted) _hello.completeError(reason);
    _close();
    _ended.complete(reason);
  }

  /// Trennt die Verbindung von sich aus.
  void leave() {
    if (_closed) return;
    _closed = true;
    _link.send(liveBye);
    _close();
  }

  void _close() {
    _closed = true;
    _timer.cancel();
    game?._close();
    _link.close();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    leave();
    super.dispose();
  }
}

sealed class DuelEvent {}

/// Zug des Gegners, der [ply]-te der Partie, und seine restliche Zeit.
class DuelMove extends DuelEvent {
  final int ply, move;
  final Duration? left;
  DuelMove(this.ply, this.move, this.left);
}

class DuelResigned extends DuelEvent {}

class DuelTimedOut extends DuelEvent {}

/// Eine Partie gegen einen Menschen aus Sicht dieses Geräts. Jedes Gerät führt
/// seine eigene Uhr und meldet, wenn sie abläuft.
class DuelGame {
  final Duel _duel;
  final int _number;
  final int playerColor;

  /// Bedenkzeit für jeden, 0 heißt ohne Limit.
  final int minutes;

  /// Die Partie ist entschieden.
  bool over = false;

  /// Hebt alles auf, bis jemand zuhört.
  final _events = StreamController<DuelEvent>();

  DuelGame._(this._duel, this._number, this.playerColor, this.minutes);

  Stream<DuelEvent> get events => _events.stream;

  void _receive(Map<dynamic, dynamic> data) {
    if (_events.isClosed) return;
    switch (data) {
      case {
        't': 'move',
        'ply': final int ply,
        'move': final int move,
        'left': final int? left,
      }:
        _events.add(DuelMove(ply, move, durationOf(left)));
      case {'t': 'over', 'how': 'resigned'}:
        _events.add(DuelResigned());
      case {'t': 'over', 'how': 'timeout'}:
        _events.add(DuelTimedOut());
    }
  }

  void sendMove(int ply, int move, Duration? left) => _duel._send({
    't': 'move',
    'game': _number,
    'ply': ply,
    'move': move,
    'left': left?.inMilliseconds,
  });

  void sendResigned() =>
      _duel._send({'t': 'over', 'game': _number, 'how': 'resigned'});

  void sendTimedOut() =>
      _duel._send({'t': 'over', 'game': _number, 'how': 'timeout'});

  /// Die Geräte sind sich über die Stellung nicht einig.
  void giveUp() => _duel._end(LiveError.version);

  void _close() => _events.close();
}
