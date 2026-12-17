import 'dart:async';
import 'dart:typed_data';

import 'package:bible_track/data/account_controller.dart';
import 'package:bible_track/data/auth_service.dart';
import 'package:bible_track/data/progress_controller.dart';
import 'package:bible_track/data/reading_progress_repository.dart';
import 'package:bible_track/data/sync_merge.dart';
import 'package:bible_track/data/settings_controller.dart';
import 'package:bible_track/data/supabase_config.dart';
import 'package:bible_track/data/books_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _userA = AuthIdentity(uid: '123e4567-e89b-42d3-a456-426614174000');
const _userB = AuthIdentity(uid: '123e4567-e89b-42d3-a456-426614174001');

class _Auth implements AuthService {
  final events = StreamController<AuthIdentity?>.broadcast();
  AuthIdentity? user;
  bool configured = false;
  @override
  SupabaseConfig get config =>
      const SupabaseConfig(url: '', publishableKey: '');
  @override
  AuthAvailability get availability => AuthAvailability.unconfigured;
  @override
  bool get isConfigured => configured;
  @override
  AuthIdentity? get currentUser => user;
  @override
  Stream<AuthIdentity?> get authChanges => events.stream;
  @override
  Future<void> init() async {}
  @override
  Future<SignInResult> signInWithGoogle({bool selectAccount = false}) async =>
      SignInResult.cancelled;
  @override
  Future<SignInResult> switchAccount() async => SignInResult.cancelled;
  @override
  Future<void> signOut() async {
    user = null;
    events.add(null);
  }
}

class _ProgressRepo implements ReadingProgressRepository {
  String? userId;
  final requests = <SyncState>[];
  Completer<ReadingProgressSnapshot>? firstResponse;

  @override
  String? get currentUserId => userId;

