import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bible_track/data/battle_repository.dart';
import 'package:bible_track/features/battle/battle_screen.dart';
import 'package:bible_track/features/battle/views/battle_result_views.dart';
import 'package:bible_track/features/battle/theme/battle_theme.dart';
import 'package:bible_track/features/battle/views/battle_lobby_views.dart';
import 'package:bible_track/features/battle/views/battle_selection_views.dart';
import 'package:bible_track/features/battle/widgets/battle_controls.dart';
import 'package:bible_track/features/battle/widgets/battle_frame.dart';
import 'package:bible_track/features/battle/widgets/battle_navigation.dart';
import 'package:bible_track/features/home/home_shell.dart';
import 'package:bible_track/settings_scope.dart';
import 'package:bible_track/theme/app_theme.dart';
import 'package:bible_track/widgets/floating_pill_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/library_fixture.dart';
import 'battle_screen_test.dart' show FakeBattleRepository;

/// Synthetic data enters through the actual repository interface and screen.
class LobbyRepository extends FakeBattleRepository {
  Completer<BattleRoomCreation>? createPending;
  Completer<Map<String, dynamic>>? joinPending, cancelPending, statsPending;
  Object? failure, statsFailure;
  int joinCalls = 0, cancelCalls = 0, resumeCalls = 0;
  String? requestedLanguage, requestedCode;
  int? requestedCount;
  Map<String, dynamic> stats = {
    'wins': 4,
    'matches_played': 7,
    'correct_answers': 24,
  };
  List<Map<String, dynamic>> rankings = [
    {'username': 'Fixture Alpha', 'wins': 8, 'correct_answers': 38},
    {'username': 'Fixture Beta', 'wins': 6, 'correct_answers': 31},
    {'username': 'Fixture Gamma', 'wins': 5, 'correct_answers': 27},
  ];
  @override
  Future<Map<String, dynamic>> resumeRoom() {
    resumeCalls++;
    return super.resumeRoom();
  }

  @override
  Future<Map<String, dynamic>> getMyStats() async {
    if (statsFailure != null) throw statsFailure!;
    return statsPending == null ? stats : statsPending!.future;
  }

  @override
  Future<List<Map<String, dynamic>>> getLeaderboard({int limit = 10}) async =>
      rankings;
  @override
  Future<BattleRoomCreation> createRoom(
    String language,
    int questionCount,
  ) async {
    createCalls++;
    requestedLanguage = language;
    requestedCount = questionCount;
    if (failure != null) throw failure!;
    if (createPending != null) return createPending!.future;
    current = waiting(language: language, count: questionCount);
    return BattleRoomCreation(roomId: 'room-1', code: 'ABC234', state: current);
  }

  @override
  Future<Map<String, dynamic>> joinRoom(String code) async {
    joinCalls++;
    requestedCode = code;
    if (failure != null) throw failure!;
    return joinPending == null ? current : joinPending!.future;
  }

  @override
  Future<Map<String, dynamic>> forfeit(String roomId) async {
    cancelCalls++;
    if (failure != null) throw failure!;
    return cancelPending == null
        ? {...current, 'status': 'expired'}
        : cancelPending!.future;
  }

  @override
  Future<Map<String, dynamic>> getState(String roomId) async {
    if (failure != null) throw failure!;
    return current;
  }
}

Map<String, dynamic> waiting({String language = 'fil', int count = 5}) => {
  'room_id': 'room-1',
  'room_code': 'ABC234',
  'status': 'waiting_for_player',
  'slot': 1,
  'language': language,
  'question_count': count,
  'state_version': 1,
  'my_connected': true,
  'opponent_connected': false,
};

