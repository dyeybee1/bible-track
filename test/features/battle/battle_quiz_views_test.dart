import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bible_track/data/battle_repository.dart';
import 'package:bible_track/features/battle/battle_screen.dart';
import 'package:bible_track/features/battle/views/battle_quiz_views.dart';
import 'package:bible_track/features/battle/widgets/battle_controls.dart';
import 'package:bible_track/features/battle/widgets/battle_players.dart';
import 'package:bible_track/settings_scope.dart';
import 'package:bible_track/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/library_fixture.dart';
import 'battle_screen_test.dart' show FakeBattleRepository;

Map<String, dynamic> quiz(
  String scenario, {
  String language = 'en',
  int version = 1,
}) {
  final revealed = ['correct', 'wrong', 'timeout'].contains(scenario);
  return {
    'room_id': 'synthetic-quiz-room',
    'state_version': version,
    'status': revealed ? 'question_reveal' : 'question_open',
    'slot': 1,
    'language': language,
    'question_count': 5,
    'selected_book_id': 'gen',
    'deadline_at': DateTime.now()
        .add(Duration(seconds: revealed ? 3 : 10))
        .toIso8601String(),
    'scores': {'player1': 2, 'player2': 1},
    'question': {
      'number': 2,
      'prompt': language == 'fil'
          ? 'Aling sagot ang tumutugma sa tanong na ito?'
          : 'Which answer matches this question?',
      'options': language == 'fil'
          ? ['Unang sagot', 'Ikalawang sagot', 'Ikatlong sagot']
          : ['First answer', 'Second answer', 'Third answer'],
      'selected_option': scenario == 'submitted' || scenario == 'correct'
          ? 1
          : scenario == 'wrong'
          ? 0
          : null,
      'revealed': revealed,
      'correct_option': revealed ? 1 : null,
      'is_correct': scenario == 'correct'
          ? true
          : scenario == 'wrong'
          ? false
          : null,
      'explanation': revealed
          ? (language == 'fil'
                ? 'Paliwanag mula sa server para sa tanong na ito.'
                : 'Server explanation for this question.')
          : null,
    },
  };
}

class QuizRepository extends FakeBattleRepository {
  Completer<Map<String, dynamic>>? answerPending;
  int answerCalls = 0, reads = 0;
  int? requestedQuestion, requestedOption;
  @override
  Future<Map<String, dynamic>> submitAnswer(
    String roomId,
    int questionNumber,
    int option,
  ) {
    answerCalls++;
    requestedQuestion = questionNumber;
    requestedOption = option;
    return answerPending!.future;
  }

  @override
  Future<Map<String, dynamic>> getState(String roomId) async {
    reads++;
    return current;
  }
}

