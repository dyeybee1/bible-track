import 'package:flutter/material.dart';

import '../../../data/books_data.dart';
import '../../../models/book.dart';
import '../../../settings_scope.dart';
import '../theme/battle_theme.dart';
import '../widgets/battle_artwork.dart';
import '../widgets/battle_controls.dart';
import '../widgets/battle_feedback.dart';
import '../widgets/battle_frame.dart';
import '../widgets/battle_icons.dart';
import '../widgets/battle_players.dart';
import 'battle_recovery_views.dart';

/// Screens 05–07: presentation and local filtering only. All phase changes,
/// submissions, deadlines and accepted choices remain owned by BattleScreen.
class BattleBookView extends StatefulWidget {
  const BattleBookView({
    super.key,
    required this.eligibleIds,
    required this.selectedId,
    required this.random,
    required this.confirmed,
    required this.opponentConfirmed,
    required this.pending,
    required this.onSelect,
    required this.onConfirm,
    required this.onForfeit,
    required this.onRetry,
    this.error,
  });
  final List<String> eligibleIds;
  final String? selectedId, error;
  final bool random, confirmed, opponentConfirmed, pending;
  final void Function(String? id, bool random) onSelect;
  final VoidCallback onConfirm, onForfeit, onRetry;

  @override
  State<BattleBookView> createState() => _BattleBookViewState();
}

class _BattleBookViewState extends State<BattleBookView> {
  String _query = '';
  Testament? _testament;

  Book? _book(String id) {
    for (final book in allBooks) {
      if (book.id == id) return book;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    final disabled = widget.pending || widget.confirmed;
    final selected = widget.random || widget.selectedId != null;
    final selectedName = widget.random
        ? s.battleRandomBook
        : _book(widget.selectedId ?? '')?.nameFor(s.lang) ?? widget.selectedId;
    final ids = widget.eligibleIds.where((id) {
      final book = _book(id);
      final matchesText = [id, book?.nameEn, book?.nameFil]
          .whereType<String>()
          .any(
            (name) => name.toLowerCase().contains(_query.trim().toLowerCase()),
          );
      return matchesText &&
          (_testament == null || book?.testament == _testament);
    }).toList();
    BattleSelectionState selection(bool isSelected) => !isSelected
        ? BattleSelectionState.available
        : widget.confirmed
        ? BattleSelectionState.confirmed
        : widget.pending
        ? BattleSelectionState.pending
        : BattleSelectionState.draft;
    return BattleFrame(
      persistentFooter: true,
      header: _GameplayHeader(
        title: s.battleChooseBook,
        subtitle: s.battleBookRule,
        pending: widget.pending,
        onForfeit: widget.onForfeit,
      ),
      footer: BattleButton(
        key: const ValueKey('battle-confirm-book'),
        label: widget.confirmed ? s.battleBookConfirmed : s.battleSubmitBook,
        pending: widget.pending,
        pendingLabel: s.battleConfirmingBook,
        icon: widget.confirmed ? BattleSymbols.lock : BattleSymbols.check,
        onPressed: disabled || !selected || widget.eligibleIds.isEmpty
            ? null
            : widget.onConfirm,
      ),
      children: [
        TextField(
          key: const ValueKey('battle-book-search'),
          onChanged: (value) => setState(() => _query = value),
          decoration: InputDecoration(
            hintText: s.battleSearchBooks,
            prefixIcon: const BattleIcon(BattleSymbols.search),
            filled: true,
            fillColor: p.surfaceCard,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final filter in <(Testament?, String)>[
              (null, s.scopeAll),
              (Testament.ot, s.scopeOldTestament),
              (Testament.nt, s.scopeNewTestament),
            ])
              ChoiceChip(
                label: Text(filter.$2),
                selected: _testament == filter.$1,
                onSelected: (_) => setState(() => _testament = filter.$1),
                selectedColor: p.primaryContainer,
                backgroundColor: p.surfaceCard,
                labelStyle: BattleText.labelMd.copyWith(color: p.onSurface),
                materialTapTargetSize: MaterialTapTargetSize.padded,
              ),
          ],
        ),
        BattleSelectionTile(
          key: const ValueKey('battle-book-choice'),
          title: s.battleRandomBook,
          subtitle: s.battleRandomHint,
          leading: BattleIcon(
            BattleSymbols.shuffle,
            color: p.onAccentGoldContainer,
          ),
          state: selection(widget.random),
          tone: BattleTone.gold,
          onPressed: disabled || widget.eligibleIds.isEmpty
              ? null
              : () => widget.onSelect(null, true),
        ),
        if (widget.eligibleIds.isEmpty)
          BattleStatusCard(title: s.battleLoading, icon: BattleSymbols.sync)
        else if (ids.isEmpty)
          BattleStatusCard(
            title: s.battleNoBooksFound,
            icon: BattleSymbols.search,
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns =
                  constraints.maxWidth >= 340 &&
                      MediaQuery.textScalerOf(context).scale(14) <= 20
                  ? 2
                  : 1;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in ids)
                    SizedBox(
                      width:
                          (constraints.maxWidth - 8 * (columns - 1)) / columns,
                      child: BattleSelectionTile(
                        key: ValueKey('battle-book-$id'),
                        title: _book(id)?.nameFor(s.lang) ?? id,
                        subtitle: switch (_book(id)?.testament) {
                          Testament.ot => s.scopeOldTestament,
                          Testament.nt => s.scopeNewTestament,
                          null => null,
                        },
                        state: selection(
                          !widget.random && widget.selectedId == id,
                        ),
                        onPressed: disabled
                            ? null
                            : () => widget.onSelect(id, false),
                      ),
                    ),
                ],
              );
            },
          ),
        BattleBanner(
          icon: widget.confirmed ? BattleSymbols.lock : BattleSymbols.menuBook,
          message: widget.confirmed
              ? widget.opponentConfirmed
                    ? s.battleOpponentConfirmed
                    : s.battleWaitingOpponent
              : selectedName == null
              ? s.battleSelectBookHint
              : s.battleDraftChoice(selectedName),
          liveRegion: true,
        ),
        _OperationError(error: widget.error, onRetry: widget.onRetry),
      ],
    );
  }
}

