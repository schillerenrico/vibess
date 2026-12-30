import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'broker.dart';
import 'network.dart';

const _configuration = {
  // Sagen einem Gerät nur, unter welcher Adresse es von außen zu sehen ist.
  'iceServers': [
    {
      'urls': ['stun:stun.cloudflare.com:3478', 'stun:stun.l.google.com:19302'],
    },
  ],
};

/// So lange darf der Aufbau einer direkten Verbindung dauern.
const _patience = Duration(seconds: 20);

/// Beschreibt eine Verbindung ohne Inhalt. Ganz ohne trennt der Vermittler.
const _emptySdp = 'v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\ns=-\r\nt=0 0\r\n';

String _idOf(Room room, String code) => switch (room) {
  Room.watch => 'vibess-live-$code',
  Room.play => 'vibess-play-$code',
};

/// Direkte Verbindungen per WebRTC.
class PeerNetwork implements LiveNetwork {
  @override
  final ValueNotifier<bool> online = ValueNotifier(true);

  PeerNetwork() {
    final connectivity = Connectivity();
    void update(List<ConnectivityResult> results) => online.value = results.any(
      (result) => result != ConnectivityResult.none,
    );
    // Ohne Auskunft gilt das Gerät als verbunden, Fehler zeigen sich später.
    connectivity.checkConnectivity().then(update, onError: (_) {});
    connectivity.onConnectivityChanged.listen(update, onError: (_) {});
  }

  @override
  Future<Door> open(
    Room room,
    String code, {
    required LiveError? Function() admits,
    required void Function(Link link) onLink,
  }) async {
    final door = _PeerDoor(_idOf(room, code), admits, onLink);
    await door._connect();
    return door;
  }

  @override
  Future<Link> join(Room room, String code) async {
    final host = _idOf(room, code);
    final result = Completer<Link>();
    void fail(LiveError error) {
      if (!result.isCompleted) result.completeError(error);
    }

    // Ein Fehler kann schon vor dem Warten auf das Ergebnis eintreffen.
    result.future.ignore();
    _PeerLink? link;
    final broker = await Broker.connect(
      Broker.randomId(),
      Broker.randomId(),
      onMessage: (type, from, payload) {
        if (from != host) return;
        switch (type) {
          case 'ANSWER':
            switch (payload['metadata']) {
              case 'refused':
                fail(LiveError.invalidCode);
              case 'full':
                fail(LiveError.full);
              default:
                link?.describe(payload['sdp']);
            }
          case 'CANDIDATE':
            link?.addCandidate(payload['candidate']);
          case 'EXPIRE':
            // Unter diesem Code ist niemand angemeldet.
            fail(LiveError.invalidCode);
        }
      },
      onClosed: () => fail(LiveError.unreachable),
    );
    try {
      final started = link = await _PeerLink.create(
        (candidate) => broker.send('CANDIDATE', host, {'candidate': candidate}),
      );
      started
        ..onOpen = (() {
          if (!result.isCompleted) result.complete(started);
        })
        ..onClosed = (() => fail(LiveError.failed));
      broker.send('OFFER', host, {
        'sdp': await started.offer(),
        'label': 'partie',
        'reliable': true,
        'serialization': 'raw',
      });
      return await result.future.timeout(
        _patience,
        onTimeout: () => throw LiveError.failed,
      );
    } catch (error) {
      link?.close();
      if (error is LiveError) rethrow;
      throw LiveError.failed;
    } finally {
      broker.close();
    }
  }
}

class _Arrival {
  _PeerLink? link;

  /// Kandidaten, die schon vor der Verbindung da waren.
  final early = <Object?>[];
}

class _PeerDoor implements Door {
  final String _id;
  final LiveError? Function() _admits;
  final void Function(Link link) _onLink;
  final _token = Broker.randomId();

  /// Zuschauer, deren Verbindung gerade entsteht.
  final _pending = <String, _Arrival>{};
  Broker? _broker;
  Timer? _retry;
  bool _closed = false;

  _PeerDoor(this._id, this._admits, this._onLink);

  Future<void> _connect() async {
    final broker = await Broker.connect(
      _id,
      _token,
      onMessage: _receive,
      onClosed: _reconnect,
    );
    if (_closed) return broker.close();
    _broker = broker;
  }

  /// Wer schon zuschaut, merkt davon nichts.
  void _reconnect() {
    _broker = null;
    if (_closed) return;
    _retry = Timer(const Duration(seconds: 5), () async {
      try {
        await _connect();
      } on Exception {
        _reconnect();
      }
    });
  }

  void _receive(String type, String from, Map<dynamic, dynamic> payload) {
    switch (type) {
      case 'OFFER':
        _answer(from, payload['sdp']);
      case 'CANDIDATE':
        final arrival = _pending[from];
        if (arrival?.link case final link?) {
          link.addCandidate(payload['candidate']);
        } else if (arrival != null && arrival.early.length < 50) {
          arrival.early.add(payload['candidate']);
        }
    }
  }

