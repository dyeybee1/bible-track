import 'package:flutter/material.dart';

import '../../../settings_scope.dart';
import '../theme/battle_theme.dart';
import '../widgets/battle_controls.dart';
import '../widgets/battle_feedback.dart';
import '../widgets/battle_frame.dart';
import '../widgets/battle_icons.dart';
import '../widgets/battle_players.dart';
import 'battle_recovery_views.dart';

/// Stitch 08–10. No repository, clock, score calculation or phase advancement.
class BattleQuizView extends StatefulWidget {
  const BattleQuizView({
    super.key,
    required this.state,
    required this.secondsLeft,
    required this.pending,
    required this.bookName,
    required this.onAnswer,
    required this.onForfeit,
    required this.onRetry,
    this.error,
  });
  final Map<String, dynamic> state;
  final int secondsLeft;
  final bool pending;
  final String Function(String) bookName;
  final ValueChanged<int> onAnswer;
  final VoidCallback onForfeit, onRetry;
  final String? error;

  @override
  State<BattleQuizView> createState() => _BattleQuizViewState();
}

class _BattleQuizViewState extends State<BattleQuizView> {
  int? _requestedOption;

  Map<String, dynamic>? get _question => widget.state['question'] is Map
      ? Map<String, dynamic>.from(widget.state['question'] as Map)
      : null;

  @override
  void didUpdateWidget(covariant BattleQuizView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.pending && _question?['selected_option'] == null) {
      _requestedOption = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    final question = _question;
    final number = (question?['number'] as num?)?.toInt();
    final total = (widget.state['question_count'] as num?)?.toInt();
    final options = question?['options'] is List
        ? (question!['options'] as List).cast<String>()
        : const <String>[];
    // Sensitive fields are consumed only when both authoritative signals agree.
    final revealed =
        widget.state['status'] == 'question_reveal' &&
        question?['revealed'] == true;
    final selected = (question?['selected_option'] as num?)?.toInt();
    final answered = question?['selected_option'] != null;
    final correctOption = revealed
        ? (question?['correct_option'] as num?)?.toInt()
        : null;
    final correct = revealed ? (question?['is_correct'] as bool?) : null;
    final explanation = revealed ? (question?['explanation'] as String?) : null;
    final scores = widget.state['scores'] is Map
        ? widget.state['scores'] as Map
        : const {};
    final slot = (widget.state['slot'] as num?)?.toInt();
    int? score(String key) => (scores[key] as num?)?.toInt();
    final bookId = widget.state['selected_book_id'];
    final progressLabel = s.battleQuestionProgress(number, total);
    Widget answers() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          BattleAnswerCard(
            key: ValueKey('battle-answer-$i'),
            letter: String.fromCharCode(65 + i),
            answer: options[i],
            selected: selected == i,
            appearance: revealed && correctOption == i
                ? BattleAnswerAppearance.correct
                : revealed && selected == i && correct == false
                ? BattleAnswerAppearance.incorrect
                : answered && selected == i
                ? BattleAnswerAppearance.submitted
                : widget.pending && _requestedOption == i
                ? BattleAnswerAppearance.pending
                : BattleAnswerAppearance.available,
            semanticState: revealed && correctOption == i
                ? s.battleCorrectAnswer
                : selected == i
                ? s.battleYourAnswer
                : null,
            onPressed: widget.pending || answered || revealed || number == null
                ? null
                : () {
                    setState(() => _requestedOption = i);
                    widget.onAnswer(i);
                  },
          ),
        ],
      ],
    );
    final prompt = BattleSurface(
      key: const ValueKey('battle-question-prompt'),
      padding: const EdgeInsets.all(24),
      child: Text(
        question?['prompt']?.toString() ?? '',
        style: BattleText.titleLg.copyWith(color: p.onSurface),
      ),
    );
    return BattleFrame(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BattleScoreboard(
            yourName: s.battleYou,
            opponentName: s.battleOpponent,
            centerLabel: progressLabel,
            yourRevealedScore: slot == 1
                ? score('player1')
                : slot == 2
                ? score('player2')
                : null,
            opponentRevealedScore: slot == 1
                ? score('player2')
                : slot == 2
                ? score('player1')
                : null,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(progressLabel, style: BattleText.labelMd),
                    if (bookId is String)
                      Text(
                        widget.bookName(bookId),
                        style: BattleText.labelSm.copyWith(
                          color: p.onSurfaceVariant,
                        ),
                      ),
                    if (number != null && total != null && total > 0) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: (number / total).clamp(0, 1),
                        color: p.primary,
                        backgroundColor: p.outline,
                        borderRadius: BorderRadius.circular(8),
                        minHeight: 8,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              BattleCountdown(
                remaining: Duration(seconds: widget.secondsLeft),
                total: Duration(seconds: revealed ? 3 : 10),
                text: '${widget.secondsLeft}s',
                semanticLabel: s.battleSecondsRemaining(widget.secondsLeft),
              ),
              BattleIconButton(
                key: const ValueKey('battle-forfeit'),
                label: s.battleForfeit,
                icon: BattleSymbols.flag,
                onPressed: widget.pending ? null : widget.onForfeit,
              ),
            ],
          ),
        ],
      ),
      footer: Text(
        revealed
            ? s.battleNextStageIn(widget.secondsLeft)
            : widget.pending || answered
            ? s.battleServerRevealHint
            : widget.secondsLeft == 0
            ? s.battleAwaitingServer
            : s.battleAnswerHint,
        style: BattleText.bodyMd.copyWith(color: p.onSurfaceVariant),
        textAlign: TextAlign.center,
      ),
      children: [
        if (question == null)
          BattleMissingQuestion(
            key: const ValueKey('battle-missing-question'),
            onRetry: widget.pending ? null : widget.onRetry,
          )
        else if (revealed)
          BattleQuestionFeedbackView(
            prompt: prompt,
            answers: answers(),
            answered: answered,
            correct: correct,
            explanation: explanation,
          )
        else if (answered || widget.pending)
          BattleAnswerWaitingView(
            prompt: prompt,
            answers: answers(),
            accepted: answered,
          )
        else
          BattleLiveQuizView(prompt: prompt, answers: answers()),
        if (widget.state['opponent_connected'] == false)
          BattleOpponentRecovery(
            onRetry: widget.pending ? null : widget.onRetry,
          ),
        if (widget.error != null)
          BattleRequestRecovery(
            key: const ValueKey('battle-quiz-error'),
            message: widget.error!,
            onRetry: widget.pending ? null : widget.onRetry,
          ),
      ],
    );
  }
}

