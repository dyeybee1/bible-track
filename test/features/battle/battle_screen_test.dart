import 'dart:async';
import 'dart:io';

import 'package:bible_track/data/battle_repository.dart';
import 'package:bible_track/data/settings_controller.dart';
import 'package:bible_track/features/battle/battle_screen.dart';
import 'package:bible_track/features/battle/widgets/battle_controls.dart';
import 'package:bible_track/settings_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory tempDir;
  late SettingsController settings;
  late FakeBattleRepository repository;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('battle_ui_test');
    Hive.init(tempDir.path);
    settings = SettingsController(
      await Hive.openBox('battle_settings', bytes: Uint8List(0)),
    )..setLanguage('en');
    repository = FakeBattleRepository();
  });

  tearDown(() async {
    settings.dispose();
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  testWidgets('host setup is separate and creates a six-character share code', (
    tester,
  ) async {
    await tester.pumpWidget(
      SettingsScope(
        controller: settings,
        child: MaterialApp(home: BattleScreen(repository: repository)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('battle-create-room')), findsNothing);
    expect(find.byKey(const ValueKey('battle-room-code-input')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('battle-host')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('battle-question-count')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('battle-create-room')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('battle-create-room')));
    await tester.pumpAndSettle();
    expect(find.text('ABC234'), findsOneWidget);
    expect(find.byKey(const ValueKey('battle-copy-code')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Cancel room'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cancel room').hitTestable(), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 1000));
    await tester.pumpAndSettle();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    await tester.tap(find.byKey(const ValueKey('battle-copy-code')));
    await tester.pumpAndSettle();
    expect(find.text('Room code copied'), findsOneWidget);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    expect(repository.createCalls, 1);
  });

  testWidgets('player can choose, answer, and see the server reveal', (
    tester,
  ) async {
    repository.resumeState = _bookSelection();
    await tester.pumpWidget(
      SettingsScope(
        controller: settings,
        child: MaterialApp(home: BattleScreen(repository: repository)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('battle-confirm-book')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('battle-book-choice')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('battle-confirm-book')),
    );
    await tester.tap(find.byKey(const ValueKey('battle-confirm-book')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('battle-rps-rock')), findsOneWidget);
    expect(
      tester
          .widget<BattleSelectionTile>(
            find.byKey(const ValueKey('battle-rps-rock')),
          )
          .onPressed,
      isNotNull,
    );
    expect(repository.lastRandomChoice, isTrue);
    await tester.tap(find.byKey(const ValueKey('battle-rps-rock')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(repository.rpsCalls, 1);
    expect(repository.current['status'], 'rps_reveal');
    expect(find.byKey(const ValueKey('battle-rps-reveal')), findsOneWidget);
    expect(find.text('Rock · Genesis'), findsOneWidget);
    expect(find.text('Scissors · Exodus'), findsOneWidget);
    expect(find.text('Genesis', skipOffstage: false), findsWidgets);
    repository.current = {
      ..._state('question_open'),
      'question': {
        'number': 1,
        'prompt': 'Which option is correct?',
        'options': ['Answer A', 'Answer B'],
        'selected_option': null,
        'deadline_at': DateTime.now()
            .add(const Duration(seconds: 30))
            .toIso8601String(),
        'revealed': false,
      },
    };
    repository.events.add(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey('battle-answer-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Correct!'), findsOneWidget);
    expect(find.text('Revealed explanation'), findsOneWidget);
  });

  testWidgets(
    'unconfirmed book draft survives Realtime and locks after confirmation',
    (tester) async {
      repository.resumeState = {
        ..._bookSelection(),
        'state_version': 10,
        'opponent_book_selected': false,
      };
      final pending = Completer<Map<String, dynamic>>();
      repository.chooseCompleter = pending;
      await tester.pumpWidget(
        SettingsScope(
          controller: settings,
          child: MaterialApp(home: BattleScreen(repository: repository)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final confirm = find.byKey(const ValueKey('battle-confirm-book'));
      expect(tester.widget<BattleButton>(confirm).onPressed, isNull);
      await tester.ensureVisible(find.byKey(const ValueKey('battle-book-gen')));
      await tester.tap(find.byKey(const ValueKey('battle-book-gen')));
      await tester.pumpAndSettle();

      repository.setState({
        ..._bookSelection(),
        'state_version': 10,
        'opponent_book_selected': false,
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Genesis'), findsOneWidget);

      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pump();
      expect(find.text('Confirming…'), findsOneWidget);
      expect(tester.widget<BattleButton>(confirm).onPressed, isNull);
      await tester.tap(confirm); // disabled while the first request is pending
      expect(repository.chooseCalls, 1);

      pending.complete({
        ..._bookSelection(),
        'my_book_id': 'gen',
        'my_random': false,
        'opponent_book_selected': false,
        'state_version': 11,
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Waiting for your opponent…'), findsOneWidget);
      expect(find.text('Genesis'), findsOneWidget);
      expect(tester.widget<BattleButton>(confirm).onPressed, isNull);
      expect(repository.chooseCalls, 1);
    },
  );

  testWidgets('confirmed selection is restored after reconnect', (
    tester,
  ) async {
    repository.resumeState = {
      ..._bookSelection(),
      'my_book_id': 'gen',
      'my_random': false,
      'opponent_book_selected': false,
      'state_version': 14,
    };
    await tester.pumpWidget(
      SettingsScope(
        controller: settings,
        child: MaterialApp(home: BattleScreen(repository: repository)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Genesis'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);
    expect(
      tester
          .widget<BattleSelectionTile>(
            find.byKey(const ValueKey('battle-book-choice')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<BattleButton>(
            find.byKey(const ValueKey('battle-confirm-book')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('authoritative both-confirmed response advances to RPS', (
    tester,
  ) async {
    repository.resumeState = {
      ..._bookSelection(),
      'state_version': 20,
      'opponent_book_selected': false,
    };
    repository.chooseResponse = {
      ..._state('rps_round'),
      'state_version': 22,
      'my_book_id': 'gen',
      'my_random': false,
      'opponent_book_selected': true,
    };
    await tester.pumpWidget(
      SettingsScope(
        controller: settings,
        child: MaterialApp(home: BattleScreen(repository: repository)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.ensureVisible(find.byKey(const ValueKey('battle-book-gen')));
    await tester.tap(find.byKey(const ValueKey('battle-book-gen')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('battle-confirm-book')),
    );
    await tester.tap(find.byKey(const ValueKey('battle-confirm-book')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('battle-rps-rock')), findsOneWidget);
    expect(repository.chooseCalls, 1);
  });

  testWidgets('resumed match renders the server question reveal', (
    tester,
  ) async {
    repository.resumeState = {
      ..._state('question_reveal'),
      'question': {
        'number': 1,
        'prompt': 'Which option is correct?',
        'options': ['Answer A', 'Answer B'],
        'selected_option': 0,
        'revealed': true,
        'is_correct': true,
        'explanation': 'Revealed explanation',
      },
    };
    await tester.pumpWidget(
      SettingsScope(
        controller: settings,
        child: MaterialApp(home: BattleScreen(repository: repository)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Which option is correct?'), findsOneWidget);
    expect(find.text('Correct!'), findsOneWidget);
    expect(find.text('Revealed explanation'), findsOneWidget);
  });

  testWidgets('guest sees sign-in gate without Battle requests', (
    tester,
  ) async {
    repository.signedIn = false;
    await tester.pumpWidget(
      SettingsScope(
        controller: settings,
        child: MaterialApp(home: BattleScreen(repository: repository)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign in to play Bible Battle.'), findsOneWidget);
    expect(repository.createCalls, 0);
  });

  testWidgets(
    'join screen accepts new six-character and legacy 12-character codes',
    (tester) async {
      await tester.pumpWidget(
        SettingsScope(
          controller: settings,
          child: MaterialApp(home: BattleScreen(repository: repository)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('battle-join')));
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('battle-room-code-input'));
      await tester.enterText(input, 'ABC234');
      await tester.pump();
      expect(
        tester
            .widget<BattleButton>(
              find.byKey(const ValueKey('battle-join-room')),
            )
            .onPressed,
        isNotNull,
      );
      await tester.enterText(input, 'ABCDEFGH2345');
      await tester.pump();
      expect(
        tester
            .widget<BattleButton>(
              find.byKey(const ValueKey('battle-join-room')),
            )
            .onPressed,
        isNotNull,
      );
    },
  );
}

Map<String, dynamic> _state(String status) => {
  'room_id': 'room-1',
  'status': status,
  'language': 'en',
  'question_count': 5,
  'current_question_no':
      status == 'question_open' || status == 'question_reveal' ? 1 : null,
  'current_rps_round': status == 'rps_round' ? 1 : null,
  'result_outcome': null,
  'deadline_at': DateTime.now()
      .add(const Duration(seconds: 30))
      .toIso8601String(),
  'slot': 1,
  'my_book_id': null,
  'my_random': false,
  'opponent_book_selected': status != 'waiting_for_player',
  'my_rps_submitted': false,
  'scores': {'player1': 0, 'player2': 0},
  'state_version': 1,
};

Map<String, dynamic> _bookSelection() => _state('book_selection');

class FakeBattleRepository implements BattleRepository {
  bool signedIn = true;
  int createCalls = 0;
  int rpsCalls = 0;
  int chooseCalls = 0;
  bool lastRandomChoice = false;
  Completer<Map<String, dynamic>>? chooseCompleter;
  Map<String, dynamic>? chooseResponse;
  Map<String, dynamic>? resumeState;
  final events = StreamController<void>.broadcast();
  Map<String, dynamic> current = _state('waiting_for_player');

  @override
  bool get isSignedIn => signedIn;
  @override
  Future<List<String>> eligibleBooks(
    String language,
    int questionCount,
  ) async => ['gen'];
  @override
  Future<BattleRoomCreation> createRoom(
    String language,
    int questionCount,
  ) async {
    createCalls++;
    current = {..._state('waiting_for_player'), 'room_code': 'ABC234'};
    return BattleRoomCreation(roomId: 'room-1', code: 'ABC234', state: current);
  }

  @override
  Future<Map<String, dynamic>> joinRoom(String code) async => current;
  @override
  Future<Map<String, dynamic>> getState(String roomId) async => current;
  @override
  Future<Map<String, dynamic>> resumeRoom() async => resumeState == null
      ? {'active': false}
      : {...resumeState!, 'active': true};
  @override
  Future<Map<String, dynamic>> getMyStats() async => const {
    'matches_played': 0,
    'wins': 0,
    'draws': 0,
    'losses': 0,
    'correct_answers': 0,
  };
  @override
  Future<List<Map<String, dynamic>>> getLeaderboard({int limit = 10}) async =>
      const [];
  @override
  Future<Map<String, dynamic>> chooseBook(
    String roomId, {
    String? bookId,
    required bool random,
  }) async {
    chooseCalls++;
    lastRandomChoice = random;
    if (chooseCompleter != null) return chooseCompleter!.future;
    current =
        chooseResponse ??
        {..._state('rps_round'), 'my_book_id': bookId, 'my_random': random};
    return current;
  }

  @override
  Future<Map<String, dynamic>> submitRps(String roomId, String choice) async {
    rpsCalls++;
    current = {
      ..._state('rps_reveal'),
      'my_rps_choice': 'rock',
      'opponent_rps_choice': 'scissors',
      'rps_result': 'player_1',
      'rps_winner_slot': 1,
      'my_book_id': 'gen',
      'opponent_book_id': 'exo',
      'selected_book_id': 'gen',
    };
    return current;
  }

  @override
  Future<Map<String, dynamic>> submitAnswer(
    String roomId,
    int questionNumber,
    int option,
  ) async {
    current = {
      ..._state('question_reveal'),
      'scores': {'player1': 1, 'player2': 0},
      'question': {
        'number': 1,
        'prompt': 'Which option is correct?',
        'options': ['Answer A', 'Answer B'],
        'selected_option': option,
        'deadline_at': DateTime.now()
            .add(const Duration(seconds: 30))
            .toIso8601String(),
        'revealed': true,
        'is_correct': true,
        'explanation': 'Revealed explanation',
      },
    };
    return current;
  }

  @override
  Future<Map<String, dynamic>> heartbeat(String roomId) async => current;
  @override
  Future<Map<String, dynamic>> forfeit(String roomId) async => current;
  @override
  Stream<void> watchRoom(String roomId) => events.stream;
  @override
  Future<void> stopWatching() async {}

  void setState(Map<String, dynamic> value) {
    current = value;
    events.add(null);
  }
}
