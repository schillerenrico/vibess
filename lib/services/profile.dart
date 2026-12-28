import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chess/opponent.dart';
import '../chess/position.dart';

/// Wertung und Einstellungen des Spielers, auf dem Gerät gespeichert.
class Profile extends ChangeNotifier {
  static const startElo = 100;

  /// Auswählbare Bedenkzeiten in Minuten, 0 heißt ohne Limit.
  static const minuteChoices = [0, 1, 2, 3, 5, 10, 15, 20, 30, 45, 60, 90];

  final SharedPreferences _store;

  int elo;
  int games;
  int wins;
  bool autoElo;
  int chosenElo;
  bool soundOn;

  /// Vibi ist in Partie und Analyse nicht zu sehen und sagt nichts.
  bool vibiMuted;

  /// Bedenkzeit des Spielers, wenn er Weiß oder Schwarz hat.
  final List<int> minutes;

  Profile(this._store)
    : elo = _store.getInt('elo') ?? startElo,
      games = _store.getInt('games') ?? 0,
      wins = _store.getInt('wins') ?? 0,
      autoElo = _store.getBool('autoElo') ?? true,
      chosenElo = _store.getInt('chosenElo') ?? 400,
      soundOn = _store.getBool('soundOn') ?? true,
      vibiMuted = _store.getBool('vibiMuted') ?? false,
      minutes = [
        _store.getInt('minutesWhite') ?? 10,
        _store.getInt('minutesBlack') ?? 10,
      ];

  static Future<Profile> load() async {
    final store = await SharedPreferences.getInstance();
    // Bis Version 1.1 begann die Wertung bei 800; sie startet einmalig neu.
    if (store.getInt('ratingVersion') != 2) {
      await store.remove('elo');
      await store.remove('games');
      await store.setInt('ratingVersion', 2);
    }
    // Bis Version 1.4 wurden Siege nicht gezählt. Gegen einen gleich starken
    // Gegner bringt jeder 20 Punkte, daraus ergibt sich die Zahl.
    if (!store.containsKey('wins')) {
      final gained = (store.getInt('elo') ?? startElo) - startElo;
      await store.setInt(
        'wins',
        min((gained / 20).ceil(), store.getInt('games') ?? 0),
      );
    }
    return Profile(store);
  }

  int get opponentElo => autoElo ? elo.clamp(minElo, maxElo) : chosenElo;

  void setAutoElo(bool value) {
    autoElo = value;
    _store.setBool('autoElo', value);
    notifyListeners();
  }

  void setChosenElo(int value) {
    chosenElo = value;
    _store.setInt('chosenElo', value);
    notifyListeners();
  }

  void setSoundOn(bool value) {
    soundOn = value;
    _store.setBool('soundOn', value);
    notifyListeners();
  }

  void setVibiMuted(bool value) {
    vibiMuted = value;
    _store.setBool('vibiMuted', value);
    notifyListeners();
  }

  void setMinutes(int color, int value) {
    minutes[color] = value;
    _store.setInt(color == white ? 'minutesWhite' : 'minutesBlack', value);
    notifyListeners();
  }

  /// Verrechnet eine Partie und gibt die Änderung der Elo zurück.
  int recordGame({required int opponent, required double score}) {
    final before = elo;
    elo = max(startElo, elo + eloChange(elo, opponent, score, games));
    games++;
    if (score == 1) wins++;
    _store.setInt('elo', elo);
    _store.setInt('games', games);
    _store.setInt('wins', wins);
    notifyListeners();
    return elo - before;
  }
}

/// Übliche Elo-Formel; die ersten 30 Partien zählen wie bei der FIDE doppelt.
int eloChange(int own, int opponent, double score, int gamesPlayed) {
  final expected = 1 / (1 + pow(10, (opponent - own) / 400));
  return ((gamesPlayed < 30 ? 40 : 20) * (score - expected)).round();
}
