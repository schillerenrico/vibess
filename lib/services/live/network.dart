import 'package:flutter/foundation.dart';

/// Warum Zuschauen nicht klappt oder zu Ende ist.
enum LiveError implements Exception {
  offline('Kein Internet.'),
  unreachable('Der Vermittlungsdienst antwortet nicht. Versuch es später.'),
  invalidCode('Ungültiger Code'),
  full('Hier schauen schon zu viele zu.'),
  failed('Es kam keine direkte Verbindung zustande.'),
  version('Ihr braucht beide dieselbe, neueste Version von Vibess.'),
  ended('Die Übertragung wurde beendet.'),
  lost('Die Verbindung zur Partie ist abgebrochen.');

  final String text;
  const LiveError(this.text);
}

/// Wozu sich zwei Geräte verbinden. Derselbe Code meint je etwas anderes.
enum Room { watch, play }

/// Der Code ist gerade anderswo in Gebrauch.
class CodeTaken implements Exception {}

/// Verbindung zu genau einem anderen Gerät.
abstract class Link {
  /// Was vorher ankam, wird beim Setzen nachgereicht.
  void Function(String text)? onMessage;
  VoidCallback? onClosed;

  void send(String text);

  /// Schließt, nachdem alles Gesendete angekommen sein sollte.
  void close();
}

/// Unter einem Code erreichbar, bis [close] gerufen wird.
abstract class Door {
  void close();
}

/// Wie sich zwei Geräte per Code finden.
abstract class LiveNetwork {
  ValueListenable<bool> get online;

  /// Wirft [CodeTaken] oder [LiveError]. Wen [admits] ablehnt, der erfährt nur,
  /// dass der Code ungültig sei.
  Future<Door> open(
    Room room,
    String code, {
    required LiveError? Function() admits,
    required void Function(Link link) onLink,
  });

  /// Wirft [LiveError].
  Future<Link> join(Room room, String code);
}
