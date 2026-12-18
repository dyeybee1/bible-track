import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bible_track/data/battle_repository.dart';
import 'package:bible_track/features/battle/battle_screen.dart';
import 'package:bible_track/features/battle/views/battle_selection_views.dart';
import 'package:bible_track/features/battle/widgets/battle_controls.dart';
import 'package:bible_track/settings_scope.dart';
import 'package:bible_track/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/library_fixture.dart';
import 'battle_screen_test.dart' show FakeBattleRepository;

class SelectionRepository extends FakeBattleRepository {
  Completer<Map<String, dynamic>>? movePending;
  @override
  Future<List<String>> eligibleBooks(
    String language,
    int questionCount,
  ) async => ['gen', '1sa', 'mat'];
  @override
  Future<Map<String, dynamic>> submitRps(String roomId, String choice) async {
    rpsCalls++;
    return movePending!.future;
  }
}

Map<String, dynamic> phase(String status, {String result = 'player_1'}) => {
  'room_id': 'synthetic-selection-room',
  'status': status,
  'language': 'en',
  'question_count': 5,
  'state_version': 1,
  'slot': 1,
  'current_rps_round': 1,
  'deadline_at': DateTime.now()
      .add(Duration(seconds: status == 'rps_reveal' ? 4 : 15))
      .toIso8601String(),
  'my_book_id': status == 'book_selection' ? null : '1sa',
  'my_random': false,
  'opponent_book_selected': true,
  'my_rps_submitted': false,
  'opponent_rps_submitted': false,
  if (status == 'rps_reveal') ...{
    'rps_result': result,
    'rps_winner_slot': result == 'draw'
        ? null
        : result == 'player_1'
        ? 1
        : 2,
    'my_rps_choice': 'paper',
    'opponent_rps_choice': result == 'draw' ? 'paper' : 'rock',
    'opponent_book_id': 'mat',
    'opponent_random': false,
    'selected_book_id': result == 'draw'
        ? null
        : result == 'player_1'
        ? '1sa'
        : 'mat',
  },
};

void main() {
  late LibraryFixture fixture;
  late SelectionRepository repo;
  final boundaryKey = GlobalKey();
  Finder key(String value) => find.byKey(ValueKey(value));
  setUpAll(() async {
    await loadLibraryFonts();
    for (final entry in {
      'BattleLora': 'Lora.ttf',
      'BattleSymbolsOutlined': 'BattleSymbolsOutlined.ttf',
    }.entries) {
      await (FontLoader(
        entry.key,
      )..addFont(rootBundle.load('assets/fonts/${entry.value}'))).load();
    }
  });
  setUp(() async {
    fixture = LibraryFixture();
    await fixture.init();
    fixture.settings.setLanguage('en');
    repo = SelectionRepository();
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
    // Capture the existing controller's first scheduled countdown update.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('CAPTURE_BATTLE_SELECTION')) return;
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('docs/bible_battle_stitch_phase3')
        ..createSync(recursive: true);
      await File(
        '${dir.path}/flutter-$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets(
    '120 actual screen configurations: language, theme, scale, width and reveal outcomes',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final width in [320.0, 390.0, 600.0]) {
        for (final scale in [1.0, 2.0]) {
          for (final dark in [false, true]) {
            for (final language in ['en', 'fil']) {
              for (final scenario in ['book', 'rps', 'win', 'lose', 'draw']) {
                fixture.settings.setLanguage(language);
                repo.resumeState = repo.current = phase(
                  switch (scenario) {
                    'book' => 'book_selection',
                    'rps' => 'rps_round',
                    _ => 'rps_reveal',
                  },
                  result: scenario == 'draw'
                      ? 'draw'
                      : scenario == 'lose'
                      ? 'player_2'
                      : 'player_1',
                );
                repo.current['language'] = language;
                await mount(tester, width: width, scale: scale, dark: dark);
                expect(
                  tester.takeException(),
                  isNull,
                  reason: '$width/$scale/$dark/$language/$scenario',
                );
                expect(key('battle-forfeit'), findsOneWidget);
                expect(repo.chooseCalls, 0);
                expect(repo.rpsCalls, 0);
                if (scenario == 'book') {
                  expect(find.byType(BattleBookView), findsOneWidget);
                  expect(
                    key('battle-confirm-book').hitTestable(),
                    findsOneWidget,
                  );
                }
                if (scenario == 'draw') {
                  expect(key('battle-rps-winning-book'), findsNothing);
                }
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
    'search and testament filters retain a draft and never submit it',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      repo.resumeState = repo.current = phase('book_selection');
      await mount(tester);
      await tester.tap(key('battle-book-gen'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<BattleSelectionTile>(key('battle-book-gen')).state,
        BattleSelectionState.draft,
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'New Testament'));
      await tester.pumpAndSettle();
      expect(key('battle-book-gen'), findsNothing);
      expect(key('battle-book-mat'), findsOneWidget);
      await tester.enterText(key('battle-book-search'), 'Exodus');
      await tester.pumpAndSettle();
      expect(find.text('No matching books.'), findsOneWidget);
      expect(repo.chooseCalls, 0);
      await tester.enterText(key('battle-book-search'), '');
      await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<BattleSelectionTile>(key('battle-book-gen')).state,
        BattleSelectionState.draft,
      );
      expect(repo.chooseCalls, 0);
    },
  );

  testWidgets(
    'RPS locks during submission, exposes failure and never reveals an opponent move early',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      repo.resumeState = repo.current = phase('rps_round');
      repo.movePending = Completer<Map<String, dynamic>>();
      await mount(tester);
      await tester.tap(key('battle-rps-rock'));
      await tester.pump();
      expect(repo.rpsCalls, 1);
      expect(
        tester.widget<BattleSelectionTile>(key('battle-rps-paper')).onPressed,
        isNull,
      );
      expect(find.byType(BattleRpsRevealView), findsNothing);
      repo.movePending!.completeError(
        const BattleException('Synthetic SQL failure'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Synthetic SQL failure'), findsOneWidget);
      expect(
        tester.widget<BattleSelectionTile>(key('battle-rps-rock')).onPressed,
        isNotNull,
      );
      expect(repo.rpsCalls, 1);
      expect(find.byType(BattleRpsView), findsOneWidget);
    },
  );
}
