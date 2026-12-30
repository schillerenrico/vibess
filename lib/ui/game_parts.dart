import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../chess/game.dart';
import 'theme.dart';
import 'vibi.dart';

/// Was Spieler und Zuschauer an einer Partie gleich sehen.

VibiMood gameMood({
  required bool surprised,
  required double? score,
  required bool playersTurn,
}) {
  if (surprised) return VibiMood.surprised;
  return switch (score) {
    null => playersTurn ? VibiMood.idle : VibiMood.thinking,
    1 => VibiMood.happy,
    0 => VibiMood.sad,
    _ => VibiMood.idle,
  };
}

/// Schriftzug am Ende der Partie.
(String, Color) resultOf(double score, Ending ending) =>
    switch ((score, ending)) {
      (1, _) => ('SIEG!', Palette.green),
      (0, Ending.timeout) => ('ZEIT UM!', Palette.red),
      (0, Ending.resigned) => ('AUFGEGEBEN!', Palette.red),
      (0, _) => ('MATT!', Palette.red),
      _ => ('REMIS!', Palette.yellow),
    };

/// Elo, Punkte und Zeit in einem Block.
class StatusBar extends StatelessWidget {
  final int elo;

  /// Änderung durch die Partie, sobald sie zu Ende ist.
  final int? eloChange;

  /// Vorsprung des Spielers in Punkten.
  final int lead;
  final bool limited;
  final ValueListenable<Duration> timeLeft;

  /// Gegen einen Menschen steht dessen Zeit links statt der Elo.
  final ValueListenable<Duration>? otherTime;

  /// Wessen Uhr dann läuft: die des Spielers, die andere oder keine (null).
  /// Die stehende ist abgeblendet.
  final bool? playersClock;

  /// Steht dann vor der Zeit des Spielers.
  final String name;
  const StatusBar({
    super.key,
    required this.elo,
    required this.eloChange,
    required this.lead,
    required this.limited,
    required this.timeLeft,
    this.otherTime,
    this.playersClock,
    this.name = 'DU',
  });

  static const _cool = Color(0xFFA3AEBB);

  @override
  Widget build(BuildContext context) {
    final leadColor = lead < 0 ? Palette.red : Palette.green;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Palette.line, width: 2),
        borderRadius: BorderRadius.circular(21),
      ),
      child: Row(
        children: [
          Expanded(
            child: otherTime != null
                ? _time(otherTime!, 'GEGNER', resting: playersClock == true)
                : _status(
                    null,
                    'ELO $elo',
                    _cool,
                    extra: switch (eloChange) {
                      null => null,
                      0 => ('±0', Palette.muted),
                      final change when change < 0 => (
                        '−${-change}',
                        Palette.red,
                      ),
                      final change => ('+$change', Palette.green),
                    },
                  ),
          ),
          const VerticalDivider(width: 2, thickness: 2, color: Palette.line),
          Expanded(
            child: _status(
              Icon(
                lead < 0
                    ? Icons.arrow_downward_rounded
                    : Icons.arrow_upward_rounded,
                size: 19,
                color: leadColor,
              ),
              lead.abs() == 1 ? '1 PUNKT' : '${lead.abs()} PUNKTE',
              leadColor,
            ),
          ),
          const VerticalDivider(width: 2, thickness: 2, color: Palette.line),
          Expanded(
            child: _time(
              timeLeft,
              otherTime == null ? null : name,
              resting: playersClock == false,
            ),
          ),
        ],
      ),
    );
  }

  Widget _time(
    ValueListenable<Duration> time,
    String? name, {
    required bool resting,
  }) => AnimatedOpacity(
    opacity: resting ? 0.35 : 1,
    duration: const Duration(milliseconds: 200),
    child: ValueListenableBuilder(
      valueListenable: time,
      builder: (context, left, _) {
        // Aufrunden, damit 0:00 erst bei abgelaufener Zeit erscheint.
        final seconds = (left.inMilliseconds / 1000).ceil();
        final color = limited && seconds <= 20 ? Palette.red : _cool;
        final text = !limited
            ? '∞'
            : '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
        return _status(
          name != null
              ? null
              : CustomPaint(
                  size: const Size.square(17),
                  painter: _DialPainter(seconds, color),
                ),
          name == null ? text : '$name $text',
          color,
        );
      },
    ),
  );

  Widget _status(
    Widget? icon,
    String text,
    Color color, {
    (String, Color)? extra,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        children: [
          if (icon != null) ...[icon, const SizedBox(width: 6)],
          Text(text, style: textStyle(14, weight: 800, color: color)),
          if (extra != null) ...[
            const SizedBox(width: 6),
            Text(extra.$1, style: textStyle(14, weight: 800, color: extra.$2)),
          ],
        ],
      ),
    ),
  );
}

/// Kleine Uhr mit Sekundenzeiger.
class _DialPainter extends CustomPainter {
  final int seconds;
  final Color color;
  const _DialPainter(this.seconds, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), radius = size.width / 2;
    canvas.drawCircle(center, radius, Paint()..color = color);
    final hand = Offset.fromDirection(
      -math.pi / 2 - seconds % 60 / 60 * 2 * math.pi,
      radius * 0.62,
    );
    canvas.drawLine(
      center,
      center + hand,
      Paint()
        ..color = Palette.background
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.seconds != seconds || old.color != color;
}
