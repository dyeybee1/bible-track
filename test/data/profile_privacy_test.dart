import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bible_track/data/account_controller.dart';
import 'package:bible_track/data/auth_service.dart';
import 'package:bible_track/data/cloud_repository.dart';
import 'package:bible_track/data/progress_controller.dart';
import 'package:bible_track/data/public_profile.dart';
import 'package:bible_track/data/settings_controller.dart';
import 'package:bible_track/data/supabase_config.dart';
import 'package:bible_track/data/sync_merge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _a = AuthIdentity(uid: '123e4567-e89b-42d3-a456-426614174000');
const _b = AuthIdentity(uid: '123e4567-e89b-42d3-a456-426614174001');

class _Auth implements AuthService {
  AuthIdentity? user = _a;
  final events = StreamController<AuthIdentity?>.broadcast();
  @override
  AuthIdentity? get currentUser => user;
  @override
  Stream<AuthIdentity?> get authChanges => events.stream;
  @override
  SupabaseConfig get config =>
      const SupabaseConfig(url: '', publishableKey: '');
  @override
  AuthAvailability get availability => AuthAvailability.unconfigured;
  @override
  bool get isConfigured => false;
  @override
  Future<void> init() async {}
  @override
  Future<SignInResult> signInWithGoogle({bool selectAccount = false}) async =>
      SignInResult.cancelled;
  @override
  Future<SignInResult> switchAccount() async => SignInResult.cancelled;
  @override
  Future<void> signOut() async {}
}

class _Cloud implements CloudRepository {
  String? uid = _a.uid;
  bool privateOptIn = true;
  bool failNext = false;
  final writes = <(bool, Completer<bool>)>[];
  @override
  String? get currentUserId => uid;
  @override
  Future<Map<String, dynamic>?> fetchPrivateProfile() async => {
    'leaderboard_opt_in': privateOptIn,
  };
  @override
  Future<bool> setLeaderboardOptIn(bool value) {
    if (failNext) {
      failNext = false;
      return Future.error(StateError('offline'));
    }
    final result = Completer<bool>();
    writes.add((value, result));
    return result.future;
  }

  @override
  Future<PublicProfile?> fetchPublicProfile(String uid) async => null;
  @override
  Future<void> deletePublicProfile(String uid) async {}
  @override
  Future<List<Map<String, dynamic>>> fetchLeaderboard({int limit = 50}) async =>
      [];
  @override
  Stream<List<Map<String, dynamic>>> leaderboardStream({int limit = 50}) =>
      Stream.value([]);
  @override
  Future<int?> fetchOwnRank(String uid, int myChaptersRead) async => null;
  @override
  Future<List<Map<String, dynamic>>?> fetchBookFinishers(
    String bookId, {
    int limit = 50,
  }) async => [];
  @override
  Future<SyncState> fetchState(String uid) async =>
      const SyncState(cycle: 0, books: {});
  @override
  Future<SyncState> sync(
    String uid,
    SyncState local, {
    bool showOnLeaderboard = false,
  }) async => local;
}

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 100 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(condition(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late List<Box<dynamic>> boxes;
  late _Auth auth;
  late _Cloud cloud;
  late SettingsController settings;
  late AccountController account;

  Future<void> start({bool initialOptIn = false}) async {
    final guestP = await Hive.openBox<dynamic>('guest_p', bytes: Uint8List(0));
    final guestS = await Hive.openBox<dynamic>('guest_s', bytes: Uint8List(0));
    final aP = await Hive.openBox<dynamic>('a_p', bytes: Uint8List(0));
    final aS = await Hive.openBox<dynamic>('a_s', bytes: Uint8List(0));
    final bP = await Hive.openBox<dynamic>('b_p', bytes: Uint8List(0));
    final bS = await Hive.openBox<dynamic>('b_s', bytes: Uint8List(0));
    boxes = [guestP, guestS, aP, aS, bP, bS];
    final progress = ProgressController(guestP);
    settings = SettingsController(guestS, profileBox: guestS);
    auth = _Auth();
    cloud = _Cloud()..privateOptIn = initialOptIn;
    account = AccountController(
      auth: auth,
      progress: progress,
      settings: settings,
      cloud: cloud,
      storageResolver: (scope) async {
        if (scope == 'guest') return (progress: guestP, profile: guestS);
        if (scope == 'user_123e4567-e89b-42d3-a456-426614174000') {
          return (progress: aP, profile: aS);
        }
        if (scope == 'user_123e4567-e89b-42d3-a456-426614174001') {
          return (progress: bP, profile: bS);
        }
        throw StateError('Unexpected scope');
      },
    );
    await account.start();
    await _until(() => account.phase != AuthPhase.loading);
    await _until(() => settings.showOnLeaderboard == initialOptIn);
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('profile_privacy_');
    Hive.init(temp.path);
  });
  tearDown(() async {
    account.dispose();
    settings.dispose();
    await auth.events.close();
    await Hive.close();
    await temp.delete(recursive: true);
  });

  test(
    'loads the server preference into the active account partition',
    () async {
      await start(initialOptIn: true);
      expect(settings.showOnLeaderboard, isTrue);
      expect(boxes[3].get('showOnLeaderboard'), isTrue);
    },
  );

  test('failed preference update is not presented as confirmed', () async {
    await start();
    cloud.failNext = true;
    expect(await account.setLeaderboardOptIn(true), isFalse);
    expect(settings.showOnLeaderboard, isFalse);
  });

  test('rapid toggles are serialized and the latest intent wins', () async {
    await start();
    final first = account.setLeaderboardOptIn(true);
    await _until(() => cloud.writes.length == 1);
    expect(cloud.writes.single.$1, isTrue);
    final second = account.setLeaderboardOptIn(false);
    cloud.writes.single.$2.complete(true);
    expect(await first, isFalse); // superseded before its acknowledgement
    await _until(() => cloud.writes.length == 2);
    expect(cloud.writes.last.$1, isFalse);
    cloud.writes.last.$2.complete(false);
    expect(await second, isTrue);
    expect(settings.showOnLeaderboard, isFalse);
  });

  test(
    'late acknowledgement after account switch cannot update preference',
    () async {
      await start();
      final request = account.setLeaderboardOptIn(true);
      await _until(() => cloud.writes.isNotEmpty);
      auth.user = _b;
      cloud.uid = _b.uid;
      auth.events.add(_b);
      await _until(() => account.user?.uid == _b.uid);
      cloud.writes.single.$2.complete(true);
      expect(await request, isFalse);
      expect(settings.showOnLeaderboard, isFalse);
    },
  );
}