void main() {
  late LibraryFixture fixture;
  late QuizRepository repo;
  final boundaryKey = GlobalKey();
  Finder key(String value) => find.byKey(ValueKey(value));
  setUpAll(() async {
    await loadLibraryFonts();
    for (final font in {
      'BattleLora': 'Lora.ttf',
      'BattleSymbolsOutlined': 'BattleSymbolsOutlined.ttf',
    }.entries) {
      await (FontLoader(
        font.key,
      )..addFont(rootBundle.load('assets/fonts/${font.value}'))).load();
    }
  });
  setUp(() async {
    fixture = LibraryFixture();
    await fixture.init();
    fixture.settings.setLanguage('en');
    repo = QuizRepository();
  });
  tearDown(() async {
    await repo.events.close();
    await fixture.dispose();
  });
  Future<void> mount(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
    bool dark = false,
  }) async {
    tester.view.physicalSize = Size(width, 884);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: SettingsScope(
          controller: fixture.settings,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? darkTheme : lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
                padding: const EdgeInsets.only(top: 24, bottom: 20),
              ),
              child: child!,
            ),
            home: BattleScreen(repository: repo),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  void resume(String scenario, {String language = 'en'}) {
    repo.resumeState = repo.current = quiz(scenario, language: language);
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('CAPTURE_BATTLE_QUIZ')) return;
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('docs/bible_battle_stitch_phase4')
        ..createSync(recursive: true);
      await File(
        '${dir.path}/flutter-$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> showError(WidgetTester tester) async {
    repo.answerPending = Completer<Map<String, dynamic>>();
    await tester.ensureVisible(key('battle-answer-0'));
    await tester.tap(key('battle-answer-0'));
    await tester.pump();
    repo.answerPending!.completeError(
      const BattleException('Synthetic SQL failure'),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'question: no default answer or early disclosure, including inconsistent payloads',
    (tester) async {
      resume('question');
      (repo.current['question'] as Map).addAll(<String, Object?>{
        'correct_option': 1,
        'is_correct': true,
        'explanation': 'Sensitive explanation',
        'opponent_selected_option': 0,
      });
      await mount(tester);
      expect(find.byType(BattleLiveQuizView), findsOneWidget);
      expect(find.text('Sensitive explanation'), findsNothing);
      expect(find.text('Correct!'), findsNothing);
      for (var i = 0; i < 3; i++) {
        final answer = tester.widget<BattleAnswerCard>(key('battle-answer-$i'));
        expect(answer.appearance, BattleAnswerAppearance.available);
        expect(answer.selected, isFalse);
        expect(answer.onPressed, isNotNull);
      }
      expect(repo.answerCalls, 0);
      // A stray reveal flag in an open-phase payload is not sufficient.
      repo.setState({
        ...repo.current,
        'state_version': 2,
        'question': {...repo.current['question'] as Map, 'revealed': true},
      });
      await tester.pumpAndSettle();
      expect(find.byType(BattleLiveQuizView), findsOneWidget);
      expect(find.text('Sensitive explanation'), findsNothing);
    },
  );

  testWidgets(
    'pending is distinct from submitted; repeat taps cannot submit twice; acknowledgement locks choice',
    (tester) async {
      resume('question');
      repo.answerPending = Completer<Map<String, dynamic>>();
      await mount(tester);
      await tester.tap(key('battle-answer-1'));
      await tester.pump();
      expect(repo.answerCalls, 1);
      expect(repo.requestedQuestion, 2);
      expect(repo.requestedOption, 1);
      expect(find.text('Submitting answer…'), findsOneWidget);
      expect(find.text('Answer submitted'), findsNothing);
      expect(
        tester.widget<BattleAnswerCard>(key('battle-answer-1')).appearance,
        BattleAnswerAppearance.pending,
      );
      await tester.tap(key('battle-answer-1'));
      expect(repo.answerCalls, 1);
      await capture(tester, 'pending-light');
      repo.current = quiz('submitted', version: 2);
      repo.answerPending!.complete(repo.current);
      await tester.pumpAndSettle();
      expect(find.text('Answer submitted'), findsOneWidget);
      expect(find.byType(BattleAnswerWaitingView), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        expect(
          tester.widget<BattleAnswerCard>(key('battle-answer-$i')).onPressed,
          isNull,
        );
      }
      expect(
        tester.widget<BattleAnswerCard>(key('battle-answer-1')).appearance,
        BattleAnswerAppearance.submitted,
      );
      expect(
        find.byKey(const ValueKey('battle-question-explanation')),
        findsNothing,
      );
      repo.setState(quiz('correct', version: 3));
      await tester.pumpAndSettle();
      expect(find.byType(BattleQuestionFeedbackView), findsOneWidget);
      expect(find.text('Correct!'), findsOneWidget);
      expect(
        find.text('Server explanation for this question.'),
        findsOneWidget,
      );
      expect(repo.answerCalls, 1);
    },
  );

  for (final outcome in ['submitted', 'correct', 'wrong', 'timeout']) {
    testWidgets('cold resume restores $outcome from authoritative state', (
      tester,
    ) async {
      resume(outcome);
      await mount(tester);
      expect(repo.answerCalls, 0);
      if (outcome == 'submitted') {
        expect(find.byType(BattleAnswerWaitingView), findsOneWidget);
        expect(find.text('Answer submitted'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('battle-question-explanation')),
          findsNothing,
        );
      } else {
        expect(find.byType(BattleQuestionFeedbackView), findsOneWidget);
        expect(
          find.text(
            outcome == 'correct'
                ? 'Correct!'
                : outcome == 'wrong'
                ? 'Not quite. Try the next one.'
                : 'No answer recorded',
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<BattleAnswerCard>(key('battle-answer-1')).appearance,
          BattleAnswerAppearance.correct,
        );
        if (outcome == 'wrong') {
          expect(
            tester.widget<BattleAnswerCard>(key('battle-answer-0')).appearance,
            BattleAnswerAppearance.incorrect,
          );
        }
        if (outcome == 'timeout') {
          expect(
            tester.widget<BattleAnswerCard>(key('battle-answer-1')).selected,
            isFalse,
          );
        }
      }
    });
  }

  testWidgets(
    'visual zero cannot reveal, advance or claim server timeout; next question requires server state',
    (tester) async {
      resume('question');
      repo.current['deadline_at'] = DateTime.now()
          .subtract(const Duration(seconds: 2))
          .toIso8601String();
      await mount(tester);
      expect(find.text('0s'), findsOneWidget);
      expect(find.byType(BattleLiveQuizView), findsOneWidget);
      expect(find.byType(BattleQuestionFeedbackView), findsNothing);
      expect(find.text('No answer recorded'), findsNothing);
      expect(
        tester.widget<BattleAnswerCard>(key('battle-answer-0')).onPressed,
        isNotNull,
      );
      expect(repo.current['status'], 'question_open');
      expect(repo.reads, greaterThanOrEqualTo(1));
      repo.setState(quiz('timeout', version: 2));
      await tester.pumpAndSettle();
      expect(find.byType(BattleQuestionFeedbackView), findsOneWidget);
      final next = quiz('question', version: 3);
      (next['question'] as Map)['number'] = 3;
      repo.setState(next);
      await tester.pumpAndSettle();
      expect(find.byType(BattleLiveQuizView), findsOneWidget);
      expect(
        tester.widget<BattleAnswerCard>(key('battle-answer-0')).appearance,
        BattleAnswerAppearance.available,
      );
      expect(repo.answerCalls, 0);
    },
  );

  testWidgets(
    'error keeps details, unlocks retryable input and refresh does not resubmit',
    (tester) async {
      resume('question');
      await mount(tester);
      await showError(tester);
      expect(find.text('Synthetic SQL failure'), findsOneWidget);
      expect(find.text('Answer submitted'), findsNothing);
      expect(
        tester.widget<BattleAnswerCard>(key('battle-answer-0')).appearance,
        BattleAnswerAppearance.available,
      );
      expect(
        tester.widget<BattleAnswerCard>(key('battle-answer-0')).onPressed,
        isNotNull,
      );
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(repo.reads, greaterThanOrEqualTo(1));
      expect(repo.answerCalls, 1);
    },
  );

  testWidgets(
    '144 configurations and synthetic captures: question, waiting, correct, wrong, timeout and error',
    (tester) async {
      for (final width in [320.0, 390.0, 600.0]) {
        for (final scale in [1.0, 2.0]) {
          for (final dark in [false, true]) {
            for (final language in ['en', 'fil']) {
              for (final scenario in [
                'question',
                'submitted',
                'correct',
                'wrong',
                'timeout',
                'error',
              ]) {
                fixture.settings.setLanguage(language);
                resume(scenario, language: language);
                await mount(tester, width: width, scale: scale, dark: dark);
                if (scenario == 'error') {
                  await showError(tester);
                }
                expect(
                  tester.takeException(),
                  isNull,
                  reason: '$width/$scale/$dark/$language/$scenario',
                );
                expect(find.byType(BattleQuizView), findsOneWidget);
                if (width == 390 && scale == 1 && language == 'fil') {
                  await capture(tester, '$scenario-${dark ? 'dark' : 'light'}');
                }
                await tester.pumpWidget(const SizedBox.shrink());
              }
            }
          }
        }
      }
    },
  );

  testWidgets(
    'scoreboard maps supplied totals to slot two without recalculating scores',
    (tester) async {
      resume('question');
      repo.current['slot'] = 2;
      await mount(tester);
      final board = tester.widget<BattleScoreboard>(
        find.byType(BattleScoreboard),
      );
      expect(board.yourRevealedScore, 1);
      expect(board.opponentRevealedScore, 2);
      expect(repo.answerCalls, 0);
    },
  );
}