  @override
  Future<ReadingProgressSnapshot> merge(SyncState state) {
    requests.add(state);
    if (requests.length == 1 && firstResponse != null) {
      return firstResponse!.future;
    }
    return Future.value(
      ReadingProgressSnapshot(
        state: state,
        revision: requests.length,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }
}

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 50 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(condition(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'guest, Firebase legacy, User A and User B progress remain isolated',
    () async {
      final guestProgressBox = await Hive.openBox<dynamic>(
        'isolation_guest_progress',
        bytes: Uint8List(0),
      );
      final guestProfileBox = await Hive.openBox<dynamic>(
        'isolation_guest_profile',
        bytes: Uint8List(0),
      );
      final userAProgress = await Hive.openBox<dynamic>(
        'isolation_a_progress',
        bytes: Uint8List(0),
      );
      final userAProfile = await Hive.openBox<dynamic>(
        'isolation_a_profile',
        bytes: Uint8List(0),
      );
      final userBProgress = await Hive.openBox<dynamic>(
        'isolation_b_progress',
        bytes: Uint8List(0),
      );
      final userBProfile = await Hive.openBox<dynamic>(
        'isolation_b_profile',
        bytes: Uint8List(0),
      );
      final legacyProgress = await Hive.openBox<dynamic>(
        'progress',
        bytes: Uint8List(0),
      );
      final legacySettings = await Hive.openBox<dynamic>(
        'settings',
        bytes: Uint8List(0),
      );
      final deviceSettings = await Hive.openBox<dynamic>(
        'isolation_device_settings',
        bytes: Uint8List(0),
      );

      legacyProgress.put('exo', {
        'c': [1],
        't': 1,
      });
      legacySettings.put('username', 'Old Firebase Name');
      deviceSettings.put('language', 'en');
      deviceSettings.put('theme', 'dark');
      guestProgressBox.put('gen', {
        'c': [1],
        't': 1,
      });
      guestProfileBox.put('username', 'Guest Reader');

      final progress = ProgressController(guestProgressBox);
      final settings = SettingsController(
        deviceSettings,
        profileBox: guestProfileBox,
      );
      final auth = _Auth();
      final account = AccountController(
        auth: auth,
        progress: progress,
        settings: settings,
        storageResolver: (scope) async => switch (scope) {
          'guest' => (progress: guestProgressBox, profile: guestProfileBox),
          'user_123e4567-e89b-42d3-a456-426614174000' => (
            progress: userAProgress,
            profile: userAProfile,
          ),
          'user_123e4567-e89b-42d3-a456-426614174001' => (
            progress: userBProgress,
            profile: userBProfile,
          ),
          _ => throw StateError('Unexpected local storage scope.'),
        },
      );

      await account.start();
      expect(account.phase, AuthPhase.guest);
      expect(progress.chaptersRead('gen'), {1});
      expect(settings.username, 'Guest Reader');

      auth.user = _userA;
      auth.events.add(_userA);
      await _waitFor(() => account.user?.uid == _userA.uid);
      expect(progress.chaptersRead('gen'), isEmpty);
      expect(settings.username, isNull);
      progress.markChapterRead(bookById('exo'), 2);
      settings.setUsername('Alpha Reader');

      auth.user = _userB;
      auth.events.add(_userB);
      await _waitFor(() => account.user?.uid == _userB.uid);
      expect(progress.chaptersRead('exo'), isEmpty);
      expect(settings.username, isNull);
      progress.markChapterRead(bookById('lev'), 3);
      settings.setUsername('Beta Reader');

      auth.user = _userA;
      auth.events.add(_userA);
      await _waitFor(() => account.user?.uid == _userA.uid);
      expect(progress.chaptersRead('exo'), {2});
      expect(settings.username, 'Alpha Reader');
      expect(settings.language, 'en');
      expect(settings.themeMode, ThemeMode.dark);

      auth.user = null;
      auth.events.add(null);
      await _waitFor(() => account.phase == AuthPhase.guest);
      expect(progress.chaptersRead('gen'), {1});
      expect(settings.username, 'Guest Reader');
      expect(legacyProgress.get('exo'), {
        'c': [1],
        't': 1,
      });
      expect(legacySettings.get('username'), 'Old Firebase Name');

      account.dispose();
      settings.dispose();
      progress.dispose();
      await auth.events.close();
    },
  );

  test(
    'late storage resolution cannot switch a newer account back to an older one',
    () async {
      final guestProgress = await Hive.openBox<dynamic>(
        'late_guest_progress',
        bytes: Uint8List(0),
      );
      final guestProfile = await Hive.openBox<dynamic>(
        'late_guest_profile',
        bytes: Uint8List(0),
      );
      final userAProgress = await Hive.openBox<dynamic>(
        'late_a_progress',
        bytes: Uint8List(0),
      );
      final userAProfile = await Hive.openBox<dynamic>(
        'late_a_profile',
        bytes: Uint8List(0),
      );
      final userBProgress = await Hive.openBox<dynamic>(
        'late_b_progress',
        bytes: Uint8List(0),
      );
      final userBProfile = await Hive.openBox<dynamic>(
        'late_b_profile',
        bytes: Uint8List(0),
      );
      final deviceSettings = await Hive.openBox<dynamic>(
        'late_device_settings',
        bytes: Uint8List(0),
      );
      final userAStorage =
          Completer<({Box<dynamic> progress, Box<dynamic> profile})>();
      final userBStorage =
          Completer<({Box<dynamic> progress, Box<dynamic> profile})>();
      final progress = ProgressController(guestProgress);
      final settings = SettingsController(
        deviceSettings,
        profileBox: guestProfile,
      );
      final auth = _Auth();
      final account = AccountController(
        auth: auth,
        progress: progress,
        settings: settings,
        storageResolver: (scope) => switch (scope) {
          'guest' => Future.value((
            progress: guestProgress,
            profile: guestProfile,
          )),
          'user_123e4567-e89b-42d3-a456-426614174000' => userAStorage.future,
          'user_123e4567-e89b-42d3-a456-426614174001' => userBStorage.future,
          _ => throw StateError('Unexpected local storage scope.'),
        },
      );

      await account.start();
      auth.user = _userA;
      auth.events.add(_userA);
      await _waitFor(() => account.phase == AuthPhase.loading);

      auth.user = _userB;
      auth.events.add(_userB);
      await _waitFor(() => account.phase == AuthPhase.loading);
      userBStorage.complete((progress: userBProgress, profile: userBProfile));
      await _waitFor(() => account.user?.uid == _userB.uid);
      progress.markChapterRead(bookById('lev'), 3);

      userAStorage.complete((progress: userAProgress, profile: userAProfile));
      await Future<void>.delayed(Duration.zero);

      expect(account.user?.uid, _userB.uid);
      expect(progress.chaptersRead('lev'), {3});
      expect(userAProgress.get('lev'), isNull);

      account.dispose();
      settings.dispose();
      progress.dispose();
      await auth.events.close();
    },
  );

  test(
    'late cloud response cannot overwrite a chapter read in flight',
    () async {
      final guestProgress = await Hive.openBox<dynamic>(
        'sync_race_guest_progress',
        bytes: Uint8List(0),
      );
      final guestProfile = await Hive.openBox<dynamic>(
        'sync_race_guest_profile',
        bytes: Uint8List(0),
      );
      final userProgress = await Hive.openBox<dynamic>(
        'sync_race_user_progress',
        bytes: Uint8List(0),
      );
      final userProfile = await Hive.openBox<dynamic>(
        'sync_race_user_profile',
        bytes: Uint8List(0),
      );
      final deviceSettings = await Hive.openBox<dynamic>(
        'sync_race_device_settings',
        bytes: Uint8List(0),
      );
      final progress = ProgressController(guestProgress);
      final settings = SettingsController(
        deviceSettings,
        profileBox: guestProfile,
      );
      final auth = _Auth();
      final repo = _ProgressRepo()
        ..userId = _userA.uid
        ..firstResponse = Completer<ReadingProgressSnapshot>();
      final account = AccountController(
        auth: auth,
        progress: progress,
        settings: settings,
        readingRepository: repo,
        storageResolver: (scope) async => scope == 'guest'
            ? (progress: guestProgress, profile: guestProfile)
            : (progress: userProgress, profile: userProfile),
      );

      await account.start();
      auth.configured = true;
      auth.user = _userA;
      auth.events.add(_userA);
      await _waitFor(() => repo.requests.isNotEmpty);
      final delayedState = repo.requests.first;
      progress.markChapterRead(bookById('gen'), 9);
      repo.firstResponse!.complete(
        ReadingProgressSnapshot(
          state: delayedState,
          revision: 1,
          updatedAt: DateTime.now().toUtc(),
        ),
      );

      await _waitFor(() => repo.requests.length >= 2);
      expect(progress.chaptersRead('gen'), contains(9));
      expect(repo.requests[1].books['gen']?.chapters, contains(9));
      expect(userProgress.get('gen'), isNotNull);

      account.dispose();
      settings.dispose();
      progress.dispose();
      await auth.events.close();
    },
  );

  test(
    'late User A cloud response cannot affect User B after account switch',
    () async {
      final guestProgress = await Hive.openBox<dynamic>(
        'cloud_switch_guest_progress',
        bytes: Uint8List(0),
      );
      final guestProfile = await Hive.openBox<dynamic>(
        'cloud_switch_guest_profile',
        bytes: Uint8List(0),
      );
      final userAProgress = await Hive.openBox<dynamic>(
        'cloud_switch_a_progress',
        bytes: Uint8List(0),
      );
      final userAProfile = await Hive.openBox<dynamic>(
        'cloud_switch_a_profile',
        bytes: Uint8List(0),
      );
      final userBProgress = await Hive.openBox<dynamic>(
        'cloud_switch_b_progress',
        bytes: Uint8List(0),
      );
      final userBProfile = await Hive.openBox<dynamic>(
        'cloud_switch_b_profile',
        bytes: Uint8List(0),
      );
      final deviceSettings = await Hive.openBox<dynamic>(
        'cloud_switch_device_settings',
        bytes: Uint8List(0),
      );
      final progress = ProgressController(guestProgress);
      final settings = SettingsController(
        deviceSettings,
        profileBox: guestProfile,
      );
      final auth = _Auth()..configured = true;
      final repo = _ProgressRepo()
        ..userId = _userA.uid
        ..firstResponse = Completer<ReadingProgressSnapshot>();
      final account = AccountController(
        auth: auth,
        progress: progress,
        settings: settings,
        readingRepository: repo,
        storageResolver: (scope) async => switch (scope) {
          'guest' => (progress: guestProgress, profile: guestProfile),
          'user_123e4567-e89b-42d3-a456-426614174000' => (
            progress: userAProgress,
            profile: userAProfile,
          ),
          'user_123e4567-e89b-42d3-a456-426614174001' => (
            progress: userBProgress,
            profile: userBProfile,
          ),
          _ => throw StateError('Unexpected local storage scope.'),
        },
      );

      await account.start();
      auth.user = _userA;
      auth.events.add(_userA);
      await _waitFor(() => repo.requests.isNotEmpty);
      progress.markChapterRead(bookById('gen'), 9);

      repo.userId = _userB.uid;
      auth.user = _userB;
      auth.events.add(_userB);
      await _waitFor(() => account.user?.uid == _userB.uid);
      repo.firstResponse!.complete(
        ReadingProgressSnapshot(
          state: repo.requests.first,
          revision: 1,
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      await _waitFor(() => repo.requests.length >= 2);

      expect(userAProgress.get('gen'), isNotNull);
      expect(userBProgress.get('gen'), isNull);
      expect(repo.requests[1].books, isEmpty);

      account.dispose();
      settings.dispose();
      progress.dispose();
      await auth.events.close();
    },
  );
}
