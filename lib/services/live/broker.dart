import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'network.dart';

/// Draht zum öffentlichen PeerJS-Vermittler. Über ihn tauschen zwei Geräte nur
/// aus, wie sie sich direkt erreichen; die Partie selbst läuft nie darüber.
class Broker {
  static const _server = '0.peerjs.com';
  static const _timeout = Duration(seconds: 10);

  final WebSocket _socket;
  final _opened = Completer<void>();
  late final Timer _heartbeat;
  bool _closed = false;

  final void Function(String type, String from, Map<dynamic, dynamic> payload)
  onMessage;

  /// Die Verbindung ist ohne [close] abgebrochen.
  final void Function() onClosed;

  Broker._(this._socket, this.onMessage, this.onClosed) {
    _heartbeat = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _socket.add('{"type":"HEARTBEAT"}'),
    );
    _socket.listen(_receive, onError: (_) {}, onDone: _done);
  }

  static String randomId() {
    final random = Random.secure();
    return [for (var i = 0; i < 20; i++) random.nextInt(36).toRadixString(36)]
        .join();
  }

  /// Meldet sich als [id] an. Mit demselben [token] geht das nach einem
  /// Abbruch erneut.
  static Future<Broker> connect(
    String id,
    String token, {
    required void Function(
      String type,
      String from,
      Map<dynamic, dynamic> payload,
    )
    onMessage,
    required void Function() onClosed,
  }) async {
    final uri = Uri(
      scheme: 'wss',
      host: _server,
      path: '/peerjs',
      queryParameters: {
        'key': 'peerjs',
        'id': id,
        'token': token,
        'version': '1.5.4',
      },
    );
    final Broker broker;
    try {
      final connecting = WebSocket.connect('$uri');
      final socket = await connecting.timeout(
        _timeout,
        onTimeout: () {
          // Kommt die Verbindung doch noch, braucht sie keiner mehr.
          connecting.then((late) => late.close(), onError: (_) {});
          throw LiveError.unreachable;
        },
      );
      broker = Broker._(socket, onMessage, onClosed);
    } on LiveError {
      rethrow;
    } on Exception {
      throw LiveError.unreachable;
    }
    try {
      await broker._opened.future.timeout(
        _timeout,
        onTimeout: () => throw LiveError.unreachable,
      );
    } catch (_) {
      broker.close();
      rethrow;
    }
    return broker;
  }

  void _receive(Object? data) {
    if (data is! String) return;
    final Object? message;
    try {
      message = jsonDecode(data);
    } on FormatException {
      return;
    }
    if (message is! Map) return;
    switch (message['type']) {
      case 'OPEN':
        if (!_opened.isCompleted) _opened.complete();
      case 'ID-TAKEN':
        if (!_opened.isCompleted) _opened.completeError(CodeTaken());
      case 'ERROR' || 'INVALID-KEY':
        if (!_opened.isCompleted) _opened.completeError(LiveError.unreachable);
      case final String type:
        final from = message['src'], payload = message['payload'];
        if (from is! String) return;
        onMessage(type, from, payload is Map ? payload : const {});
    }
  }

  void _done() {
    _heartbeat.cancel();
    if (_closed) return;
    if (_opened.isCompleted) {
      onClosed();
    } else {
      _opened.completeError(LiveError.unreachable);
    }
  }

  /// Der Vermittler nimmt nur Nachrichten im Format von PeerJS an und trennt
  /// sonst die Verbindung.
  void send(String type, String to, Map<String, Object?> payload) {
    if (_closed || _socket.readyState != WebSocket.open) return;
    _socket.add(
      jsonEncode({
        'type': type,
        'dst': to,
        'payload': {'type': 'data', 'connectionId': 'dc_partie', ...payload},
      }),
    );
  }

  void close() {
    _closed = true;
    _heartbeat.cancel();
    _socket.close();
  }
}
