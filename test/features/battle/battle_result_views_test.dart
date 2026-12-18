import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bible_track/data/battle_repository.dart';
import 'package:bible_track/features/battle/battle_screen.dart';
import 'package:bible_track/features/battle/widgets/battle_controls.dart';
import 'package:bible_track/features/battle/widgets/battle_feedback.dart';
import 'package:bible_track/features/battle/views/battle_result_views.dart';
import 'package:bible_track/features/battle/views/battle_recovery_views.dart';
import 'package:bible_track/features/battle/views/battle_lobby_views.dart';
import 'package:bible_track/settings_scope.dart';
import 'package:bible_track/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/library_fixture.dart';
import 'battle_screen_test.dart' show FakeBattleRepository;

Map<String, dynamic> resultState(
  String scenario, {
  String language = 'en',
  int version = 1,
}) => {
  'room_id': 'synthetic-result-room',
  'state_version': version,
  'status': scenario == 'expired'
      ? 'expired'
      : scenario == 'abandoned'
      ? 'abandoned'
      : scenario == 'forfeit' || scenario == 'opponent-left'
      ? 'forfeited'
      : 'completed',
  'slot': 1,
  'language': language,
  'question_count': 5,
  'selected_book_id': 'gen',
  'result_outcome': scenario == 'loss'
      ? 'player_2'
      : scenario == 'draw'
      ? 'draw'
      : scenario == 'forfeit'
      ? 'forfeit_player_1'
      : scenario == 'opponent-left'
      ? 'forfeit_player_2'
      : scenario == 'abandoned'
      ? 'abandoned'
      : scenario == 'unknown-result' || scenario == 'expired'
      ? null
      : 'player_1',
  'scores': scenario == 'unknown-score' ? null : {'player1': 1, 'player2': 4},
  'question': null,
  if (scenario == 'opponent-left') 'opponent_connected': false,
};

Map<String, dynamic> activeState({bool waiting = false}) => {
  ...resultState('win'),
  'status': waiting ? 'waiting_for_player' : 'question_open',
  'room_code': waiting ? 'ABC234' : null,
  'result_outcome': null,
  'question': waiting
      ? null
      : {
          'number': 1,
          'prompt': 'Synthetic question',
          'options': ['First choice', 'Second choice'],
          'revealed': false,
          'selected_option': null,
        },
};

class ResultRepository extends FakeBattleRepository {
  Completer<Map<String, dynamic>>? resumePending, exitPending;
  int exitCalls = 0, reads = 0, stops = 0;
  Object? readError;
  @override
  Future<Map<String, dynamic>> resumeRoom() =>
      resumePending?.future ?? super.resumeRoom();
  @override
  Future<Map<String, dynamic>> getState(String roomId) async {
    reads++;
    if (readError != null) throw readError!;
    return current;
  }

  @override
  Future<Map<String, dynamic>> forfeit(String roomId) {
    exitCalls++;
    return exitPending!.future;
  }

  @override
  Future<void> stopWatching() async {
    stops++;
  }
}

