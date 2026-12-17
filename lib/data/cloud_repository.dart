import 'package:supabase_flutter/supabase_flutter.dart';

import 'sync_merge.dart';
import 'public_profile.dart';

/// Cloud data access used by account, profile, leaderboard, and finisher UI.
abstract interface class CloudRepository {
  factory CloudRepository() = _DisabledCloudRepository;
  factory CloudRepository.supabase(SupabaseClient client) =
      SupabaseCloudRepository;
  factory CloudRepository.disabled() = _DisabledCloudRepository;

  String? get currentUserId;
  Future<SyncState> fetchState(String uid);
  Future<SyncState> sync(
    String uid,
    SyncState local, {
    bool showOnLeaderboard = false,
  });
  Future<PublicProfile?> fetchPublicProfile(String uid);
  Future<void> deletePublicProfile(String uid);
  Future<List<Map<String, dynamic>>> fetchLeaderboard({int limit = 50});
  Stream<List<Map<String, dynamic>>> leaderboardStream({int limit = 50});
  Future<int?> fetchOwnRank(String uid, int myChaptersRead);
  Future<List<Map<String, dynamic>>?> fetchBookFinishers(
    String bookId, {
    int limit = 50,
  });
  Future<Map<String, dynamic>?> fetchPrivateProfile();
  Future<bool> setLeaderboardOptIn(bool value);
}

/// Production repository backed only by the authenticated Supabase session.
/// All public reads are bounded and select the public projection columns only.
class SupabaseCloudRepository implements CloudRepository {
  SupabaseCloudRepository(this._client);
  final SupabaseClient _client;

  String? get _uid => _client.auth.currentUser?.id;
  @override
  String? get currentUserId => _uid;
  static const _publicColumns =
      'user_id,username,chapters_cycle,chapters_read,completed_book_ids,completed_books,max_stars,times_completed,updated_at';

  void _requireUser() {
    if (_uid == null) throw StateError('Authentication is required.');
  }

  @override
  Future<Map<String, dynamic>?> fetchPrivateProfile() async {
    if (_uid == null) return null;
    final row = await _client
        .from('profiles')
        .select(
          'user_id,username,username_updated_at,leaderboard_opt_in,created_at,updated_at',
        )
        .eq('user_id', _uid!)
        .maybeSingle();
    if (row == null) return null;
    return Map<String, dynamic>.from(row);
  }

  @override
  Future<bool> setLeaderboardOptIn(bool value) async {
    if (_uid == null) return false;
    final response = await _client.rpc(
      'set_leaderboard_opt_in',
      params: {'p_opt_in': value},
    );
    if (response is! bool || response != value) {
      throw const FormatException('Invalid leaderboard preference response.');
    }
    return response;
  }

  @override
  Future<PublicProfile?> fetchPublicProfile(String uid) async {
    if (_uid == null) return null;
    final row = await _client
        .from('public_profiles')
        .select(_publicColumns)
        .eq('user_id', uid)
        .maybeSingle();
    return row == null
        ? null
        : PublicProfile.fromMap(uid, _publicToLegacy(row));
  }

  @override
  Future<List<Map<String, dynamic>>> fetchLeaderboard({int limit = 50}) async {
    if (_uid == null) return const [];
    final rows = await _client
        .from('public_profiles')
        .select(_publicColumns)
        .order('chapters_read', ascending: false)
        .order('user_id', ascending: true)
        .limit(limit.clamp(1, 100));
    return rows.map((row) => _publicToLegacy(row)).toList();
  }

  @override
  Stream<List<Map<String, dynamic>>> leaderboardStream({int limit = 50}) =>
      Stream.fromFuture(fetchLeaderboard(limit: limit));

  @override
  Future<int?> fetchOwnRank(String uid, int myChaptersRead) async {
    if (_uid == null) return null;
    if (_uid != uid) return null;
    final value = await _client.rpc(
      'reading_leaderboard_rank',
      params: {'p_chapters_read': myChaptersRead},
    );
    return value is num ? value.toInt() : null;
  }

  @override
  Future<List<Map<String, dynamic>>?> fetchBookFinishers(
    String bookId, {
    int limit = 50,
  }) async {
    if (_uid == null) return const [];
    try {
      final rows = await _client
          .from('public_profiles')
          .select(_publicColumns)
          .contains('completed_book_ids', [bookId])
          .order('username', ascending: true)
          .order('user_id', ascending: true)
          .limit(limit.clamp(1, 100));
      return rows.map((row) => _publicToLegacy(row)).toList();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<SyncState> fetchState(String uid) async {
    _requireUser();
    if (_uid != uid) throw StateError('Account changed.');
    final row = await _client
        .from('reading_progress')
        .select('state')
        .eq('user_id', uid)
        .maybeSingle();
    return SyncState.fromMap(
      row == null ? null : Map<String, dynamic>.from(row['state'] as Map),
    );
  }

  @override
  Future<SyncState> sync(
    String uid,
    SyncState local, {
    bool showOnLeaderboard = false,
  }) async {
    _requireUser();
    if (_uid != uid) throw StateError('Account changed.');
    final result = await _client.rpc(
      'merge_reading_progress',
      params: {'p_state': local.toMap()},
    );
    if (result is! Map || result['state'] is! Map) {
      throw const FormatException('Invalid sync response.');
    }
    return SyncState.fromMap(Map<String, dynamic>.from(result['state'] as Map));
  }

  @override
  Future<void> deletePublicProfile(String uid) async {
    if (_uid == null) return;
    if (_uid != uid) throw StateError('Account changed.');
    await setLeaderboardOptIn(false);
  }

  Map<String, dynamic> _publicToLegacy(Map row) => {
    'uid': row['user_id'],
    'username': row['username'],
    'chaptersRead': row['chapters_read'],
    'completedBooks': row['completed_books'],
    'maxStars': row['max_stars'],
    'timesCompleted': row['times_completed'],
    'chaptersCycle': row['chapters_cycle'],
    'completedBookIds': row['completed_book_ids'],
    'updatedAt': row['updated_at'],
  };
}

class _DisabledCloudRepository implements CloudRepository {
  @override
  String? get currentUserId => null;
  @override
  Future<Map<String, dynamic>?> fetchPrivateProfile() async => null;
  @override
  Future<bool> setLeaderboardOptIn(bool value) async => false;
  @override
  Future<SyncState> fetchState(String uid) async =>
      const SyncState(cycle: 0, books: {});
  @override
  Future<SyncState> sync(
    String uid,
    SyncState local, {
    bool showOnLeaderboard = false,
  }) async => local;
  @override
  Future<PublicProfile?> fetchPublicProfile(String uid) async => null;
  @override
  Future<void> deletePublicProfile(String uid) async {}
  @override
  Future<List<Map<String, dynamic>>> fetchLeaderboard({int limit = 50}) async =>
      const [];
  @override
  Stream<List<Map<String, dynamic>>> leaderboardStream({int limit = 50}) =>
      Stream.value(const []);
  @override
  Future<int?> fetchOwnRank(String uid, int myChaptersRead) async => null;
  @override
  Future<List<Map<String, dynamic>>?> fetchBookFinishers(
    String bookId, {
    int limit = 50,
  }) async => const [];
}
