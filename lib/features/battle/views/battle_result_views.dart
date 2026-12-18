import 'package:flutter/material.dart';

import '../../../settings_scope.dart';
import '../theme/battle_theme.dart';
import '../widgets/battle_controls.dart';
import '../widgets/battle_feedback.dart';
import '../widgets/battle_frame.dart';
import '../widgets/battle_icons.dart';
import '../widgets/battle_players.dart';
import 'battle_recovery_views.dart';

/// Export 11. All totals and outcomes are supplied by the server, never derived
/// from each other or from the last question (which may already be pruned).
class BattleResultView extends StatelessWidget {
  const BattleResultView({
    super.key,
    required this.state,
    required this.pending,
    required this.bookName,
    required this.onReturn,
    required this.onRetry,
    this.error,
  });
  final Map<String, dynamic> state;
  final bool pending;
  final String Function(String) bookName;
  final VoidCallback onReturn, onRetry;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    final status = state['status'];
    final outcome = state['result_outcome'];
    final slot = (state['slot'] as num?)?.toInt();
    final validSlot = slot == 1 || slot == 2;
    final forfeited =
        outcome == 'forfeit_player_1' || outcome == 'forfeit_player_2';
    final bool? won = !validSlot
        ? null
        : outcome == 'player_1' || outcome == 'player_2'
        ? (outcome == 'player_1') == (slot == 1)
        : forfeited
        ? (outcome == 'forfeit_player_1') != (slot == 1)
        : null;
    final draw = outcome == 'draw';
    final expired = status == 'expired';
    final abandoned = outcome == 'abandoned' || status == 'abandoned';
    final terminal = const {
      'completed',
      'forfeited',
      'abandoned',
      'expired',
    }.contains(status);
    final scores = state['scores'] is Map ? state['scores'] as Map : const {};
    int? score(int? player) =>
        player == null ? null : (scores['player$player'] as num?)?.toInt();
    final yours = validSlot ? score(slot) : null;
    final theirs = validSlot ? score(slot == 1 ? 2 : 1) : null;
    final book = state['selected_book_id'];
    final count = (state['question_count'] as num?)?.toInt();
    return BattleFrame(
      key: const ValueKey('battle-match-view'),
      header: Text(s.battleResults, style: BattleText.headlineMd),
      footer: terminal
          ? BattleButton(
              key: const ValueKey('battle-return'),
              label: s.battleBack,
              icon: BattleSymbols.home,
              onPressed: pending ? null : onReturn,
            )
          : null,
      children: [
        if (expired || abandoned || !terminal)
          BattleRecoveryCard(
            title: expired
                ? s.battleExpired
                : abandoned
                ? s.battleAbandoned
                : s.battleResultUnavailable,
            message: expired
                ? s.battleExpiredHint
                : abandoned
                ? s.battleAbandonedHint
                : s.battleResultUnavailableHint,
            icon: expired
                ? BattleSymbols.eventBusy
                : abandoned
                ? BattleSymbols.personOff
                : BattleSymbols.sync,
            tone: BattleTone.warning,
            actions: [
              if (!terminal)
                BattleButton(
                  label: s.battleRetry,
                  onPressed: pending ? null : onRetry,
                ),
            ],
          )
        else
          BattleSurface(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: won == true
                        ? p.accentGoldContainer
                        : p.primaryContainer,
                    border: Border.all(
                      color: won == true ? p.accentGold : p.outline,
                    ),
                  ),
                  child: BattleIcon(
                    draw
                        ? BattleSymbols.handshake
                        : won == true
                        ? BattleSymbols.emojiEvents
                        : BattleSymbols.menuBook,
                    size: 36,
                    color: won == true ? p.accentGold : p.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  draw
                      ? s.battleDraw
                      : won == true
                      ? s.battleWon
                      : won == false
                      ? s.battleLost
                      : s.battleResultUnavailable,
                  style: BattleText.displayMobile.copyWith(color: p.onSurface),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  forfeited
                      ? s.battleForfeitResultHint
                      : s.battleResultEncouragement,
                  style: BattleText.bodyMd.copyWith(color: p.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        if (terminal && !expired) ...[
          BattleSurface(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _ResultPlayer(
                    name: s.battleYou,
                    score: yours,
                    yours: true,
                  ),
                ),
                Flexible(child: BattleBadge(label: s.battleScore)),
                Expanded(
                  child: _ResultPlayer(
                    name: s.battleOpponent,
                    score: theirs,
                    yours: false,
                  ),
                ),
              ],
            ),
          ),
          if (yours == null || theirs == null)
            BattleRecoveryCard(
              title: s.battleScoresUnavailable,
              message: s.battleScoresUnavailableHint,
              icon: BattleSymbols.quiz,
              tone: BattleTone.neutral,
            ),
          BattleSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(s.battleSummary, style: BattleText.titleMd),
                if (book is String) ...[
                  const SizedBox(height: 8),
                  BattleBadge(
                    label: bookName(book),
                    icon: BattleSymbols.menuBook,
                    tone: BattleTone.primary,
                  ),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 24,
                  runSpacing: 12,
                  children: [
                    _ResultMetric(
                      label: s.battleConfiguredQuestions,
                      value: count?.toString() ?? '—',
                    ),
                    _ResultMetric(
                      label: s.battleCorrectAnswers,
                      value: yours?.toString() ?? '—',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (state['opponent_connected'] == false && status == 'forfeited')
          const BattleOpponentRecovery(),
        if (error != null)
          BattleRequestRecovery(
            message: error!,
            onRetry: pending ? null : onRetry,
          ),
      ],
    );
  }
}

class _ResultPlayer extends StatelessWidget {
  const _ResultPlayer({
    required this.name,
    required this.score,
    required this.yours,
  });
  final String name;
  final int? score;
  final bool yours;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      BattleAvatar(label: name, size: 48, solid: yours),
      const SizedBox(height: 4),
      Text(name, style: BattleText.titleMd, textAlign: TextAlign.center),
      Text(
        score?.toString() ?? '—',
        style: BattleText.displayMobile.copyWith(
          color: yours
              ? BattlePalette.of(context).primary
              : BattlePalette.of(context).onSurface,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

class _ResultMetric extends StatelessWidget {
  const _ResultMetric({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: BattleText.labelSm.copyWith(
          color: BattlePalette.of(context).onSurfaceVariant,
        ),
      ),
      Text(value, style: BattleText.titleLg),
    ],
  );
}

/// Export 13. The caller owns confirmation, pending guards and cancellation.
class BattleSurrenderDialog extends StatelessWidget {
  const BattleSurrenderDialog({
    super.key,
    required this.cancelRoom,
    required this.onStay,
    required this.onConfirm,
  });
  final bool cancelRoom;
  final VoidCallback onStay, onConfirm;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    return Dialog(
      backgroundColor: p.surfaceCard,
      insetPadding: const EdgeInsets.all(16),
      constraints: const BoxConstraints(maxWidth: BattleTokens.maxDialogWidth),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: p.outline),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.errorContainer,
                ),
                child: BattleIcon(
                  cancelRoom ? BattleSymbols.cancel : BattleSymbols.flag,
                  color: p.onErrorContainer,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              namesRoute: true,
              child: Text(
                cancelRoom ? s.battleCancelRoomConfirm : s.battleForfeitConfirm,
                textAlign: TextAlign.center,
                style: BattleText.headlineMd,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              cancelRoom ? s.battleCancelRoomHint : s.battleForfeitHint,
              textAlign: TextAlign.center,
              style: BattleText.bodyMd.copyWith(color: p.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            BattleButton(
              key: const ValueKey('battle-stay'),
              label: cancelRoom ? s.battleKeepWaiting : s.battleContinue,
              onPressed: onStay,
              autofocus: true,
            ),
            const SizedBox(height: 8),
            BattleButton(
              key: const ValueKey('battle-confirm-exit'),
              label: cancelRoom ? s.battleCancelRoom : s.battleForfeit,
              variant: BattleButtonVariant.destructive,
              onPressed: onConfirm,
            ),
          ],
        ),
      ),
    );
  }
}