void main() {
  late LibraryFixture fixture;
  late ResultRepository repo;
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
    repo = ResultRepository();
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
    repo.resumeState = repo.current = resultState(scenario, language: language);
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('CAPTURE_BATTLE_RESULTS')) return;
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('docs/bible_battle_stitch_phase5')
        ..createSync(recursive: true);
      await File(
        '${dir.path}/flutter-$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> visible(WidgetTester tester, Finder target) async {
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        250,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 30,
      );
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String value) async {
    await visible(tester, key(value));
    await tester.pumpAndSettle();
    await tester.tap(key(value));
    await tester.pumpAndSettle();
  }

  for (final entry in {
    'win': 'You won!',
    'loss': 'Your opponent won',
    'draw': 'The match is a draw',
    'forfeit': 'Your opponent won',
    'opponent-left': 'You won!',
  }.entries) {
    testWidgets('server outcome: ${entry.key}, never inferred from totals', (
      tester,
    ) async {
      resume(entry.key);
      await mount(tester);
      expect(find.text(entry.value), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect(find.text('4'), findsOneWidget);
      expect(find.byType(BattleMissingQuestion), findsNothing);
      expect(find.textContaining('%'), findsNothing);
      if (entry.key == 'opponent-left') {
        await tester.ensureVisible(find.byType(BattleOpponentRecovery));
        expect(find.text('No recent opponent update'), findsOneWidget);
      }
      // A retained last-question payload must never drive a result or leak details.
      repo.setState({
        ...repo.current,
        'state_version': 2,
        'question': {
          'number': 5,
          'revealed': false,
          'explanation': 'Do not disclose',
          'correct_option': 0,
        },
      });
      await tester.pumpAndSettle();
      expect(find.text('Do not disclose'), findsNothing);
      expect(find.text(entry.value), findsOneWidget);
    });
  }

  testWidgets(
    'slot two maps supplied totals and outcome; unknown slot cannot invent a winner',
    (tester) async {
      resume('win');
      repo.resumeState = repo.current = {...repo.current, 'slot': 2};
      await mount(tester);
      expect(find.text('Your opponent won'), findsOneWidget);
      final you = find
          .ancestor(of: find.text('You'), matching: find.byType(Column))
          .first;
      expect(
        find.descendant(of: you, matching: find.text('4')),
        findsOneWidget,
      );
      repo.setState({...repo.current, 'slot': null, 'state_version': 2});
      await tester.pumpAndSettle();
      expect(find.text('Result unavailable'), findsOneWidget);
      expect(find.text('Your opponent won'), findsNothing);
    },
  );

  testWidgets(
    'unknown totals stay unknown, outcome retained; no last-question reconstruction',
    (tester) async {
      resume('unknown-score');
      await mount(tester);
      expect(find.text('You won!'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(3));
      expect(find.text('0'), findsNothing);
      expect(find.text('Scores unavailable'), findsOneWidget);
      repo.setState({
        ...repo.current,
        'result_outcome': null,
        'state_version': 2,
      });
      await tester.pumpAndSettle();
      expect(find.text('Result unavailable'), findsOneWidget);
      expect(find.text('You won!'), findsNothing);
    },
  );

  for (final scenario in ['expired', 'abandoned']) {
    testWidgets('$scenario uses recovery card and existing return cleanup', (
      tester,
    ) async {
      resume(scenario);
      await mount(tester);
      expect(find.byType(BattleRecoveryCard), findsOneWidget);
      expect(
        find.text(
          scenario == 'expired'
              ? 'The room expired'
              : 'The match was abandoned',
        ),
        findsOneWidget,
      );
      final before = repo.stops;
      await tap(tester, 'battle-return');
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(repo.stops, before + 1);
      expect(find.byType(BattleHomeView), findsOneWidget);
    });
  }

  testWidgets(
    'loading is a passive recovery card without false progress or retry',
    (tester) async {
      repo.resumePending = Completer<Map<String, dynamic>>();
      await mount(tester);
      expect(find.byType(BattleRecoveryCard), findsOneWidget);
      expect(find.text('Opening Bible Battle…'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(repo.reads, 0);
      await capture(tester, 'loading-light');
      repo.resumePending!.complete({'active': false});
      await tester.pumpAndSettle();
      expect(find.byType(BattleHomeView), findsOneWidget);
    },
  );

  testWidgets(
    'missing question retry and request error preserve authoritative phase',
    (tester) async {
      repo.resumeState = repo.current = {...activeState(), 'question': null};
      await mount(tester);
      expect(find.byType(BattleMissingQuestion), findsOneWidget);
      expect(find.text('Question unavailable'), findsOneWidget);
      repo.readError = const BattleException('Synthetic request failure');
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(repo.reads, 1);
      expect(find.byType(BattleRequestRecovery), findsOneWidget);
      expect(find.text('Synthetic request failure'), findsOneWidget);
      expect(find.byType(BattleResultView), findsNothing);
      repo.readError = null;
      repo.current = activeState();
      final retry = find.descendant(
        of: find.byType(BattleRequestRecovery),
        matching: find.byType(BattleButton),
      );
      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(repo.reads, 2);
      expect(find.byType(BattleMissingQuestion), findsNothing);
      expect(find.text('Synthetic question'), findsOneWidget);
    },
  );

  testWidgets(
    'explicit stale opponent snapshot displays recovery, never advances or blocks answers',
    (tester) async {
      repo.resumeState = repo.current = {
        ...activeState(),
        'opponent_connected': false,
      };
      await mount(tester);
      expect(find.byType(BattleOpponentRecovery), findsOneWidget);
      expect(
        tester.widget<BattleAnswerCard>(key('battle-answer-0')).onPressed,
        isNotNull,
      );
      expect(repo.exitCalls, 0);
      repo.setState({
        ...repo.current,
        'opponent_connected': true,
        'state_version': 2,
      });
      await tester.pumpAndSettle();
      expect(find.byType(BattleOpponentRecovery), findsNothing);
      expect(find.text('Synthetic question'), findsOneWidget);
    },
  );

  for (final waiting in [false, true]) {
    testWidgets(
      '${waiting ? 'cancel room' : 'surrender'} confirmation keeps safe dismissal, duplicate and pending guards',
      (tester) async {
        repo.resumeState = repo.current = activeState(waiting: waiting);
        await mount(tester);
        await tap(tester, 'battle-forfeit');
        expect(find.byType(BattleSurrenderDialog), findsOneWidget);
        expect(
          find.text(waiting ? 'Keep waiting' : 'Continue the match'),
          findsOneWidget,
        );
        expect(repo.exitCalls, 0);
        await tap(tester, 'battle-stay');
        expect(repo.exitCalls, 0);
        await tap(tester, 'battle-forfeit');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(BattleSurrenderDialog), findsNothing);
        expect(repo.exitCalls, 0);
        await tap(tester, 'battle-forfeit');
        repo.exitPending = Completer<Map<String, dynamic>>();
        await tap(tester, 'battle-confirm-exit');
        expect(repo.exitCalls, 1);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(BattleSurrenderDialog), findsNothing);
        expect(repo.exitCalls, 1);
        repo.exitPending!.complete(
          resultState(waiting ? 'expired' : 'forfeit', version: 2),
        );
        await tester.pumpAndSettle();
        expect(find.byType(BattleResultView), findsOneWidget);
      },
    );
  }

  testWidgets(
    'request error on terminal result uses recovery and existing refresh',
    (tester) async {
      resume('win');
      await mount(tester);
      repo.readError = const BattleException('Synthetic request failure');
      repo.events.add(null);
      await tester.pumpAndSettle();
      expect(find.byType(BattleRequestRecovery), findsOneWidget);
      expect(find.text('You won!'), findsOneWidget);
      repo.readError = null;
      final retry = find.descendant(
        of: find.byType(BattleRequestRecovery),
        matching: find.byType(BattleButton),
      );
      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.byType(BattleRequestRecovery), findsNothing);
    },
  );

  testWidgets(
    'results and recovery responsive matrix with synthetic repository captures',
    (tester) async {
      for (final dark in [false, true]) {
        for (final language in ['en', 'fil']) {
          fixture.settings.setLanguage(language);
          for (final scale in [1.0, 2.0]) {
            for (final scenario in [
              'win',
              'loss',
              'draw',
              'forfeit',
              'opponent-left',
              'unknown-score',
              'expired',
              'abandoned',
            ]) {
              resume(scenario, language: language);
              await mount(
                tester,
                width: scale == 2 ? 320 : 390,
                scale: scale,
                dark: dark,
              );
              expect(
                tester.takeException(),
                isNull,
                reason: '$scenario/$dark/$language/$scale',
              );
              if (scale == 1 && language == 'fil') {
                await capture(tester, '$scenario-${dark ? 'dark' : 'light'}');
              }
              await visible(tester, key('battle-return'));
              await tester.pumpAndSettle();
              expect(key('battle-return').hitTestable(), findsOneWidget);
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.runAsync(() => Future<void>.delayed(Duration.zero));
              await tester.pumpAndSettle();
            }
          }
        }
      }
    },
  );

  testWidgets(
    'confirmation and in-flow recovery synthetic captures in both themes',
    (tester) async {
      for (final dark in [false, true]) {
        final suffix = dark ? 'dark' : 'light';
        fixture.settings.setLanguage('fil');
        for (final waiting in [false, true]) {
          for (final scale in [1.0, 2.0]) {
            repo.resumeState = repo.current = activeState(waiting: waiting);
            await mount(
              tester,
              width: scale == 2 ? 320 : 390,
              scale: scale,
              dark: dark,
            );
            await tap(tester, 'battle-forfeit');
            expect(tester.takeException(), isNull);
            if (scale == 1) {
              await capture(
                tester,
                '${waiting ? 'cancel' : 'surrender'}-$suffix',
              );
            }
            await visible(tester, key('battle-confirm-exit'));
            await tester.pumpAndSettle();
            expect(key('battle-confirm-exit').hitTestable(), findsOneWidget);
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.runAsync(() => Future<void>.delayed(Duration.zero));
            await tester.pumpAndSettle();
          }
        }
        for (final scenario in [
          'missing-question',
          'disconnected',
          'request-error',
        ]) {
          repo.resumeState = repo.current = {
            ...activeState(),
            if (scenario == 'missing-question') 'question': null,
            if (scenario == 'disconnected') 'opponent_connected': false,
          };
          await mount(tester, dark: dark);
          if (scenario == 'request-error') {
            repo.readError = const BattleException('Synthetic request failure');
            repo.events.add(null);
            await tester.pumpAndSettle();
          }
          await tester.ensureVisible(find.byType(BattleRecoveryCard).last);
          await tester.pumpAndSettle();
          await capture(tester, '$scenario-$suffix');
          repo.readError = null;
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pumpAndSettle();
        }
      }
    },
  );
}
