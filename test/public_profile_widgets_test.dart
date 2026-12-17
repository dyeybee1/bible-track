import 'dart:async';
import 'dart:typed_data';

import 'package:bible_track/data/account_controller.dart';
import 'package:bible_track/data/auth_service.dart';
import 'package:bible_track/data/books_data.dart';
import 'package:bible_track/data/cloud_repository.dart';
import 'package:bible_track/data/progress_controller.dart';
import 'package:bible_track/data/public_profile.dart';
import 'package:bible_track/data/quiz_repository.dart';
import 'package:bible_track/data/settings_controller.dart';
import 'package:bible_track/features/books/chapter_screen.dart';
import 'package:bible_track/features/leaderboard/leaderboard_screen.dart';
import 'package:bible_track/features/profile/profile_screen.dart';
import 'package:bible_track/features/profile/profile_sections.dart';
import 'package:bible_track/features/profile/public_profile_screen.dart';
import 'package:bible_track/features/rank/rank_cards.dart';
import 'package:bible_track/features/rank/star_change_screen.dart';
import 'package:bible_track/features/settings/settings_screen.dart';
import 'package:bible_track/settings_scope.dart';
import 'package:bible_track/theme/app_theme.dart';
import 'package:bible_track/widgets/star_progress.dart';
import 'package:bible_track/widgets/profile_access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _User implements AuthIdentity {
  @override
  String get uid => '123e4567-e89b-42d3-a456-426614174000';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth implements AuthService {
  @override
  AuthIdentity get currentUser => _User();
  @override
  Stream<AuthIdentity?> get authChanges => const Stream<AuthIdentity?>.empty();
  @override
  Future<void> init() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Cloud implements CloudRepository {
  Future<PublicProfile?> Function(String) load = (_) async => null;
  final reads = <String>[];
  List<Map<String, dynamic>> rows = [];
  @override
  Future<PublicProfile?> fetchPublicProfile(String uid) {
    reads.add(uid);
    return load(uid);
  }

  @override
  Stream<List<Map<String, dynamic>>> leaderboardStream({int limit = 50}) =>
      Stream.value(rows);
  @override
  Future<int?> fetchOwnRank(String uid, int myChaptersRead) async => 1;
  @override
  Future<List<Map<String, dynamic>>?> fetchBookFinishers(
    String bookId, {
    int limit = 50,
  }) async => rows;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late ProgressController progress;
  late SettingsController settings;
  late AccountController account;
  late _Cloud cloud;

  setUp(() async {
    progress = ProgressController(await Hive.openBox('p', bytes: Uint8List(0)));
    settings = SettingsController(await Hive.openBox('s', bytes: Uint8List(0)));
    settings.setLanguage('en');
    settings.setUsername('My name');
    cloud = _Cloud();
    account = AccountController(
      auth: _Auth(),
      cloud: cloud,
      progress: progress,
      settings: settings,
      box: await Hive.openBox('a', bytes: Uint8List(0)),
    );
    await account.start();
  });
  tearDown(() async {
    account.dispose();
    progress.dispose();
    settings.dispose();
    await Hive.close();
  });

  Widget app(Widget home) => SettingsScope(
    controller: settings,
    child: MaterialApp(
      theme: lightTheme,
      builder: (context, child) => ProfileAccess(
        profileBuilder: (_) => ProfileScreen(progress: progress),
        settingsBuilder: (_) => SettingsScreen(account: account),
        child: child!,
      ),
      home: home,
    ),
  );
  PublicProfile profile() => PublicProfile(
    uid: 'other',
    username: 'Another reader',
    chaptersRead: totalChaptersInBible + 245,
    maxStars: totalChaptersInBible + 500,
    timesCompleted: 1,
    chaptersCycle: 245,
    completedBooks: 3,
    updatedAt: DateTime.now().subtract(const Duration(hours: 2)),
  );

  testWidgets(
    'public profile loads once and uses the shared read-only details',
    (tester) async {
      final pending = Completer<PublicProfile?>();
      cloud.load = (_) => pending.future;
      await tester.pumpWidget(
        app(PublicProfileScreen(uid: 'other', cloud: cloud)),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      pending.complete(profile());
      await tester.pumpAndSettle();
      expect(find.byType(ProfileDetails), findsOneWidget);
      expect(find.byType(ProfileStatsSection), findsOneWidget);
      expect(find.byType(CurrentRankCard), findsOneWidget);
      expect(find.byType(HighestRankCard), findsOneWidget);
      expect(
        find.text('${totalChaptersInBible + 245 - 136} stars'),
        findsOneWidget,
      );
      expect(find.byType(StarChangeScreen), findsNothing);
      expect(find.text('Another reader'), findsOneWidget);
      expect(find.text('3/${allBooks.length}'), findsOneWidget);
      expect(find.text('245/$totalChaptersInBible'), findsOneWidget);
      expect(find.text('1 time'), findsOneWidget);
      final stats = find.byType(ProfileStatsSection);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.descendant(
                of: stats,
                matching: find.byType(LinearProgressIndicator),
              ),
            )
            .value,
        closeTo(245 / totalChaptersInBible, 0.00001),
      );
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Start over'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Last updated: 2 hours ago'),
        200,
      );
      expect(find.text('Last updated: 2 hours ago'), findsOneWidget);
      settings.setLanguage('fil');
      await tester.pumpAndSettle();
      expect(find.text('Huling update: 2 oras ang nakalipas'), findsOneWidget);
      expect(cloud.reads, ['other']);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('finite public ranks use four stars and localize the new tier', (
    tester,
  ) async {
    cloud.load = (_) async => PublicProfile(
      uid: 'other',
      username: 'Another reader',
      chaptersRead: 97,
      maxStars: 117,
      timesCompleted: 0,
      chaptersCycle: 97,
      completedBooks: 1,
      updatedAt: null,
    );
    await tester.pumpWidget(
      app(PublicProfileScreen(uid: 'other', cloud: cloud)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mystic I'), findsOneWidget);
    expect(find.text('Sage V'), findsOneWidget);
    final stars = find.byType(StarProgress);
    expect(
      find.descendant(of: stars, matching: find.byIcon(Icons.star_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: stars,
        matching: find.byIcon(Icons.star_outline_rounded),
      ),
      findsNWidgets(3),
    );
    expect(
      find.descendant(
        of: stars,
        matching: find.byType(LinearProgressIndicator),
      ),
      findsNothing,
    );
    expect(find.byType(StarChangeScreen), findsNothing);
    settings.setLanguage('fil');
    await tester.pumpAndSettle();
    expect(find.text('Mystic I'), findsOneWidget);
    expect(find.text('Sage V'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final language in ['en', 'fil']) {
    testWidgets(
      '$language public profile and leaderboard use full milestones',
      (tester) async {
        settings.setLanguage(language);
        cloud.load = (_) async => const PublicProfile(
          uid: 'milestone',
          username: 'Milestone reader',
          chaptersRead: 162,
          maxStars: 186,
          timesCompleted: 0,
          chaptersCycle: 162,
          completedBooks: 2,
          updatedAt: null,
        );
        await tester.pumpWidget(
          app(PublicProfileScreen(uid: 'milestone', cloud: cloud)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Luminary Spark'), findsOneWidget);
        expect(find.text('Luminary Beacon'), findsOneWidget);
        expect(find.text('26 / 50'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        cloud.rows = [
          {'uid': 'spark', 'username': 'Spark reader', 'chaptersRead': 162},
          {'uid': 'beacon', 'username': 'Beacon reader', 'chaptersRead': 186},
          {'uid': 'zenith', 'username': 'Zenith reader', 'chaptersRead': 236},
        ];
        await tester.pumpWidget(
          app(
            LeaderboardScreen(
              progress: progress,
              account: account,
              cloud: cloud,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Luminary Spark'), findsOneWidget);
        expect(find.text('Luminary Beacon'), findsOneWidget);
        expect(find.text('Luminary Zenith'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('missing public doc shows unavailable in either language', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(PublicProfileScreen(uid: 'gone', cloud: cloud)),
    );
    await tester.pumpAndSettle();
    expect(find.text('This profile is not available.'), findsOneWidget);
    settings.setLanguage('fil');
    await tester.pump();
    expect(find.text('Hindi available ang profile na ito.'), findsOneWidget);
    expect(find.byType(ProfileDetails), findsNothing);
    expect(cloud.reads, ['gone']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('offline profile shows retry and can load after reconnecting', (
    tester,
  ) async {
    cloud.load = (_) => Future.error(StateError('offline'));
    await tester.pumpWidget(
      app(PublicProfileScreen(uid: 'other', cloud: cloud)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not load this profile.'), findsOneWidget);
    cloud.load = (_) async => profile();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileDetails), findsOneWidget);
    expect(cloud.reads, ['other', 'other']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'leaderboard own row opens local profile without a cloud profile read',
    (tester) async {
      cloud.rows = [
        {'uid': _User().uid, 'username': 'My name', 'chaptersRead': 0},
      ];
      await tester.pumpWidget(
        app(
          LeaderboardScreen(progress: progress, account: account, cloud: cloud),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('leaderboard-${_User().uid}')));
      await tester.pumpAndSettle();
      expect(find.text('View profile'), findsOneWidget);
      expect(find.text('Seeker III'), findsNWidgets(2));
      await tester.tap(find.text('View profile'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(find.byType(PublicProfileScreen), findsNothing);
      expect(cloud.reads, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('leaderboard other row opens the requested public document', (
    tester,
  ) async {
    cloud.rows = [
      {'uid': 'other', 'username': 'Another reader', 'chaptersRead': 245},
    ];
    cloud.load = (_) async => profile();
    await tester.pumpWidget(
      app(
        LeaderboardScreen(progress: progress, account: account, cloud: cloud),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('header-profile-action')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('leaderboard-other')));
    await tester.pumpAndSettle();
    expect(find.text('Luminary Zenith'), findsNWidgets(2));
    await tester.tap(find.text('View profile'));
    await tester.pumpAndSettle();
    expect(find.byType(PublicProfileScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('header-profile-action')), findsNothing);
    expect(find.byType(BackButton), findsOneWidget);
    expect(cloud.reads, ['other']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(LeaderboardScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('header-profile-action')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Finished by reader names reuse the profile preview', (
    tester,
  ) async {
    cloud.rows = [
      {'uid': 'other', 'username': 'Another reader', 'chaptersRead': 245},
    ];
    cloud.load = (_) async => profile();
    await tester.pumpWidget(
      app(
        ChapterScreen(
          book: allBooks.first,
          progress: progress,
          account: account,
          cloud: cloud,
          quizRepo: QuizRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 finished'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Another reader'));
    await tester.pumpAndSettle();
    expect(find.text('View profile'), findsOneWidget);
    expect(find.text('Luminary Zenith'), findsOneWidget);
    await tester.tap(find.text('View profile'));
    await tester.pumpAndSettle();
    expect(find.byType(PublicProfileScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('header-profile-action')), findsNothing);
    expect(find.byType(BackButton), findsOneWidget);
    expect(cloud.reads, ['other']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ChapterScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('header-profile-action')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
