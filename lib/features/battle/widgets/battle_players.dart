import 'package:flutter/material.dart';

import '../theme/battle_theme.dart';
import 'battle_controls.dart';
import 'battle_frame.dart';
import 'battle_icons.dart';

class BattleAvatar extends StatelessWidget {
  const BattleAvatar({
    super.key,
    required this.label,
    this.initials,
    this.size = 36,
    this.solid = false,
  });
  final String label;
  final String? initials;
  final double size;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return Semantics(
      label: label,
      image: true,
      child: ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: solid ? p.primary : p.primaryContainer,
          ),
          child: initials == null || initials!.isEmpty
              ? BattleIcon(
                  BattleSymbols.person,
                  color: solid ? p.onPrimary : p.onPrimaryContainer,
                  size: size * .55,
                )
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    initials!,
                    style: BattleText.labelMd.copyWith(
                      color: solid ? p.onPrimary : p.onPrimaryContainer,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class BattlePlayerCard extends StatelessWidget {
  const BattlePlayerCard({
    super.key,
    required this.name,
    this.initials,
    this.detail,
    this.artwork,
    this.status,
    this.highlighted = false,
  });
  final String name;
  final String? initials;
  final String? detail;
  final Widget? artwork;
  final Widget? status;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return BattleSurface(
      color: highlighted ? p.primaryContainer : p.surfaceCard,
      border: BorderSide(
        color: highlighted ? p.primary : p.outline,
        width: highlighted ? 2 : 1,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BattleAvatar(
            label: name,
            initials: initials,
            size: 44,
            solid: highlighted,
          ),
          const SizedBox(height: 4),
          Text(
            name,
            style: BattleText.titleMd.copyWith(color: p.onSurface),
            textAlign: TextAlign.center,
          ),
          if (artwork != null) ...[const SizedBox(height: 8), artwork!],
          if (detail != null) ...[
            const SizedBox(height: 4),
            Text(
              detail!,
              style: BattleText.labelSm.copyWith(
                color: highlighted ? p.onPrimaryContainer : p.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
          if (status != null) ...[const SizedBox(height: 4), status!],
        ],
      ),
    );
  }
}

/// Scores must be already revealed totals from the caller. Null displays an
/// unknown total, never a fabricated zero. This component does no score math.
class BattleScoreboard extends StatelessWidget {
  const BattleScoreboard({
    super.key,
    required this.yourName,
    required this.opponentName,
    required this.centerLabel,
    this.yourInitials,
    this.opponentInitials,
    this.yourRevealedScore,
    this.opponentRevealedScore,
  });
  final String yourName;
  final String opponentName;
  final String centerLabel;
  final String? yourInitials;
  final String? opponentInitials;
  final int? yourRevealedScore;
  final int? opponentRevealedScore;

  Widget _player(BuildContext context, {required bool yours}) {
    final p = BattlePalette.of(context);
    final name = yours ? yourName : opponentName;
    final score = yours ? yourRevealedScore : opponentRevealedScore;
    final text = Expanded(
      child: Column(
        crossAxisAlignment: yours
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            name,
            style: BattleText.labelSm.copyWith(color: p.onSurfaceVariant),
            textAlign: yours ? TextAlign.start : TextAlign.end,
          ),
          Text(
            score?.toString() ?? '—',
            style: BattleText.titleLg.copyWith(
              color: yours ? p.primary : p.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    final avatar = BattleAvatar(
      label: name,
      initials: yours ? yourInitials : opponentInitials,
      solid: yours,
    );
    return Row(
      children: yours
          ? [avatar, const SizedBox(width: 8), text]
          : [text, const SizedBox(width: 8), avatar],
    );
  }

  @override
  Widget build(BuildContext context) => BattleSurface(
    radius: 20,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final badge = BattleBadge(label: centerLabel);
        if (constraints.maxWidth < 280 ||
            MediaQuery.textScalerOf(context).scale(14) > 20) {
          return Column(
            children: [
              _player(context, yours: true),
              const SizedBox(height: 8),
              badge,
              const SizedBox(height: 8),
              _player(context, yours: false),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: _player(context, yours: true)),
            const SizedBox(width: 8),
            Flexible(child: badge),
            const SizedBox(width: 8),
            Expanded(child: _player(context, yours: false)),
          ],
        );
      },
    ),
  );
}

class BattleStatCard extends StatelessWidget {
  const BattleStatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.tone = BattleTone.primary,
  });
  final String label;
  final String value;
  final IconData icon;
  final BattleTone tone;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return BattleSurface(
      radius: 16,
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.container(tone),
            ),
            child: BattleIcon(
              icon,
              size: 20,
              filled: true,
              color: p.foreground(tone),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: BattleText.headlineLg.copyWith(
              color: p.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: BattleText.labelSm.copyWith(color: p.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