class BattleRpsView extends StatefulWidget {
  const BattleRpsView({
    super.key,
    required this.secondsLeft,
    required this.submitted,
    required this.opponentSubmitted,
    required this.pending,
    required this.onMove,
    required this.onForfeit,
    required this.onRetry,
    this.error,
  });
  final int secondsLeft;
  final bool submitted, opponentSubmitted, pending;
  final String? error;
  final ValueChanged<String> onMove;
  final VoidCallback onForfeit, onRetry;

  @override
  State<BattleRpsView> createState() => _BattleRpsViewState();
}

class _BattleRpsViewState extends State<BattleRpsView> {
  String? _requested;

  @override
  void didUpdateWidget(covariant BattleRpsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.pending && !widget.submitted) _requested = null;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    return BattleFrame(
      header: _GameplayHeader(
        title: s.battleRpsTitle,
        subtitle: s.battleRpsPrompt,
        pending: widget.pending,
        onForfeit: widget.onForfeit,
        countdown: BattleCountdown(
          remaining: Duration(seconds: widget.secondsLeft),
          total: const Duration(seconds: 15),
          text: '${widget.secondsLeft}s',
          semanticLabel: s.battleSecondsRemaining(widget.secondsLeft),
          style: BattleCountdownStyle.circular,
        ),
      ),
      footer: Text(
        s.battleBookRule,
        style: BattleText.bodyMd.copyWith(color: p.onSurfaceVariant),
        textAlign: TextAlign.center,
      ),
      children: [
        for (final move in <(String, String, String, BattleHand)>[
          ('rock', s.battleRock, s.battleBeatsScissors, BattleHand.rock),
          ('paper', s.battlePaper, s.battleBeatsRock, BattleHand.paper),
          (
            'scissors',
            s.battleScissors,
            s.battleBeatsPaper,
            BattleHand.scissors,
          ),
        ])
          BattleSelectionTile(
            key: ValueKey('battle-rps-${move.$1}'),
            title: move.$2,
            subtitle: move.$3,
            titleStyle: BattleText.headlineMd,
            subtitleStyle: BattleText.bodyMd,
            minimumHeight: 96,
            radius: 24,
            padding: const EdgeInsets.all(16),
            shadow: true,
            leading: Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: BattleHandIllustration(hand: move.$4),
            ),
            state: _requested != move.$1
                ? BattleSelectionState.available
                : widget.submitted
                ? BattleSelectionState.confirmed
                : BattleSelectionState.pending,
            onPressed: widget.pending || widget.submitted
                ? null
                : () {
                    setState(() => _requested = move.$1);
                    widget.onMove(move.$1);
                  },
          ),
        if (widget.pending || widget.submitted)
          BattleBanner(
            icon: widget.pending ? BattleSymbols.sync : BattleSymbols.lock,
            message: widget.pending
                ? s.battleSendingMove
                : s.battleWaitingOpponent,
            liveRegion: true,
          ),
        if (widget.opponentSubmitted)
          BattleBadge(
            label: s.battleOpponentSubmitted,
            icon: BattleSymbols.checkCircle,
          ),
        _OperationError(error: widget.error, onRetry: widget.onRetry),
      ],
    );
  }
}

