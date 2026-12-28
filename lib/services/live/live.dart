import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../../chess/game.dart';
import '../../chess/position.dart';
import 'network.dart';

const codeLength = 5;

/// Beide Seiten melden sich regelmäßig; bleibt das aus, ist die andere weg.
const _beat = Duration(seconds: 5), _silence = Duration(seconds: 16);
const _ping = '{"t":"ping"}', _bye = '{"t":"bye"}';

/// Alles, was ein Zuschauer von einer Partie sieht.
class LiveState {
  /// Ändert sich, sobald alte Versionen neue Partien nicht mehr verstehen.
  static const _format = 1;

  final List<int> moves;
  final int playerColor;
  final int elo;
  final int eloChange;
  final int vibiElo;

  /// Was Vibi gerade sagt.
  final String message;

  /// Restliche Bedenkzeit; null ohne Zeitlimit.
  final Duration? left;

  /// Die Uhr läuft gerade.
  final bool ticking;
  final Ending? ending;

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
  });

  String encode({bool withTime = true}) => jsonEncode({
    't': 'state',
    'v': _format,
    'moves': moves,
    'color': playerColor,
    'elo': elo,
    'change': eloChange,
    'vibi': vibiElo,
    'text': message,
    if (withTime) 'left': left?.inMilliseconds,
    'ticking': ticking,
    'ending': ending?.name,
  });

  /// Prüft alles, denn die Nachricht kommt von einem fremden Gerät.
  static LiveState? decode(Map<dynamic, dynamic> data) {
    if (data
        case {
          'v': _format,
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
      return LiveState(
        moves: moves,
        playerColor: color,
        elo: elo.clamp(0, 9999),
        eloChange: change.clamp(-999, 999),
        vibiElo: vibi.clamp(0, 9999),
        message: text,
        left: left == null
            ? null
            : Duration(milliseconds: left.clamp(0, 86400000)),
        ticking: ticking,
        ending: ending,
      );
    }
    return null;
  }

  /// Punkte des Spielers, sobald die Partie zu Ende ist.
  double? scoreFor(Position position) => switch (ending) {
    null => null,
    Ending.checkmate => position.side == playerColor ? 0 : 1,
    Ending.timeout || Ending.resigned => 0,
    _ => 0.5,
  };
}

Map<dynamic, dynamic>? _read(String text) {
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

  String code = _newCode();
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

  static String _newCode() {
    final random = Random.secure();
    return [for (var i = 0; i < codeLength; i++) random.nextInt(10)].join();
  }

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
      _timer = Timer.periodic(_beat, (_) => _checkViewers());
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
          code,
          admits: () => !active || !_admitting
              ? LiveError.invalidCode
              : (viewers >= maxViewers ? LiveError.full : null),
          onLink: _welcome,
        );
      } on CodeTaken {
        code = _newCode();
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
      if (clock.now().difference(viewer.seen) > _silence) {
        viewer.link.close();
        _remove(viewer);
      } else {
        viewer.link.send(_ping);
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
        ..send(_bye)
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
    _timer = Timer.periodic(_beat, (_) {
      if (clock.now().difference(_seen) > _silence) return _end(LiveError.lost);
      _link.send(_ping);
    });
  }

  /// Wirft [LiveError].
  static Future<LiveWatch> join(LiveNetwork network, String code) async {
    if (!network.online.value) throw LiveError.offline;
    final link = await network.join(code);
    final first = Completer<LiveWatch>();
    LiveWatch? watch;
    void fail(LiveError error) {
      if (!first.isCompleted) first.completeError(error);
      watch?._end(error);
    }

    link
      ..onClosed = (() => fail(LiveError.lost))
      ..onMessage = ((text) {
        final data = _read(text);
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
