import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../../chess/game.dart';
import '../../chess/position.dart';
import 'network.dart';

const codeLength = 5;

String newCode() {
  final random = Random.secure();
  return [for (var i = 0; i < codeLength; i++) random.nextInt(10)].join();
}

/// Beide Seiten melden sich regelmäßig; bleibt das aus, ist die andere weg.
const liveBeat = Duration(seconds: 5), liveSilence = Duration(seconds: 16);
const livePing = '{"t":"ping"}', liveBye = '{"t":"bye"}';

/// Alles, was ein Zuschauer von einer Partie sieht.
class LiveState {
  /// Partien zwischen Menschen haben ein eigenes Format, das Versionen vor
  /// 1.11 ablehnen.
  static const _solo = 1, _duel = 2;

  final List<int> moves;
  final int playerColor;
  final int elo;
  final int eloChange;

  /// Vibis Spielstärke; null, wenn zwei Menschen gegeneinander spielen.
  final int? vibiElo;

  /// Was Vibi gerade sagt.
  final String message;

  /// Restliche Bedenkzeit; null ohne Zeitlimit.
  final Duration? left;

  /// Die Uhr läuft gerade.
  final bool ticking;
  final Ending? ending;

  /// Zwischen Menschen: Bedenkzeit des Gegners und Punkte des Spielers.
  final Duration? otherLeft;
  final double? score;

  const LiveState({
    required this.moves,
    required this.playerColor,
    required this.elo,
    this.eloChange = 0,
    required this.vibiElo,
    required this.message,
    this.left,
    this.ticking = false,
    this.ending,
    this.otherLeft,
    this.score,
  });

  String encode({bool withTime = true}) => jsonEncode({
    't': 'state',
    'v': vibiElo == null ? _duel : _solo,
    'moves': moves,
    'color': playerColor,
    'elo': elo,
    'change': eloChange,
    'vibi': vibiElo ?? 0,
    'text': message,
    if (withTime) 'left': left?.inMilliseconds,
    'ticking': ticking,
    'ending': ending?.name,
    if (vibiElo == null) ...{
      if (withTime) 'otherLeft': otherLeft?.inMilliseconds,
      'score': score,
    },
  });

  /// Prüft alles, denn die Nachricht kommt von einem fremden Gerät.
  static LiveState? decode(Map<dynamic, dynamic> data) {
    if (data
        case {
          'v': final int format && (_solo || _duel),
          'moves': final List<dynamic> list,
          'color': final int color && (white || black),
          'elo': final int elo,
          'change': final int change,
          'vibi': final int vibi,
          'text': final String text,
          'left': final int? left,
          'ticking': final bool ticking,
          'ending': final String? endingName,
        }
        when list.length <= 2000 && text.length <= 200) {
      final position = Position.start();
      final moves = <int>[];
      for (final move in list) {
        if (move is! int || !position.legalMoves().contains(move)) return null;
        position.make(move);
        moves.add(move);
      }
      final ending = Ending.values.asNameMap()[endingName];
      if (endingName != null && ending == null) return null;
      final duel = format == _duel;
      final otherLeft = data['otherLeft'], score = data['score'];
      if (duel) {
        if (otherLeft is! int?) return null;
        if (ending == null
            ? score != null
            : !const [0, 0.5, 1].contains(score)) {
          return null;
        }
      }
      return LiveState(
        moves: moves,
        playerColor: color,
        elo: elo.clamp(0, 9999),
        eloChange: change.clamp(-999, 999),
        vibiElo: duel ? null : vibi.clamp(0, 9999),
        message: text,
        left: durationOf(left),
        otherLeft: duel ? durationOf(otherLeft as int?) : null,
        score: duel ? (score as num?)?.toDouble() : null,
        ticking: ticking,
        ending: ending,
      );
    }
    return null;
  }

  /// Punkte des Spielers, sobald die Partie zu Ende ist.
  double? scoreFor(Position position) => switch (ending) {
    null => null,
    _ when vibiElo == null => score,
    Ending.checkmate => position.side == playerColor ? 0 : 1,
    Ending.timeout || Ending.resigned => 0,
    _ => 0.5,
  };
}

/// Zeitangabe eines fremden Geräts.
Duration? durationOf(int? ms) =>
    ms == null ? null : Duration(milliseconds: ms.clamp(0, 86400000));

Map<dynamic, dynamic>? readMessage(String text) {
  if (text.length > 40000) return null;
  try {
    final data = jsonDecode(text);
    return data is Map ? data : null;
  } on FormatException {
    return null;
  }
}

class _Viewer {
  final Link link;
  DateTime seen = clock.now();
  _Viewer(this.link);
}

/// Überträgt eine Partie an alle, die ihren Code kennen.
class LiveHost extends ChangeNotifier {
  static const maxViewers = 30;