class BattleRpsRevealView extends StatelessWidget {
  const BattleRpsRevealView({
    super.key,
    required this.state,
    required this.secondsLeft,
    required this.pending,
    required this.bookName,
    required this.onForfeit,
    required this.onRetry,
    this.error,
  });
  final Map<String, dynamic> state;
  final int secondsLeft;
  final bool pending;
  final String Function(String) bookName;
  final String? error;
  final VoidCallback onForfeit, onRetry;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    final draw = state['rps_result'] == 'draw';
    final winner = (state['rps_winner_slot'] as num?)?.toInt();
    final mine = (state['slot'] as num?)?.toInt();
    final known = winner != null && mine != null;
    final yourWinner = known && winner == mine;
    final bookId = state['selected_book_id'];
    String choiceBook(bool yours) {
      final book = state[yours ? 'my_book_id' : 'opponent_book_id'];
      if (book is String) return bookName(book);
      return state[yours ? 'my_random' : 'opponent_random'] == true
          ? s.battleRandomBook
          : '—';
    }

    Widget player(bool yours) {
      final raw = state[yours ? 'my_rps_choice' : 'opponent_rps_choice'];
      final hand = switch (raw) {
        'rock' => BattleHand.rock,
        'paper' => BattleHand.paper,
        'scissors' => BattleHand.scissors,
        _ => null,
      };
      final move = switch (raw) {
        'rock' => s.battleRock,
        'paper' => s.battlePaper,
        'scissors' => s.battleScissors,
        _ => '—',
      };
      return BattlePlayerCard(
        name: yours ? s.battleYou : s.battleOpponent,
        detail: '$move · ${choiceBook(yours)}',
        highlighted: !draw && known && (yours ? yourWinner : !yourWinner),
        artwork: hand == null
            ? null
            : BattleHandIllustration(hand: hand, size: 80),
      );
    }

    return BattleFrame(
      key: const ValueKey('battle-rps-reveal'),
      header: _GameplayHeader(
        title: s.battleRpsRevealing,
        pending: pending,
        onForfeit: onForfeit,
      ),
      footer: Center(
        child: BattleCountdown(
          remaining: Duration(seconds: secondsLeft),
          total: const Duration(seconds: 4),
          text:
              '${draw ? s.battleNextRound : s.battleQuestionsSoon}: ${secondsLeft}s',
          semanticLabel: s.battleSecondsRemaining(secondsLeft),
        ),
      ),
      children: [
        BattleBanner(
          message: draw
              ? s.battleRpsDraw
              : known
              ? '${s.battleRpsWinner}: ${yourWinner ? s.battleYou : s.battleOpponent}'
              : s.battleRpsRevealing,
          icon: draw ? BattleSymbols.replay : BattleSymbols.emojiEvents,
          tone: draw
              ? BattleTone.gold
              : yourWinner
              ? BattleTone.success
              : BattleTone.warning,
          liveRegion: true,
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 320 ||
                MediaQuery.textScalerOf(context).scale(14) > 20) {
              return Column(
                children: [
                  player(true),
                  const SizedBox(height: 12),
                  player(false),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: player(true)),
                const SizedBox(width: 12),
                Expanded(child: player(false)),
              ],
            );
          },
        ),
        if (!draw && bookId is String)
          BattleSurface(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                BattleIcon(BattleSymbols.menuBook, color: p.primary, size: 32),
                const SizedBox(height: 8),
                Text(
                  s.battleQuestionSource,
                  style: BattleText.labelMd.copyWith(color: p.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Text(
                  bookName(bookId),
                  key: const ValueKey('battle-rps-winning-book'),
                  style: BattleText.displayMobile.copyWith(color: p.primary),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        _OperationError(error: error, onRetry: onRetry),
      ],
    );
  }
}

class _GameplayHeader extends StatelessWidget {
  const _GameplayHeader({
    required this.title,
    required this.pending,
    required this.onForfeit,
    this.subtitle,
    this.countdown,
  });
  final String title;
  final String? subtitle;
  final bool pending;
  final VoidCallback onForfeit;
  final Widget? countdown;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  BattleAvatar(label: s.battleYou, size: 36, solid: true),
                  Text(s.battleYou, style: BattleText.titleMd),
                  const BattleBadge(label: 'VS'),
                  Text(s.battleOpponent, style: BattleText.titleMd),
                ],
              ),
            ),
            BattleIconButton(
              key: const ValueKey('battle-forfeit'),
              label: s.battleForfeit,
              icon: BattleSymbols.flag,
              onPressed: pending ? null : onForfeit,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: BattleText.headlineLg.copyWith(color: p.onSurface),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      style: BattleText.bodyMd.copyWith(
                        color: p.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (countdown != null) ...[const SizedBox(width: 12), countdown!],
          ],
        ),
      ],
    );
  }
}

class _OperationError extends StatelessWidget {
  const _OperationError({required this.error, required this.onRetry});
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => error == null
      ? const SizedBox.shrink()
      : BattleRequestRecovery(message: error!, onRetry: onRetry);
}
