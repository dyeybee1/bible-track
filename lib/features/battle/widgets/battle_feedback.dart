import 'package:flutter/material.dart';

import '../theme/battle_theme.dart';
import 'battle_frame.dart';
import 'battle_icons.dart';

/// Explicit messages from the caller, never an inferred network/game outcome.
class BattleStatusCard extends StatelessWidget {
  const BattleStatusCard({
    super.key,
    required this.title,
    this.message,
    required this.icon,
    this.tone = BattleTone.primary,
    this.liveRegion = false,
    this.actions = const [],
  });
  final String title;
  final String? message;
  final IconData icon;
  final BattleTone tone;
  final bool liveRegion;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return Semantics(
      container: true,
      liveRegion: liveRegion,
      child: BattleSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.container(tone),
                  ),
                  child: BattleIcon(icon, color: p.foreground(tone)),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: BattleText.titleMd.copyWith(color: p.onSurface),
                      ),
                      if (message != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          message!,
                          style: BattleText.bodyMd.copyWith(
                            color: p.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            for (final action in actions) ...[
              const SizedBox(height: 8),
              action,
            ],
          ],
        ),
      ),
    );
  }
}

/// Shared in-flow banner for feedback, errors and connection status.
/// Success/correctness is a supplied tone, not calculated from an answer.
class BattleBanner extends StatelessWidget {
  const BattleBanner({
    super.key,
    required this.message,
    required this.icon,
    this.title,
    this.tone = BattleTone.neutral,
    this.liveRegion = false,
  });
  final String message;
  final String? title;
  final IconData icon;
  final BattleTone tone;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return Semantics(
      container: true,
      liveRegion: liveRegion,
      child: BattleSurface(
        color: p.container(tone),
        shadow: false,
        radius: title == null ? 16 : 24,
        padding: EdgeInsets.all(title == null ? 8 : 16),
        border: BorderSide(
          color: tone == BattleTone.neutral
              ? p.outline
              : p
                    .accent(tone)
                    .withValues(alpha: tone == BattleTone.warning ? .4 : .3),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BattleIcon(
              icon,
              size: title == null ? 20 : 28,
              color: p.foreground(tone),
              filled: title != null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null)
                    Text(
                      title!,
                      style: BattleText.headlineMd.copyWith(
                        color: p.foreground(tone),
                      ),
                    ),
                  Text(
                    message,
                    style: BattleText.bodyMd.copyWith(
                      color: p.foreground(tone),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centered recovery/result surface from references 11–12. Actions and all
/// copy come from the owner; no recovery operation or outcome is invented.
class BattleRecoveryCard extends StatelessWidget {
  const BattleRecoveryCard({
    super.key,
    required this.title,
    required this.message,
    required this.icon,
    this.tone = BattleTone.error,
    this.actions = const [],
    this.liveRegion = false,
  });
  final String title;
  final String message;
  final IconData icon;
  final BattleTone tone;
  final List<Widget> actions;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return Semantics(
      container: true,
      liveRegion: liveRegion,
      child: BattleSurface(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.container(tone),
              ),
              child: BattleIcon(icon, size: 32, color: p.foreground(tone)),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: BattleText.headlineMd.copyWith(color: p.onSurface),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              message,
              style: BattleText.bodyMd.copyWith(color: p.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            if (actions.isNotEmpty) const SizedBox(height: 20),
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              actions[i],
            ],
          ],
        ),
      ),
    );
  }
}
