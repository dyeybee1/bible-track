import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'sync_merge.dart';

class ReadingProgressSnapshot {
  const ReadingProgressSnapshot({
    required this.state,
    required this.revision,
    required this.updatedAt,
  });

  final SyncState state;
  final int revision;
  final DateTime updatedAt;
}

abstract interface class ReadingProgressRepository {
  String? get currentUserId;
  Future<ReadingProgressSnapshot> merge(SyncState state);
}

/// Atomic, authenticated adapter for merge_reading_progress(p_state jsonb).
class SupabaseReadingProgressRepository implements ReadingProgressRepository {
  SupabaseReadingProgressRepository(SupabaseClient client, {Duration? timeout})
    : this.withRpc(_SupabaseReadingProgressRpc(client), timeout: timeout);

  SupabaseReadingProgressRepository.withRpc(this._rpc, {Duration? timeout})
    : _timeout = timeout ?? const Duration(seconds: 15);

  final ReadingProgressRpcClient _rpc;
  final Duration _timeout;

  @override
  String? get currentUserId => _rpc.currentUserId;

  @override
  Future<ReadingProgressSnapshot> merge(SyncState state) async {
    if (currentUserId == null) {
      throw const ReadingProgressSyncException('Authentication is required.');
    }
    try {
      final dynamic response = await _rpc
          .mergeReadingProgress(state.toMap())
          .timeout(_timeout);
      if (response is! Map || response['state'] is! Map) {
        throw const FormatException('Malformed reading progress response.');
      }
      final revision = response['revision'];
      final updatedAt = response['updatedAt'];
      if (revision is! num || revision < 0 || updatedAt is! String) {
        throw const FormatException('Malformed reading progress metadata.');
      }
      final parsedDate = DateTime.tryParse(updatedAt);
      if (parsedDate == null) {
        throw const FormatException('Malformed reading progress timestamp.');
      }
      return ReadingProgressSnapshot(
        state: SyncState.fromMap(
          Map<String, dynamic>.from(response['state'] as Map),
        ),
        revision: revision.toInt(),
        updatedAt: parsedDate,
      );
    } on TimeoutException {
      throw const ReadingProgressSyncException('Synchronization timed out.');
    } on FormatException {
      throw const ReadingProgressSyncException(
        'Invalid synchronization response.',
      );
    } on ReadingProgressSyncException {
      rethrow;
    } catch (_) {
      throw const ReadingProgressSyncException(
        'Synchronization is temporarily unavailable.',
      );
    }
  }
}

abstract interface class ReadingProgressRpcClient {
  String? get currentUserId;
  Future<dynamic> mergeReadingProgress(Map<String, dynamic> state);
}

class _SupabaseReadingProgressRpc implements ReadingProgressRpcClient {
  const _SupabaseReadingProgressRpc(this.client);
  final SupabaseClient client;

  @override
  String? get currentUserId => client.auth.currentUser?.id;

  @override
  Future<dynamic> mergeReadingProgress(Map<String, dynamic> state) =>
      client.rpc('merge_reading_progress', params: {'p_state': state});
}

class ReadingProgressSyncException implements Exception {
  const ReadingProgressSyncException(this.message);
  final String message;
  @override
  String toString() => message;
}
