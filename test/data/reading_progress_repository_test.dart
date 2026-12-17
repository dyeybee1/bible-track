import 'dart:async';

import 'package:bible_track/data/reading_progress_repository.dart';
import 'package:bible_track/data/sync_merge.dart';
import 'package:flutter_test/flutter_test.dart';

const _userId = '123e4567-e89b-42d3-a456-426614174000';

class _Rpc implements ReadingProgressRpcClient {
  String? userId = _userId;
  Map<String, dynamic>? submitted;
  Object? error;
  dynamic response = {
    'state': {
      'cycle': 0,
      'books': <String, dynamic>{},
      'usernameAt': 0,
      'completedEver': <String>[],
      'maxStarsEver': 0,
    },
    'revision': 2,
    'updatedAt': '2026-12-16T01:00:00Z',
  };
  Completer<dynamic>? delayed;

  @override
  String? get currentUserId => userId;

  @override
  Future<dynamic> mergeReadingProgress(Map<String, dynamic> state) async {
    submitted = state;
    if (error != null) throw error!;
    if (delayed != null) return delayed!.future;
    return response;
  }
}

void main() {
  test(
    'uses authenticated one-argument RPC contract and parses metadata',
    () async {
      final rpc = _Rpc();
      final repository = SupabaseReadingProgressRepository.withRpc(rpc);
      final state = SyncState(
        cycle: 0,
        books: {
          'gen': const BookRecord({1, 2}, 123),
        },
        completedEver: const {'gen'},
        maxStarsEver: 2,
      );

      final result = await repository.merge(state);

      expect(repository.currentUserId, _userId);
      expect(rpc.submitted, state.toMap());
      expect(result.state.cycle, 0);
      expect(result.revision, 2);
      expect(result.updatedAt, DateTime.utc(2026, 12, 16, 1));
    },
  );

  test('refuses to invoke the RPC without an authenticated UUID', () async {
    final rpc = _Rpc()..userId = null;
    final repository = SupabaseReadingProgressRepository.withRpc(rpc);

    await expectLater(
      repository.merge(const SyncState(cycle: 0, books: {})),
      throwsA(isA<ReadingProgressSyncException>()),
    );
    expect(rpc.submitted, isNull);
  });

  test('rejects malformed response and hides raw RPC errors', () async {
    final malformed = _Rpc()..response = {'state': <String, dynamic>{}};
    await expectLater(
      SupabaseReadingProgressRepository.withRpc(
        malformed,
      ).merge(const SyncState(cycle: 0, books: {})),
      throwsA(isA<ReadingProgressSyncException>()),
    );

    final failed = _Rpc()..error = StateError('sensitive database detail');
    await expectLater(
      SupabaseReadingProgressRepository.withRpc(
        failed,
      ).merge(const SyncState(cycle: 0, books: {})),
      throwsA(
        isA<ReadingProgressSyncException>().having(
          (error) => error.message,
          'message',
          isNot(contains('sensitive')),
        ),
      ),
    );
  });

  test('times out a stalled request with a safe error', () async {
    final rpc = _Rpc()..delayed = Completer<dynamic>();
    await expectLater(
      SupabaseReadingProgressRepository.withRpc(
        rpc,
        timeout: const Duration(milliseconds: 1),
      ).merge(const SyncState(cycle: 0, books: {})),
      throwsA(isA<ReadingProgressSyncException>()),
    );
  });
}