  final LiveNetwork network;
  LiveHost(this.network);

  String code = newCode();
  bool active = false, starting = false;
  LiveError? error;

  bool _admitting = true;
  bool get admitting => _admitting;
  set admitting(bool value) {
    _admitting = value;
    notifyListeners();
  }

  final _viewers = <_Viewer>[];
  int get viewers => _viewers.length;

  Door? _door;
  Timer? _timer;
  LiveState? _state;
  String? _sent;
  bool _disposed = false;

  Future<void> start() async {
    if (active || starting) return;
    starting = true;
    error = null;
    notifyListeners();
    try {
      final door = await _open();
      if (_disposed) return door.close();
      _door = door;
      active = true;
      _timer = Timer.periodic(liveBeat, (_) => _checkViewers());
    } on LiveError catch (problem) {
      error = network.online.value ? problem : LiveError.offline;
    }
    starting = false;
    if (!_disposed) notifyListeners();
  }

  /// Ist der Code anderswo vergeben, bekommt die Partie einen neuen.
  Future<Door> _open() async {
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        return await network.open(
          Room.watch,
          code,
          admits: () => !active || !_admitting
              ? LiveError.invalidCode
              : (viewers >= maxViewers ? LiveError.full : null),
          onLink: _welcome,
        );
      } on CodeTaken {
        code = newCode();
      }
    }
    throw LiveError.unreachable;
  }

  void _welcome(Link link) {
    final viewer = _Viewer(link);
    link
      ..onMessage = ((_) => viewer.seen = clock.now())
      ..onClosed = (() => _remove(viewer));
    _viewers.add(viewer);
    if (_state case final state?) link.send(state.encode());
    notifyListeners();
  }

  void _remove(_Viewer viewer) {
    if (_viewers.remove(viewer) && !_disposed) notifyListeners();
  }

  void _checkViewers() {
    for (final viewer in [..._viewers]) {
      if (clock.now().difference(viewer.seen) > liveSilence) {
        viewer.link.close();
        _remove(viewer);
      } else {
        viewer.link.send(livePing);
      }
    }
  }

  /// Neuer Stand der Partie. Gesendet wird nur, wenn sich mehr als die Zeit
  /// geändert hat; die läuft beim Zuschauer von selbst weiter.
  void update(LiveState state) {
    _state = state;
    final key = state.encode(withTime: false);
    if (key == _sent) return;
    _sent = key;
    if (_viewers.isEmpty) return;
    final text = state.encode();
    for (final viewer in _viewers) {
      viewer.link.send(text);
    }
  }

  void stop() {
    _timer?.cancel();
    _door?.close();
    _door = null;
    active = false;
    final leaving = [..._viewers];
    _viewers.clear();
    for (final viewer in leaving) {
      viewer.link
        ..send(liveBye)
        ..close();
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}

/// Eine fremde Partie, der dieses Gerät zuschaut.
class LiveWatch {
  final Link _link;
  final ValueNotifier<LiveState> state;
  final _ended = Completer<LiveError>();
  late final Timer _timer;
  DateTime _seen = clock.now();

  /// Meldet sich, wenn die Übertragung ohne eigenes Zutun aufhört.
  Future<LiveError> get ended => _ended.future;

  LiveWatch._(this._link, LiveState first) : state = ValueNotifier(first) {
    _timer = Timer.periodic(liveBeat, (_) {
      if (clock.now().difference(_seen) > liveSilence) {
        return _end(LiveError.lost);
      }
      _link.send(livePing);
    });
  }

  /// Wirft [LiveError].
  static Future<LiveWatch> join(LiveNetwork network, String code) async {
    if (!network.online.value) throw LiveError.offline;
    final link = await network.join(Room.watch, code);
    final first = Completer<LiveWatch>();
    LiveWatch? watch;
    void fail(LiveError error) {
      if (!first.isCompleted) first.completeError(error);
      watch?._end(error);
    }

    link
      ..onClosed = (() => fail(LiveError.lost))
      ..onMessage = ((text) {
        final data = readMessage(text);
        watch?._seen = clock.now();
        switch (data?['t']) {
          case 'bye':
            fail(LiveError.ended);
          case 'state':
            final state = LiveState.decode(data!);
            if (state == null) return fail(LiveError.version);
            if (watch case final watch?) {
              if (!watch._ended.isCompleted) watch.state.value = state;
            } else if (!first.isCompleted) {
              first.complete(watch = LiveWatch._(link, state));
            }
        }
      });
    try {
      return await first.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw LiveError.failed,
      );
    } on LiveError {
      link.close();
      rethrow;
    }
  }

  void _end(LiveError reason) {
    if (_ended.isCompleted) return;
    _ended.complete(reason);
    close();
  }

  void close() {
    _timer.cancel();
    _link.close();
  }
}
