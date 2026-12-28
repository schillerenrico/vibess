import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// [wrong] begleitet Remis, Niederlage und in der Analyse Fehler, [correct] dort
/// gute Züge.
enum Sound { move, capture, check, promotion, win, wrong, correct }

/// Klänge der Partie. Ohne [load] bleibt alles stumm, etwa in Tests.
class Sounds {
  /// Ist der Ton gerade eingeschaltet?
  final bool Function() isOn;
  Sounds({required this.isOn});

  final _players = <Sound, AudioPlayer>{};

  Future<void> load() async {
    // Musik aus anderen Apps läuft weiter.
    await AudioPlayer.global.setAudioContext(
      AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
    );
    for (final sound in Sound.values) {
      final player = AudioPlayer();
      await player.setPlayerMode(PlayerMode.lowLatency);
      await player.setReleaseMode(ReleaseMode.stop);
      await player.setSource(AssetSource('sounds/${sound.name}.wav'));
      _players[sound] = player;
    }
  }

  /// Klang eines Zuges, das Besonderste zuerst.
  void playMove({
    bool capture = false,
    bool check = false,
    bool promotion = false,
  }) => play(
    promotion
        ? Sound.promotion
        : check
        ? Sound.check
        : capture
        ? Sound.capture
        : Sound.move,
  );

  void play(Sound sound) {
    if (isOn()) start(sound);
  }

  @protected
  void start(Sound sound) => unawaited(_play(sound));

  Future<void> _play(Sound sound) async {
    final player = _players[sound];
    if (player == null) return;
    try {
      await player.stop();
      await player.resume();
    } catch (_) {
      // Ohne Tonausgabe geht die Partie stumm weiter.
    }
  }
}
