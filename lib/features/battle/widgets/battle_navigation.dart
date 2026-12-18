import 'package:flutter/material.dart';

import '../../../settings_scope.dart';
import '../theme/battle_theme.dart';
import 'battle_icons.dart';

/// Battle Home's scoped version of the same three HomeShell destinations.
class BattleNavigation extends StatelessWidget {
  const BattleNavigation({super.key, required this.onDestinationSelected});
  final ValueChanged<int> onDestinationSelected;

  static double clearanceOf(BuildContext context) =>
      38 + MediaQuery.textScalerOf(context).scale(32) + 28;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    final s = context.s;
    final labels = [s.navBooks, s.navLeaderboard, s.navBattle];
    const icons = [
      BattleSymbols.menuBook,
      BattleSymbols.emojiEvents,
      BattleSymbols.sportsEsports,
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: BattleTokens.maxContentWidth),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          boxShadow: BattleTokens.shadowMd,
        ),
        child: Material(
          color: p.surfaceCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: p.outline),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: Semantics(
                        key: ValueKey('floating-nav-item-$i'),
                        button: true,
                        selected: i == 2,
                        label: s.navTabSemantics(labels[i], i + 1, 3),
                        onTap: () => onDestinationSelected(i),
                        child: ExcludeSemantics(
                          child: Material(
                            color: i == 2
                                ? p.primaryContainer
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              onTap: () => onDestinationSelected(i),
                              borderRadius: BorderRadius.circular(16),
                              focusColor: p.accentGold.withValues(alpha: .35),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      BattleIcon(
                                        icons[i],
                                        filled: i == 2,
                                        color: i == 2
                                            ? p.onPrimaryContainer
                                            : p.onSurfaceVariant,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        labels[i],
                                        textAlign: TextAlign.center,
                                        style: BattleText.labelSm.copyWith(
                                          color: i == 2
                                              ? p.onPrimaryContainer
                                              : p.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
