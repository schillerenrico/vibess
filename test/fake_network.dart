import 'package:flutter/foundation.dart';
import 'package:vibess/services/live/network.dart';

class FakeLink implements Link {
  late FakeLink other;
  bool closed = false;
  final _unread = <String>[];
  void Function(String text)? _onMessage;

  @override
  VoidCallback? onClosed;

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

  @override
  void send(String text) {
    if (closed || other.closed) return;
    final listener = other._onMessage;
    listener == null ? other._unread.add(text) : listener(text);
  }

  @override
  void close() {
    if (closed) return;
    closed = true;
    if (!other.closed) {
      other.closed = true;
      other.onClosed?.call();
    }
  }
}

class _FakeDoor implements Door {
  final LiveError? Function() admits;
  final void Function(Link link) onLink;
  final VoidCallback onClose;
  _FakeDoor(this.admits, this.onLink, this.onClose);

  @override
  void close() => onClose();
}

/// Verbindet alle Beteiligten im selben Test.
class FakeNetwork implements LiveNetwork {
  final _doors = <(Room, String), _FakeDoor>{};

  /// So viele Codes sind zuerst schon vergeben.
  int taken = 0;

  @override
  final ValueNotifier<bool> online = ValueNotifier(true);

  @override
  Future<Door> open(
    Room room,
    String code, {
    required LiveError? Function() admits,
    required void Function(Link link) onLink,
  }) async {
    if (!online.value) throw LiveError.unreachable;
    final key = (room, code);
    if (taken-- > 0 || _doors.containsKey(key)) throw CodeTaken();
    return _doors[key] = _FakeDoor(admits, onLink, () => _doors.remove(key));
  }

  @override
  Future<Link> join(Room room, String code) async {
    final door = _doors[(room, code)];
    if (door == null) throw LiveError.invalidCode;
    if (door.admits() case final refusal?) throw refusal;
    final own = FakeLink(), far = FakeLink();
    own.other = far;
    far.other = own;
    door.onLink(far);
    return own;
  }
}
