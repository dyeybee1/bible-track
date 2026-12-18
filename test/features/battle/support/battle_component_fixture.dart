import 'package:bible_track/features/battle/theme/battle_theme.dart';
import 'package:bible_track/features/battle/widgets/battle_artwork.dart';
import 'package:bible_track/features/battle/widgets/battle_controls.dart';
import 'package:bible_track/features/battle/widgets/battle_feedback.dart';
import 'package:bible_track/features/battle/widgets/battle_frame.dart';
import 'package:bible_track/features/battle/widgets/battle_icons.dart';
import 'package:bible_track/features/battle/widgets/battle_players.dart';
import 'package:flutter/material.dart';

enum FixtureSection {
  controls,
  selection,
  question,
  feedback,
  identity,
  symbols,
  all,
}

/// Isolated synthetic component examples. This is not a route or playable game.
/// Opponent selections are never supplied. Scores and correctness appear only
/// in explicitly labelled already-revealed fixtures.
class BattleComponentFixture extends StatelessWidget {
  const BattleComponentFixture({
    super.key,
    this.filipino = false,
    this.section = FixtureSection.all,
    this.longText = false,
    this.controller,
  });
  final bool filipino;
  final FixtureSection section;
  final bool longText;
  final ScrollController? controller;

  String t(String fil, String en) => filipino ? fil : en;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    final choices = <Widget>[
      BattleSelectionTile(
        title: t('Genesis', 'Genesis'),
        subtitle: t('Lumang Tipan', 'Old Testament'),
        state: BattleSelectionState.available,
        onPressed: () {},
      ),
      BattleSelectionTile(
        title: t('1 Samuel', '1 Samuel'),
        subtitle: t('Lumang Tipan', 'Old Testament'),
        state: BattleSelectionState.draft,
        semanticState: t('Hindi pa kumpirmado', 'Unconfirmed draft'),
        onPressed: () {},
      ),
      BattleSelectionTile(
        title: t('Random na libro', 'Random book'),
        subtitle: t('Sine-save ang iyong pinili', 'Saving your choice'),
        state: BattleSelectionState.pending,
        tone: BattleTone.gold,
        semanticState: t('Isinusumite', 'Submitting'),
        onPressed: () {},
      ),
      BattleSelectionTile(
        title: t('1 Samuel', '1 Samuel'),
        subtitle: t('Nakumpirma ng server', 'Confirmed by server'),
        state: BattleSelectionState.confirmed,
        semanticState: t('Nakakandado', 'Locked'),
        onPressed: () {},
      ),
    ];
    final rps = <Widget>[
      for (final hand in BattleHand.values)
        BattleSelectionTile(
          title: switch (hand) {
            BattleHand.rock => t('Bato', 'Rock'),
            BattleHand.paper => t('Papel', 'Paper'),
            BattleHand.scissors => t('Gunting', 'Scissors'),
          },
          subtitle: switch (hand) {
            BattleHand.rock => t('Natalo ang gunting', 'Beats scissors'),
            BattleHand.paper => t('Natalo ang bato', 'Beats rock'),
            BattleHand.scissors => t('Natalo ang papel', 'Beats paper'),
          },
          state: hand == BattleHand.paper
              ? BattleSelectionState.draft
              : BattleSelectionState.available,
          onPressed: () {},
          minimumHeight: 96,
          shadow: true,
          indicatorSize: 24,
          radius: 24,
          padding: const EdgeInsets.all(16),
          titleStyle: BattleText.headlineMd,
          subtitleStyle: BattleText.bodyMd,
          leading: Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: hand == BattleHand.paper
                  ? p.surfaceCard
                  : p.primaryContainer,
              borderRadius: BorderRadius.circular(20),
              border: hand == BattleHand.paper
                  ? Border.all(color: p.outline)
                  : null,
            ),
            child: BattleHandIllustration(hand: hand),
          ),
        ),
    ];
    final answer = longText
        ? t(
            'Ito ay isang mahabang sagot sa Filipino upang matiyak na mababasa ang buong pangungusap nang walang napuputol na teksto kahit pinalaki ang mga titik.',
            'This is a long answer to verify that the complete sentence wraps without clipping when the reader increases the text size.',
          )
        : t('Sagot mula sa server', 'An answer supplied by the server');
    final groups = <FixtureSection, List<Widget>>{
      FixtureSection.controls: [
        BattleSurface(
          padding: const EdgeInsets.all(24),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bible Battle',
                      style: BattleText.displayMobile.copyWith(
                        color: p.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      t(
                        'Subukin ang iyong kaalaman sa Salita ng Diyos.',
                        'Test your knowledge of the Word of God.',
                      ),
                      style: BattleText.bodyMd.copyWith(
                        color: p.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: p.outline),
                ),
                child: BattleIcon(
                  BattleSymbols.menuBook,
                  size: 34,
                  filled: true,
                  color: p.primary,
                ),
              ),
            ],
          ),
        ),
        BattleButton(
          label: t('Mag-host ng laban', 'Host a match'),
          icon: BattleSymbols.addLink,
          onPressed: () {},
        ),
        BattleButton(
          label: t('Sumali sa laban', 'Join a match'),
          icon: BattleSymbols.login,
          variant: BattleButtonVariant.secondary,
          onPressed: () {},
        ),
        BattleButton(
          label: t('Sumuko', 'Surrender'),
          variant: BattleButtonVariant.destructive,
          onPressed: () {},
        ),
        BattleButton(
          label: t(
            'Kumpirmahin ang napiling libro',
            'Confirm the selected book',
          ),
          pendingLabel: t(
            'Sine-save ang iyong napiling libro…',
            'Saving the selected book…',
          ),
          pending: true,
          onPressed: () {},
        ),
        BattleButton(
          label: t('Sumali sa kuwarto', 'Join the room'),
          onPressed: null,
        ),
      ],
      FixtureSection.selection: [
        ...rps,
        BattleBanner(
          message: t(
            'Napili: Papel (hindi pa kumpirmado)',
            'Selected: Paper (unconfirmed draft)',
          ),
          icon: BattleSymbols.check,
          tone: BattleTone.primary,
        ),
        ...choices,
      ],
      FixtureSection.question: [
        BattleScoreboard(
          yourName: t('Ikaw', 'You'),
          opponentName: t('Kalaban', 'Opponent'),
          centerLabel: t('Naipakitang iskor', 'Revealed totals'),
          yourRevealedScore: 1,
          opponentRevealedScore: 0,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            BattleCountdown(
              remaining: const Duration(seconds: 7),
              total: const Duration(seconds: 15),
              text: '7s',
              semanticLabel: t(
                'Pitong segundo ang natitira',
                'Seven seconds remaining',
              ),
              style: BattleCountdownStyle.circular,
            ),
            for (final seconds in [9, 4, 2])
              BattleCountdown(
                remaining: Duration(seconds: seconds),
                total: const Duration(seconds: 10),
                text: '${seconds}s',
                semanticLabel: t(
                  '$seconds segundo ang natitira',
                  '$seconds seconds remaining',
                ),
              ),
          ],
        ),
        BattleAnswerCard(
          letter: 'A',
          answer: answer,
          appearance: BattleAnswerAppearance.available,
          onPressed: () {},
        ),
        BattleAnswerCard(
          letter: 'B',
          answer: answer,
          appearance: BattleAnswerAppearance.pending,
          semanticState: t('Isinusumite', 'Submitting'),
          onPressed: () {},
        ),
        BattleAnswerCard(
          letter: 'C',
          answer: answer,
          appearance: BattleAnswerAppearance.submitted,
          semanticState: t('Nakumpirma ng server', 'Confirmed by server'),
          onPressed: () {},
        ),
        BattleStatusCard(
          title: t(
            'Naisumite na ang iyong sagot.',
            'Your answer has been submitted.',
          ),
          message: t(
            'Naghihintay sa sagot ng kalaban.',
            'Waiting for the opponent to answer.',
          ),
          icon: BattleSymbols.hourglassTop,
        ),
      ],
      FixtureSection.feedback: [
        Text(
          t(
            'Naipakitang resulta mula sa server',
            'Already-revealed server feedback',
          ),
          style: BattleText.labelMd,
        ),
        BattleBanner(
          title: t('Tamang sagot!', 'Correct answer!'),
          message: t(
            'Naipakita na ng server ang resulta.',
            'The server has revealed this result.',
          ),
          icon: BattleSymbols.checkCircle,
          tone: BattleTone.success,
        ),
        BattleAnswerCard(
          letter: 'A',
          answer: answer,
          appearance: BattleAnswerAppearance.correct,
          onPressed: null,
        ),
        BattleBanner(
          title: t('Hindi tamang sagot.', 'Incorrect answer.'),
          message: t(
            'Naipakita na ng server ang resulta.',
            'The server has revealed this result.',
          ),
          icon: BattleSymbols.cancel,
          tone: BattleTone.error,
        ),
        BattleAnswerCard(
          letter: 'B',
          answer: answer,
          appearance: BattleAnswerAppearance.incorrect,
          onPressed: null,
        ),
        BattleBanner(
          title: t('Naubos ang oras.', 'Time has run out.'),
          message: t('Walang nakumpirmang sagot.', 'No answer was confirmed.'),
          icon: BattleSymbols.timerOff,
          tone: BattleTone.warning,
        ),
        BattleRecoveryCard(
          title: t(
            'Hindi makakonekta sa laban',
            'Unable to connect to the match',
          ),
          message: t(
            'Hindi makakonekta sa laban. Pakisubukang muli.',
            'The match could not be updated. Please try again.',
          ),
          icon: BattleSymbols.wifiOff,
          actions: [
            BattleButton(
              label: t('Subukang muli', 'Try again'),
              icon: BattleSymbols.refresh,
              minimumHeight: 48,
              iconSize: 20,
              onPressed: () {},
            ),
            BattleButton(
              label: t('Bumalik sa Labanan', 'Return to Battle'),
              variant: BattleButtonVariant.secondary,
              minimumHeight: 48,
              verticalPadding: 12,
              onPressed: () {},
            ),
          ],
        ),
      ],
      FixtureSection.identity: [
        LayoutBuilder(
          builder: (context, constraints) {
            final cards = [
              BattlePlayerCard(
                name: longText
                    ? t(
                        'Pangalan ng kasalukuyang manlalaro',
                        'The current player’s long name',
                      )
                    : t('Ikaw', 'You'),
                highlighted: true,
                detail: t('Nakumpirma', 'Confirmed'),
                status: BattleBadge(
                  label: t('Konektado', 'Connected'),
                  tone: BattleTone.success,
                ),
              ),
              BattlePlayerCard(
                name: longText
                    ? t(
                        'Pangalan ng kabilang manlalaro',
                        'The other player’s long name',
                      )
                    : t('Kalaban', 'Opponent'),
                detail: t('Naghihintay', 'Waiting'),
                status: BattleBadge(
                  label: t('Naghihintay', 'Waiting'),
                  tone: BattleTone.warning,
                ),
              ),
            ];
            if (MediaQuery.textScalerOf(context).scale(16) > 24) {
              return Column(
                children: [cards[0], const SizedBox(height: 8), cards[1]],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 8),
                Expanded(child: cards[1]),
              ],
            );
          },
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final count = MediaQuery.textScalerOf(context).scale(16) > 24
                ? 1
                : 3;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in [
                  (
                    t('Panalo', 'Wins'),
                    '4',
                    BattleSymbols.emojiEvents,
                    BattleTone.gold,
                  ),
                  (
                    t('Mga laro', 'Matches'),
                    '7',
                    BattleSymbols.sportsEsports,
                    BattleTone.primary,
                  ),
                  (
                    t('Tamang sagot', 'Correct answers'),
                    '24',
                    BattleSymbols.checkCircle,
                    BattleTone.success,
                  ),
                ])
                  SizedBox(
                    width: (constraints.maxWidth - (count - 1) * 8) / count,
                    child: BattleStatCard(
                      label: item.$1,
                      value: item.$2,
                      icon: item.$3,
                      tone: item.$4,
                    ),
                  ),
              ],
            );
          },
        ),
        BattleScoreboard(
          yourName: t('Ikaw', 'You'),
          opponentName: t('Kalaban', 'Opponent'),
          centerLabel: 'VS',
        ),
        BattleStatusCard(
          title: t('Kumokonekta muli', 'Reconnecting'),
          message: longText
              ? answer
              : t(
                  'Sinusuri ang kalagayan ng laban.',
                  'Checking the current match state.',
                ),
          icon: BattleSymbols.sync,
          tone: BattleTone.warning,
        ),
      ],
      FixtureSection.symbols: [
        Wrap(
          spacing: 8,
          runSpacing: 12,
          children: [
            for (final entry in BattleSymbols.all.entries)
              SizedBox(
                width: 105,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BattleIcon(entry.value, size: 26, color: p.primary),
                    BattleIcon(
                      entry.value,
                      size: 26,
                      color: p.primary,
                      filled: true,
                    ),
                    Text(
                      entry.key,
                      style: BattleText.labelSm,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    };
    return BattleFrame(
      controller: controller,
      header: Row(
        children: [
          const BattleMark(),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t('Mga bahagi ng Bible Battle', 'Bible Battle components'),
              style: BattleText.headlineMd.copyWith(color: p.onSurface),
            ),
          ),
          BattleIconButton(
            label: t('Bumalik', 'Back'),
            icon: BattleSymbols.arrowBack,
            visualSize: 40,
            onPressed: () {},
          ),
        ],
      ),
      footer: BattleButton(
        label: t('Ipagpatuloy', 'Continue'),
        onPressed: () {},
      ),
      children: section == FixtureSection.all
          ? [
              for (final key in FixtureSection.values.where(
                (v) => v != FixtureSection.all && v != FixtureSection.symbols,
              ))
                ...groups[key]!,
            ]
          : groups[section]!,
    );
  }
}