void main() {
  late LibraryFixture fixture;
  late LobbyRepository repo;
  final captureKey = GlobalKey();
  Finder key(String value) => find.byKey(ValueKey(value));
  setUpAll(() async {
    await loadLibraryFonts();
    for (final (family, path) in [
      ('BattleLora', 'assets/fonts/Lora.ttf'),
      ('BattleSymbolsOutlined', 'assets/fonts/BattleSymbolsOutlined.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  setUp(() async {
    fixture = LibraryFixture();
    await fixture.init();
    fixture.settings.markSpinHintSeen();
    repo = LobbyRepository();
  });
  tearDown(() async {
    await fixture.dispose();
    await repo.events.close();
  });

  Future<void> mount(
    WidgetTester tester, {
    bool shell = false,
    bool dark = false,
    double scale = 1,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: captureKey,
        child: shell
            ? fixture.app(
                battleRepository: repo,
                dark: dark,
                scale: scale,
                reduceMotion: true,
                padding: padding,
              )
            : SettingsScope(
                controller: fixture.settings,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: dark ? darkTheme : lightTheme,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: TextScaler.linear(scale),
                      disableAnimations: true,
                      padding: padding,
                    ),
                    child: child!,
                  ),
                  home: BattleScreen(repository: repo),
                ),
              ),
      ),
    );
    await tester.pumpAndSettle();
    if (shell) {
      await tester.tap(key('floating-nav-item-2'));
      await tester.pumpAndSettle();
    }
  }

  Future<void> tap(WidgetTester tester, String value) async {
    final target = key(value);
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('CAPTURE_BATTLE_LOBBY')) return;
    await tester.runAsync(() async {
      final boundary =
          captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final img = await boundary.toImage();
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('docs/bible_battle_stitch_phase2')
        ..createSync(recursive: true);
      await File(
        '${dir.path}/flutter-$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      img.dispose();
    });
  }

  Future<void> unmount(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  testWidgets(
    'host choices change summary without creating; one pending creation owns navigation',
    (tester) async {
      libraryPhone(tester);
      fixture.settings.setLanguage('en');
      await mount(tester, shell: true);
      await tap(tester, 'battle-host');
      expect(find.byType(FloatingPillNav), findsNothing);
      expect(find.byType(BattleNavigation), findsNothing);
      expect(repo.createCalls, 0);
      await tap(tester, 'battle-count-15');
      await tap(tester, 'battle-language-fil');
      expect(find.text('15 questions · Filipino'), findsOneWidget);
      expect(repo.createCalls, 0);
      repo.createPending = Completer<BattleRoomCreation>();
      await tap(tester, 'battle-create-room');
      await tap(tester, 'battle-create-room');
      expect(repo.createCalls, 1);
      expect(repo.requestedCount, 15);
      expect(repo.requestedLanguage, 'fil');
      expect(
        tester.widget<BattleButton>(key('battle-create-room')).pending,
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BattleHostView), findsOneWidget);
      repo.createPending!.complete(
        BattleRoomCreation(
          roomId: 'room-1',
          code: 'ABC234',
          state: waiting(count: 15),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BattleWaitingView), findsOneWidget);
      expect(find.text('ABC234'), findsOneWidget);
      expect(repo.resumeCalls, 1);
      await unmount(tester);
    },
  );

  testWidgets(
    'clipboard paste normalizes alphabet; both code lengths submit once; errors retain details',
    (tester) async {
      libraryPhone(tester);
      fixture.settings.setLanguage('en');
      var clipboard = '  abc234 io01!  ';
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.getData') return {'text': clipboard};
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await mount(tester);
      await tap(tester, 'battle-join');
      await tap(tester, 'battle-paste-code');
      expect(
        tester
            .widget<TextField>(key('battle-room-code-input'))
            .controller!
            .text,
        'ABC234',
      );
      expect(
        tester.widget<BattleButton>(key('battle-join-room')).onPressed,
        isNotNull,
      );
      await tester.enterText(key('battle-room-code-input'), 'abc');
      await tester.pumpAndSettle();
      expect(
        tester.widget<BattleButton>(key('battle-join-room')).onPressed,
        isNull,
      );
      clipboard = 'abcdefgh2345';
      await tap(tester, 'battle-paste-code');
      expect(
        tester
            .widget<TextField>(key('battle-room-code-input'))
            .controller!
            .text,
        'ABCDEFGH2345',
      );
      repo.failure = StateError('SQL 42883: function resolution failed');
      await tap(tester, 'battle-join-room');
      expect(find.textContaining('SQL 42883'), findsOneWidget);
      expect(find.textContaining('network failure'), findsNothing);
      expect(repo.requestedCode, 'ABCDEFGH2345');
      repo.failure = null;
      repo.joinPending = Completer<Map<String, dynamic>>();
      await tester.enterText(key('battle-room-code-input'), 'ABC234');
      await tester.pumpAndSettle();
      await tap(tester, 'battle-join-room');
      await tap(tester, 'battle-join-room');
      expect(repo.joinCalls, 2); // one failed request, one pending request
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BattleJoinView), findsOneWidget);
      repo.joinPending!.complete(waiting());
      await tester.pumpAndSettle();
      await tap(tester, 'battle-copy-code');
      expect(copied, 'ABC234');
      expect(find.text('Room code copied'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets(
    'waiting cancels only after confirmation; pending blocks duplicates; terminal return restores shell',
    (tester) async {
      libraryPhone(tester);
      fixture.settings.setLanguage('en');
      repo.resumeState = repo.current = waiting();
      await mount(tester, shell: true);
      expect(find.byType(BattleNavigation), findsNothing);
      expect(find.text('In the room'), findsOneWidget);
      expect(find.textContaining('online'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BattleSurrenderDialog), findsOneWidget);
      expect(repo.cancelCalls, 0);
      await tester.tap(find.byKey(const ValueKey('battle-stay')));
      await tester.pumpAndSettle();
      expect(repo.cancelCalls, 0);
      await tap(tester, 'battle-forfeit');
      repo.cancelPending = Completer<Map<String, dynamic>>();
      await tester.tap(find.byKey(const ValueKey('battle-confirm-exit')));
      await tester.pumpAndSettle();
      await tap(tester, 'battle-forfeit');
      expect(repo.cancelCalls, 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BattleSurrenderDialog), findsNothing);
      repo.cancelPending!.complete({...waiting(), 'status': 'expired'});
      await tester.pumpAndSettle();
      expect(find.text('The room expired'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('battle-return')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(BattleHomeView), findsOneWidget);
      expect(find.byType(BattleNavigation), findsOneWidget);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(repo.resumeCalls, 1);
      await unmount(tester);
    },
  );

  testWidgets(
    'waiting renders authoritative settings and advances only on server state',
    (tester) async {
      libraryPhone(tester);
      fixture.settings.setLanguage('en');
      repo.resumeState = repo.current = waiting(language: 'en', count: 10);
      await mount(tester);
      expect(find.text('10 questions · English'), findsOneWidget);
      expect(find.text('Start match'), findsNothing);
      expect(find.byKey(const ValueKey('battle-book-choice')), findsNothing);
      repo.setState({
        ...waiting(language: 'en', count: 10),
        'status': 'book_selection',
        'state_version': 2,
      });
      await tester.pumpAndSettle();
      expect(key('battle-book-choice'), findsOneWidget);
      expect(find.byType(BattleTheme), findsOneWidget);
      expect(find.byType(BattleBookView), findsOneWidget);
      expect(key('battle-confirm-book'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets(
    'home preserves backend ordering, unknown totals, empty/error and expansion states',
    (tester) async {
      libraryPhone(tester);
      fixture.settings.setLanguage('en');
      repo.stats = {'wins': 0};
      repo.rankings = [
        {'username': 'Second by name', 'wins': 2},
        {'username': 'First by name', 'wins': 1},
      ];
      await mount(tester);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Second by name')).dy,
        lessThan(tester.getTopLeft(find.text('First by name')).dy),
      );
      await tap(tester, 'battle-leaderboard-toggle');
      expect(find.text('Second by name'), findsNothing);
      await unmount(tester);
      repo.rankings = [];
      repo.statsFailure = StateError('stats unavailable');
      await mount(tester);
      expect(find.textContaining('stats unavailable'), findsOneWidget);
      repo.statsFailure = null;
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('No player records yet.'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets(
    'Battle back restores navigation; Books/Leaderboard theme and mounted screen stay intact',
    (tester) async {
      libraryPhone(tester);
      await mount(tester, shell: true);
      final element = tester.element(find.byType(BattleScreen));
      await tap(tester, 'battle-join');
      await tap(tester, 'battle-setup-back');
      expect(find.byType(BattleNavigation), findsOneWidget);
      await tester.tap(key('floating-nav-item-0'));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingPillNav), findsOneWidget);
      expect(find.byType(BattleNavigation), findsNothing);
      final navContext = tester.element(find.byType(FloatingPillNav));
      expect(
        Theme.of(navContext).colorScheme.primary,
        lightTheme.colorScheme.primary,
      );
      await tester.tap(key('floating-nav-item-1'));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingPillNav), findsOneWidget);
      await tester.tap(key('floating-nav-item-2'));
      await tester.pumpAndSettle();
      expect(tester.element(find.byType(BattleScreen)), same(element));
      expect(repo.resumeCalls, 1);
      await unmount(tester);
    },
  );

  testWidgets(
    'pending initial records display loading without invented zero totals',
    (tester) async {
      libraryPhone(tester);
      fixture.settings.setLanguage('en');
      repo.statsPending = Completer<Map<String, dynamic>>();
      await mount(tester);
      expect(find.text('Opening Bible Battle…'), findsOneWidget);
      expect(find.text('0'), findsNothing);
      repo.statsPending!.complete({});
      await tester.pumpAndSettle();
      expect(find.text('—'), findsNWidgets(3));
      await unmount(tester);
    },
  );

  testWidgets(
    'keyboard and safe areas leave short join footer reachable; native keyboard activates back',
    (tester) async {
      libraryPhone(tester, const Size(320, 640));
      fixture.settings.setLanguage('en');
      await mount(
        tester,
        scale: 2,
        padding: const EdgeInsets.only(top: 24, bottom: 20),
      );
      await tap(tester, 'battle-join');
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        key('battle-room-code-input'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(key('battle-room-code-input'), 'ABC234');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        key('battle-join-room'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(key('battle-join-room'));
      await tester.pumpAndSettle();
      expect(key('battle-join-room').hitTestable(), findsOneWidget);
      expect(
        tester.getRect(key('battle-join-room')).bottom,
        lessThanOrEqualTo(640 - 280 - 20),
      );
      expect(tester.takeException(), isNull);
      await unmount(tester);
    },
  );

  testWidgets(
    'integrated selection semantics, tap targets and keyboard focus',
    (tester) async {
      libraryPhone(tester);
      fixture.settings.setLanguage('en');
      final semantics = tester.ensureSemantics();
      await mount(tester, shell: true);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tap(tester, 'battle-host');
      final count = find
          .descendant(
            of: key('battle-count-5'),
            matching: find.byType(Semantics),
          )
          .first;
      expect(tester.widget<Semantics>(count).properties.selected, isTrue);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(BattleHomeView), findsOneWidget);
      await tap(tester, 'battle-join');
      await tester.ensureVisible(key('battle-room-code-input'));
      await tester.enterText(key('battle-room-code-input'), 'ABC234');
      await tester.pumpAndSettle();
      final inputSemantics = tester.getSemantics(key('battle-room-code-input'));
      expect(inputSemantics.getSemanticsData().label, contains('Room code'));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
      await unmount(tester);
    },
  );

  testWidgets(
    'join server categories retain details and allow explicit retry',
    (tester) async {
      libraryPhone(tester);
      fixture.settings.setLanguage('en');
      await mount(tester);
      await tap(tester, 'battle-join');
      await tester.enterText(key('battle-room-code-input'), 'ABC234');
      await tester.pumpAndSettle();
      for (final message in [
        'invalid_code',
        'room_unavailable',
        '42501 authorization denied',
        'SQL 42883 missing function',
      ]) {
        repo.failure = BattleException(message);
        await tap(tester, 'battle-join-room');
        expect(find.textContaining(message), findsOneWidget);
        expect(
          tester.widget<BattleButton>(key('battle-join-room')).pending,
          isFalse,
        );
        expect(
          tester.widget<BattleButton>(key('battle-join-room')).onPressed,
          isNotNull,
        );
      }
      expect(repo.joinCalls, 4);
      repo.failure = null;
      repo.current = waiting();
      await tap(tester, 'battle-join-room');
      expect(find.byType(BattleWaitingView), findsOneWidget);
      expect(repo.joinCalls, 5);
      await unmount(tester);
    },
  );

  testWidgets(
    'legacy waiting code stays complete; clipboard failure is visible',
    (tester) async {
      libraryPhone(tester, const Size(320, 640));
      fixture.settings.setLanguage('en');
      repo.resumeState = {...waiting(), 'room_code': 'ABCDEFGH2345'};
      await mount(tester, scale: 2);
      expect(
        tester.widget<SelectableText>(key('battle-visible-room-code')).data,
        'ABCDEFGH2345',
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            throw PlatformException(code: 'clipboard_denied');
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tap(tester, 'battle-copy-code');
      expect(find.textContaining('clipboard_denied'), findsOneWidget);
      expect(find.text('Room code copied'), findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    },
  );

  for (final width in [320.0, 360.0, 390.0, 430.0, 768.0, 1280.0]) {
    for (final scale in [1.0, 1.3, 1.6, 2.0]) {
      for (final language in ['en', 'fil']) {
        for (final dark in [false, true]) {
          testWidgets(
            'four integrated views $width scale=$scale $language dark=$dark',
            (tester) async {
              libraryPhone(tester, Size(width, 884));
              fixture.settings.setLanguage(language);
              repo.rankings = [
                {
                  'username': language == 'fil'
                      ? 'Mahabang pangalan ng manlalaro para sa pagsusuri'
                      : 'A very long player display name for layout verification',
                  'wins': 12345,
                  'correct_answers': 98765,
                },
              ];
              await mount(tester, shell: true, dark: dark, scale: scale);
              Future<void> check() async {
                final frame = find.byType(BattleFrame);
                expect(frame, findsOneWidget);
                final scroll = find
                    .descendant(of: frame, matching: find.byType(Scrollable))
                    .first;
                for (var i = 0; i < 8; i++) {
                  await tester.drag(scroll, const Offset(0, -500));
                  await tester.pumpAndSettle();
                  expect(tester.takeException(), isNull);
                }
                final box = find.descendant(
                  of: frame,
                  matching: find.byType(CustomScrollView),
                );
                expect(tester.getSize(box).width, lessThanOrEqualTo(448));
                for (final paragraph
                    in tester.renderObjectList<RenderParagraph>(
                      find.byType(RichText),
                    )) {
                  expect(
                    paragraph.didExceedMaxLines,
                    isFalse,
                    reason: paragraph.text.toPlainText(),
                  );
                }
                if (find.byType(BattleNavigation).evaluate().isNotEmpty) {
                  expect(
                    tester.getRect(key('battle-ranking-0')).bottom,
                    lessThan(tester.getRect(find.byType(BattleNavigation)).top),
                  );
                  for (var tab = 0; tab < 3; tab++) {
                    expect(
                      tester
                          .getSize(key('floating-nav-item-$tab'))
                          .shortestSide,
                      greaterThanOrEqualTo(48),
                    );
                  }
                }
                await tester.drag(scroll, const Offset(0, 10000));
                await tester.pumpAndSettle();
              }

              await check();
              await tap(tester, 'battle-host');
              await check();
              await tap(tester, 'battle-setup-back');
              await tap(tester, 'battle-join');
              await check();
              await tap(tester, 'battle-setup-back');
              await tap(tester, 'battle-host');
              await tap(tester, 'battle-create-room');
              await check();
              expect(find.byType(BattleWaitingView), findsOneWidget);
              await unmount(tester);
            },
          );
        }
      }
    }
  }

  for (final dark in [false, true]) {
    testWidgets('actual integrated screenshot review states dark=$dark', (
      tester,
    ) async {
      libraryPhone(tester, const Size(390, 884));
      fixture.settings.setLanguage('fil');
      final suffix = dark ? 'dark' : 'light';
      final oldShadows = debugDisableShadows;
      debugDisableShadows = false;
      addTearDown(() => debugDisableShadows = oldShadows);
      await mount(tester, shell: true, dark: dark);
      await capture(tester, 'home-$suffix');
      await tap(tester, 'battle-host');
      await capture(tester, 'host-$suffix');
      repo.createPending = Completer<BattleRoomCreation>();
      await tap(tester, 'battle-create-room');
      await capture(tester, 'host-pending-$suffix');
      repo.createPending!.completeError(StateError('fixture_create_rejected'));
      await tester.pumpAndSettle();
      await capture(tester, 'host-error-$suffix');
      await tap(tester, 'battle-setup-back');
      await tap(tester, 'battle-join');
      await capture(tester, 'join-$suffix');
      await tester.enterText(key('battle-room-code-input'), 'ABC');
      await tester.pumpAndSettle();
      await capture(tester, 'join-validation-$suffix');
      await tester.enterText(key('battle-room-code-input'), 'ABC234');
      await tester.pumpAndSettle();
      repo.failure = StateError('room_unavailable');
      await tap(tester, 'battle-join-room');
      await capture(tester, 'join-error-$suffix');
      repo.failure = null;
      repo.current = waiting();
      await tap(tester, 'battle-join-room');
      await capture(tester, 'waiting-$suffix');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (_) async => null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tap(tester, 'battle-copy-code');
      await capture(tester, 'waiting-copied-$suffix');
      repo.failure = StateError('fixture_sync_failed');
      repo.events.add(null);
      await tester.pumpAndSettle();
      await capture(tester, 'waiting-error-$suffix');
      repo.failure = null;
      await tap(tester, 'battle-forfeit');
      repo.cancelPending = Completer<Map<String, dynamic>>();
      await tester.tap(find.byKey(const ValueKey('battle-confirm-exit')));
      await tester.pumpAndSettle();
      await capture(tester, 'waiting-cancel-pending-$suffix');
      repo.cancelPending!.complete({...waiting(), 'status': 'expired'});
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('battle-return')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      repo.rankings = [];
      await unmount(tester);
      repo.resumeState = null;
      await mount(tester, shell: true, dark: dark);
      await capture(tester, 'home-empty-$suffix');
      await unmount(tester);
      debugDisableShadows = oldShadows;
    });
  }
}
