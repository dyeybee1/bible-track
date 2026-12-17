import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:bible_track/data/cloud_repository.dart';
import 'package:bible_track/data/reading_progress_repository.dart';
import 'package:bible_track/data/sync_merge.dart';

const _localUrl = String.fromEnvironment('SUPABASE_LOCAL_URL');
const _localKey = String.fromEnvironment('SUPABASE_LOCAL_PUBLISHABLE_KEY');

void main() {
  final enabled = _localUrl.isNotEmpty && _localKey.isNotEmpty;

  test(
    'authenticated production repositories work against local Supabase',
    () async {
      final clientA = _newClient();
      final clientB = _newClient();
      final guestClient = _newClient();
      try {
        final guestCloud = SupabaseCloudRepository(guestClient);
        expect(await guestCloud.setLeaderboardOptIn(true), isFalse);
        expect(await guestCloud.fetchBookFinishers('gen'), isEmpty);
        expect(await guestCloud.fetchLeaderboard(), isEmpty);
        final runId = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
        final userA = await _signInOrCreate(clientA, '$runId-a');
        final userB = await _signInOrCreate(clientB, '$runId-b');
        expect(userA.id, isNot(userB.id));

        final progressA = SupabaseReadingProgressRepository(clientA);
        final progressB = SupabaseReadingProgressRepository(clientB);
        final cloudA = SupabaseCloudRepository(clientA);
        final cloudB = SupabaseCloudRepository(clientB);

        // Auth triggers provision private rows and privacy defaults.
        final initialA = await cloudA.fetchPrivateProfile();
        final initialB = await cloudB.fetchPrivateProfile();
        expect(initialA?['user_id'], userA.id);
        expect(initialA?['leaderboard_opt_in'], isFalse);
        expect(initialB?['user_id'], userB.id);
        expect(initialB?['leaderboard_opt_in'], isFalse);
        expect((await cloudA.fetchState(userA.id)).cycle, 0);

        final first = SyncState(
          cycle: 0,
          books: {
            'gen': const BookRecord({1}, 100),
          },
          username: 'AlphaReader',
          usernameAt: 100,
          completedEver: const {'gen'},
          maxStarsEver: 10,
        );
        final firstResult = await progressA.merge(first);
        expect(firstResult.state.books['gen']?.chapters, {1});
        expect(firstResult.revision, greaterThanOrEqualTo(1));
        expect(firstResult.updatedAt, isA<DateTime>());
        // Repeat sync proves the RPC remains idempotent and preserves state.
        expect((await progressA.merge(first)).state.books['gen']?.chapters, {
          1,
        });

        final usernameUpdate = SyncState(
          cycle: 0,
          books: {
            'gen': const BookRecord({1, 2}, 100),
          },
          username: 'AlphaReader2',
          usernameAt: 200,
          completedEver: const {'gen'},
          maxStarsEver: 12,
        );
        await progressA.merge(usernameUpdate);
        // Equal per-book timestamps union chapters and newer username wins.
        final concurrent = await Future.wait([
          progressA.merge(
            SyncState(
              cycle: 0,
              books: {
                'gen': const BookRecord({1, 2, 3}, 300),
              },
              username: 'AlphaReader2',
              usernameAt: 200,
              completedEver: const {'gen', 'exo'},
              maxStarsEver: 20,
            ),
          ),
          progressA.merge(
            SyncState(
              cycle: 0,
              books: {
                'gen': const BookRecord({1, 2, 4}, 300),
              },
              username: 'AlphaReader2',
              usernameAt: 200,
              completedEver: const {'gen'},
              maxStarsEver: 15,
            ),
          ),
        ]);
        expect(concurrent.last.state.books['gen']?.chapters, {1, 2, 3, 4});
        expect(concurrent.last.state.completedEver, contains('exo'));
        expect(concurrent.last.state.maxStarsEver, greaterThanOrEqualTo(20));

        // Higher cycle wins; stale lower-cycle content cannot replace it.
        final cycleOne = await progressA.merge(
          SyncState(
            cycle: 1,
            books: {
              'exo': const BookRecord({1}, 500),
            },
            username: 'AlphaReader2',
            usernameAt: 200,
            completedEver: const {'gen', 'exo'},
            maxStarsEver: 1340,
          ),
        );
        expect(cycleOne.state.cycle, 1);
        expect(cycleOne.state.books.keys, {'exo'});
        expect(cycleOne.state.completedEver, containsAll({'gen', 'exo'}));
        expect(cycleOne.state.maxStarsEver, greaterThanOrEqualTo(1340));
        final stale = await progressA.merge(first);
        expect(stale.state.cycle, 1);
        expect(stale.state.books.keys, {'exo'});
        expect(stale.state.username, 'AlphaReader2');
        expect(
          (await cloudA.fetchPrivateProfile())?['username'],
          'AlphaReader2',
        );

        // User B has an independent state and cannot read A's private rows.
        final stateB = SyncState(
          cycle: 1,
          books: {
            'exo': const BookRecord({1}, 500),
          },
          username: 'BetaReader',
          usernameAt: 300,
          completedEver: const {'gen', 'exo'},
          maxStarsEver: 1340,
        );
        await progressB.merge(stateB);
        expect((await cloudB.fetchState(userB.id)).username, 'BetaReader');
        expect(
          await clientB
              .from('reading_progress')
              .select('state')
              .eq('user_id', userA.id)
              .maybeSingle(),
          isNull,
        );
        await expectLater(
          clientB
              .from('profiles')
              .update({'username': 'AttemptedTakeover'})
              .eq('user_id', userA.id),
          throwsA(isA<PostgrestException>()),
        );
        expect(
          await clientB
              .from('profiles')
              .select('user_id')
              .eq('user_id', userA.id)
              .maybeSingle(),
          isNull,
        );

        // Bad JSON is rejected by the database validator, not silently stored.
        await expectLater(
          clientA.rpc(
            'merge_reading_progress',
            params: {
              'p_state': {
                'cycle': 0,
                'books': {
                  'not-a-book': {
                    'c': [1],
                    't': 1,
                  },
                },
                'usernameAt': 0,
                'completedEver': <String>[],
                'maxStarsEver': 0,
              },
            },
          ),
          throwsA(isA<PostgrestException>()),
        );

        // Privacy opt-in publishes only the allowlisted projection.
        expect(await cloudA.setLeaderboardOptIn(true), isTrue);
        expect(await cloudB.setLeaderboardOptIn(true), isTrue);
        final publicA = await cloudB.fetchPublicProfile(userA.id);
        expect(publicA?.uid, userA.id);
        expect(publicA?.username, 'AlphaReader2');
        expect(publicA?.chaptersRead, 1335);
        expect(publicA?.updatedAt, isA<DateTime>());
        final publicRows = await cloudB.fetchLeaderboard();
        expect(publicRows.map((row) => row['uid']), contains(userA.id));
        expect(publicRows.map((row) => row['uid']), contains(userB.id));
        final equalScoreUids = [userA.id, userB.id]..sort();
        final returnedEqualScoreUids = publicRows
            .where((row) => {userA.id, userB.id}.contains(row['uid']))
            .map((row) => row['uid'])
            .toList();
        expect(returnedEqualScoreUids, equalScoreUids);
        expect(
          (await cloudB.fetchLeaderboard(limit: 1)).length,
          lessThanOrEqualTo(1),
        );
        expect(publicRows.every((row) => !row.containsKey('state')), isTrue);
        expect(await cloudA.fetchOwnRank(userA.id, 1335), 1);
        expect(await cloudB.fetchOwnRank(userB.id, 1335), 1);

        final finishers = await cloudB.fetchBookFinishers('gen');
        expect(finishers?.map((row) => row['uid']), contains(userA.id));
        expect(finishers?.map((row) => row['uid']), contains(userB.id));
        final finisherNames = finishers!
            .map((row) => row['username'] as String)
            .toList();
        expect(finisherNames, [...finisherNames]..sort());
        expect((await cloudB.fetchBookFinishers('gen', limit: 1))!.length, 1);

        // Routine sync refreshes opted-in stats. Opt-out removes the projection
        // and later progress syncs cannot republish it.
        await progressA.merge(
          SyncState(
            cycle: 1,
            books: {
              'exo': const BookRecord({1, 2}, 600),
            },
            username: 'AlphaReader2',
            usernameAt: 200,
            completedEver: const {'gen', 'exo'},
            maxStarsEver: 1341,
          ),
        );
        expect((await cloudB.fetchPublicProfile(userA.id))?.chaptersRead, 1336);
        expect(await cloudA.setLeaderboardOptIn(false), isFalse);
        expect(await cloudB.fetchPublicProfile(userA.id), isNull);
        await progressA.merge(cycleOne.state);
        expect(await cloudB.fetchPublicProfile(userA.id), isNull);
        expect(
          (await cloudB.fetchLeaderboard()).map((row) => row['uid']),
          isNot(contains(userA.id)),
        );

        // Timestamp precedence keeps the newer server username on stale input.
        final profileAfterStaleSync = await cloudA.fetchPrivateProfile();
        expect(profileAfterStaleSync?['username'], 'AlphaReader2');
      } finally {
        await clientA.auth.signOut().catchError((_) {});
        await clientB.auth.signOut().catchError((_) {});
        await guestClient.auth.signOut().catchError((_) {});
        clientA.dispose();
        clientB.dispose();
        guestClient.dispose();
      }
    },
    skip: enabled
        ? false
        : 'Set SUPABASE_LOCAL_URL and SUPABASE_LOCAL_PUBLISHABLE_KEY to run against local Supabase.',
  );
}

SupabaseClient _newClient() => SupabaseClient(
  _localUrl,
  _localKey,
  authOptions: const AuthClientOptions(
    autoRefreshToken: false,
    authFlowType: AuthFlowType.implicit,
  ),
);

Future<User> _signInOrCreate(SupabaseClient client, String account) async {
  final email = 'bible-track-phase3f1-$account@local.test';
  const password = 'Phase3F1-Local-Only-Password!';

  try {
    final existing = await client.auth.signInWithPassword(
      email: email,
      password: password,
    );
    if (existing.user != null) return existing.user!;
  } catch (_) {
    // A first run has no account yet; create one below.
  }

  final created = await client.auth.signUp(email: email, password: password);
  if (created.user == null) throw StateError('Local Auth returned no user.');
  if (created.session != null) return created.user!;

  // Some local Auth configurations require confirmation; with no SMTP
  // credential this keeps the harness honest and reports that blocker.
  final signedIn = await client.auth.signInWithPassword(
    email: email,
    password: password,
  );
  if (signedIn.user == null) {
    throw StateError('Synthetic local account did not receive a session.');
  }
  return signedIn.user!;
}