/// Export 08: all supplied choices, no default/demonstration answer.
class BattleLiveQuizView extends StatelessWidget {
  const BattleLiveQuizView({
    super.key,
    required this.prompt,
    required this.answers,
  });
  final Widget prompt, answers;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [prompt, const SizedBox(height: 16), answers],
  );
}

/// Export 09: a pending request is distinct from a server-accepted answer.
class BattleAnswerWaitingView extends StatelessWidget {
  const BattleAnswerWaitingView({
    super.key,
    required this.prompt,
    required this.answers,
    required this.accepted,
  });
  final Widget prompt, answers;
  final bool accepted;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      prompt,
      const SizedBox(height: 16),
      answers,
      const SizedBox(height: 16),
      BattleBanner(
        title: accepted
            ? context.s.battleAnswerSubmitted
            : context.s.battleSubmittingAnswer,
        message: accepted
            ? context.s.battleWaitingOpponent
            : context.s.battleAwaitingAcknowledgement,
        icon: accepted ? BattleSymbols.lock : BattleSymbols.sync,
        liveRegion: true,
      ),
    ],
  );
}

/// Export 10: receives only already-authorized reveal fields from the parent.
class BattleQuestionFeedbackView extends StatelessWidget {
  const BattleQuestionFeedbackView({
    super.key,
    required this.prompt,
    required this.answers,
    required this.answered,
    required this.correct,
    required this.explanation,
  });
  final Widget prompt, answers;
  final bool answered;
  final bool? correct;
  final String? explanation;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BattleBanner(
          message: !answered
              ? s.battleNoAnswerRecorded
              : correct == true
              ? s.battleCorrect
              : correct == false
              ? s.battleIncorrect
              : s.battleAnswerRevealed,
          icon: !answered
              ? BattleSymbols.timerOff
              : correct == true
              ? BattleSymbols.checkCircle
              : correct == false
              ? BattleSymbols.cancel
              : BattleSymbols.menuBook,
          tone: !answered
              ? BattleTone.warning
              : correct == true
              ? BattleTone.success
              : correct == false
              ? BattleTone.error
              : BattleTone.neutral,
          liveRegion: true,
        ),
        const SizedBox(height: 16),
        prompt,
        const SizedBox(height: 16),
        answers,
        if (explanation != null) ...[
          const SizedBox(height: 16),
          BattleSurface(
            key: const ValueKey('battle-question-explanation'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  s.battleExplanation,
                  style: BattleText.labelMd.copyWith(
                    color: BattlePalette.of(context).primary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(explanation!, style: BattleText.bodyMd),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