  Future<void> _answer(String from, Object? offer) async {
    if (_closed || _pending.containsKey(from)) return;
    final refusal = _pending.length >= 10 ? LiveError.full : _admits();
    if (refusal != null) {
      _broker?.send('ANSWER', from, {
        'sdp': {'type': 'answer', 'sdp': _emptySdp},
        'metadata': refusal == LiveError.full ? 'full' : 'refused',
      });
      return;
    }
    final arrival = _pending[from] = _Arrival();
    void drop() {
      _pending.remove(from);
      arrival.link?.close();
    }

    try {
      final started = arrival.link = await _PeerLink.create(
        (candidate) =>
            _broker?.send('CANDIDATE', from, {'candidate': candidate}),
      );
      if (_closed) return drop();
      arrival.early.forEach(started.addCandidate);
      final timeout = Timer(_patience, drop);
      started
        ..onClosed = (() {
          timeout.cancel();
          drop();
        })
        ..onOpen = (() {
          timeout.cancel();
          _pending.remove(from);
          // Inzwischen kann Schluss sein oder niemand mehr hineindürfen.
          if (_closed || _admits() != null) return started.close();
          started.onClosed = null;
          _onLink(started);
        });
      if (!await started.describe(offer)) return drop();
      _broker?.send('ANSWER', from, {'sdp': await started.answer()});
    } catch (_) {
      drop();
    }
  }

  @override
  void close() {
    _closed = true;
    _retry?.cancel();
    _broker?.close();
    for (final arrival in _pending.values) {
      arrival.link?.close();
    }
    _pending.clear();
  }
}

class _PeerLink implements Link {
  final RTCPeerConnection _connection;
  final void Function(Map<String, Object?> candidate) _sendCandidate;
  RTCDataChannel? _channel;
  VoidCallback? onOpen;
  bool _open = false, _closed = false, _described = false;

  @override
  VoidCallback? onClosed;

  void Function(String text)? _onMessage;

  /// Nachrichten, auf die noch niemand hört.
  final _unread = <String>[];

  @override
  void Function(String text)? get onMessage => _onMessage;

  @override
  set onMessage(void Function(String text)? listener) {
    _onMessage = listener;
    if (listener == null) return;
    final unread = [..._unread];
    _unread.clear();
    unread.forEach(listener);
  }

  void _received(String text) {
    if (_closed) return;
    if (_onMessage case final listener?) {
      listener(text);
    } else if (_unread.length < 10) {
      _unread.add(text);
    }
  }

  /// Kandidaten, die vor der Beschreibung der Gegenseite kamen.
  final _early = <RTCIceCandidate>[];

  _PeerLink._(this._connection, this._sendCandidate) {
    _connection
      ..onIceCandidate = ((candidate) {
        if (candidate.candidate case final text? when text.isNotEmpty) {
          _sendCandidate({
            'candidate': text,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          });
        }
      })
      ..onConnectionState = ((state) {
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
          _lost();
        }
      })
      ..onDataChannel = _use;
  }

  static Future<_PeerLink> create(
    void Function(Map<String, Object?> candidate) sendCandidate,
  ) async =>
      _PeerLink._(await createPeerConnection(_configuration), sendCandidate);

  void _use(RTCDataChannel channel) {
    if (_channel != null) return;
    _channel = channel;
    channel
      ..onMessage = ((message) {
        if (!message.isBinary) _received(message.text);
      })
      ..onDataChannelState = _stateChanged;
    if (channel.state case final state?) _stateChanged(state);
  }

  void _stateChanged(RTCDataChannelState state) {
    if (state == RTCDataChannelState.RTCDataChannelOpen && !_open && !_closed) {
      _open = true;
      onOpen?.call();
    } else if (state == RTCDataChannelState.RTCDataChannelClosed) {
      _lost();
    }
  }

  Map<String, Object?> _wire(RTCSessionDescription description) => {
    'type': description.type,
    'sdp': description.sdp,
  };

  Future<Map<String, Object?>> offer() async {
    _use(await _connection.createDataChannel('partie', RTCDataChannelInit()));
    final description = await _connection.createOffer({});
    await _connection.setLocalDescription(description);
    return _wire(description);
  }

  Future<Map<String, Object?>> answer() async {
    final description = await _connection.createAnswer({});
    await _connection.setLocalDescription(description);
    return _wire(description);
  }

  Future<bool> describe(Object? payload) async {
    if (payload case {'type': final String type, 'sdp': final String sdp}) {
      try {
        await _connection.setRemoteDescription(
          RTCSessionDescription(sdp, type),
        );
      } catch (_) {
        return false;
      }
      _described = true;
      _early
        ..forEach(_add)
        ..clear();
      return true;
    }
    return false;
  }

  void addCandidate(Object? payload) {
    if (payload case {'candidate': final String text}) {
      final mid = payload['sdpMid'], line = payload['sdpMLineIndex'];
      final candidate = RTCIceCandidate(
        text,
        mid is String ? mid : null,
        line is int ? line : null,
      );
      if (_described) {
        _add(candidate);
      } else if (_early.length < 50) {
        _early.add(candidate);
      }
    }
  }

  void _add(RTCIceCandidate candidate) {
    if (!_closed) _connection.addCandidate(candidate).catchError((_) {});
  }

  @override
  void send(String text) {
    if (!_open || _closed) return;
    _channel!.send(RTCDataChannelMessage(text)).catchError((_) {});
  }

  void _lost() {
    if (_closed) return;
    final tell = onClosed;
    close();
    tell?.call();
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    onClosed = null;
    unawaited(_release());
  }

  Future<void> _release() async {
    // Das zuletzt Gesendete braucht noch einen Moment.
    if (_open) await Future<void>.delayed(const Duration(milliseconds: 500));
    try {
      await _channel?.close();
      await _connection.close();
      await _connection.dispose();
    } catch (_) {
      // Die Verbindung war schon weg.
    }
  }
}
