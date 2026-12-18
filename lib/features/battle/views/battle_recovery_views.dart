import 'package:flutter/material.dart';

import '../../../settings_scope.dart';
import '../theme/battle_theme.dart';
import '../widgets/battle_controls.dart';
import '../widgets/battle_feedback.dart';
import '../widgets/battle_icons.dart';

/// Export 12. These are snapshot/request presentations, not recovery state machines.
class BattleRequestRecovery extends StatelessWidget {
  const BattleRequestRecovery({super.key, required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => BattleRecoveryCard(
    title: context.s.battleActionError,
    message: message,
    icon: BattleSymbols.error,
    liveRegion: true,
    actions: [
      if (onRetry != null)
        BattleButton(label: context.s.battleRetry, onPressed: onRetry),
    ],
  );
}

class BattleMissingQuestion extends StatelessWidget {
  const BattleMissingQuestion({super.key, this.onRetry});
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => BattleRecoveryCard(
    title: context.s.battleQuestionUnavailable,
    message: context.s.battleQuestionUnavailableHint,
    icon: BattleSymbols.hourglassTop,
    tone: BattleTone.primary,
    actions: [BattleButton(label: context.s.battleRetry, onPressed: onRetry)],
  );
}

/// Only use with an explicit server freshness flag; it does not diagnose transport.
class BattleOpponentRecovery extends StatelessWidget {
  const BattleOpponentRecovery({super.key, this.onRetry});
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => BattleRecoveryCard(
    title: context.s.battleOpponentNotRecent,
    message: context.s.battleOpponentNotRecentHint,
    icon: BattleSymbols.personOff,
    tone: BattleTone.warning,
    actions: [
      if (onRetry != null)
        BattleButton(label: context.s.battleRetry, onPressed: onRetry),
    ],
  );
}
