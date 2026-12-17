import 'dart:async';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

class BattleException implements Exception {
  const BattleException(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract interface class BattleRepository {
  bool get isSignedIn;
  Future<List<String>> eligibleBooks(String language, int questionCount);
  Future<BattleRoomCreation> createRoom(String language, int questionCount);
  Future<Map<String, dynamic>> joinRoom(String code);
  Future<Map<String, dynamic>> getState(String roomId);
  Future<Map<String, dynamic>> resumeRoom();
  Future<Map<String, dynamic>> getMyStats();
  Future<List<Map<String, dynamic>>> getLeaderboard({int limit = 10});
  Future<Map<String, dynamic>> chooseBook(
    String roomId, {
    String? bookId,
    required bool random,
  });
  Future<Map<String, dynamic>> submitRps(String roomId, String choice);
  Future<Map<String, dynamic>> submitAnswer(
    String roomId,
    int questionNumber,
    int option,
  );
  Future<Map<String, dynamic>> heartbeat(String roomId);
  Future<Map<String, dynamic>> forfeit(String roomId);
  Stream<void> watchRoom(String roomId);
  Future<void> stopWatching();
}

class BattleRoomCreation {
  const BattleRoomCreation({
    required this.roomId,
    required this.code,
    required this.state,
  });
  final String roomId;
  final String code;
  final Map<String, dynamic> state;
}

class DisabledBattleRepository implements BattleRepository {
  const DisabledBattleRepository();

  @override
  bool get isSignedIn => false;

  Never _unavailable() =>
      throw const BattleException('Sign in with Google to play Bible Battle.');

  @override
  Future<List<String>> eligibleBooks(
    String language,
    int questionCount,
  ) async => _unavailable();
  @override
  Future<BattleRoomCreation> createRoom(
    String language,
    int questionCount,
  ) async => _unavailable();
  @override
  Future<Map<String, dynamic>> joinRoom(String code) async => _unavailable();
  @override
  Future<Map<String, dynamic>> getState(String roomId) async => _unavailable();
  @override
  Future<Map<String, dynamic>> resumeRoom() async => {'active': false};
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
  }) async => _unavailable();
  @override
  Future<Map<String, dynamic>> submitRps(String roomId, String choice) async =>
      _unavailable();
  @override
  Future<Map<String, dynamic>> submitAnswer(
    String roomId,
    int questionNumber,
    int option,
  ) async => _unavailable();
  @override
  Future<Map<String, dynamic>> heartbeat(String roomId) async => _unavailable();
  @override
  Future<Map<String, dynamic>> forfeit(String roomId) async => _unavailable();
  @override
  Stream<void> watchRoom(String roomId) => const Stream<void>.empty();
  @override
  Future<void> stopWatching() async {}
}

class SupabaseBattleRepository implements BattleRepository {
  SupabaseBattleRepository(this._client);
  final SupabaseClient _client;
  RealtimeChannel? _channel;
  StreamController<void>? _roomEvents;
  String? _watchedRoomId;

  @override
  bool get isSignedIn => _client.auth.currentUser != null;

  void _requireUser() {
    if (!isSignedIn) {
      throw const BattleException('Sign in with Google to play Bible Battle.');
    }
  }

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    throw const FormatException(
      'The Battle server returned an invalid response.',
    );
  }

  Future<Map<String, dynamic>> _rpc(
    String name,
    Map<String, dynamic> params,
  ) async {
    _requireUser();
    try {
      return _map(await _client.rpc(name, params: params));
    } on PostgrestException catch (error) {
      throw BattleException(_friendlyMessage(error.message, error.code));
    } on AuthException {
      throw const BattleException(
        'Your sign-in has expired. Sign in again to continue.',
      );
    }
  }

  String _friendlyMessage(String message, String? code) {
    if (message.contains('rate_limited')) {
      return 'Too many room-code attempts. Wait a minute and try again.';
    }
    if (message.contains('room_unavailable') ||
        message.contains('invalid_code')) {
      return 'That room code is invalid, expired, or no longer available.';
    }
    if (message.contains('Room-code key') ||
        message.contains('encryption key')) {
      return 'Room creation is temporarily unavailable. Please try again later.';
    }
    if (code == '42501') {
      return 'You are not allowed to perform that Battle action.';
    }
    return message.isEmpty
        ? 'Bible Battle could not complete that action.'
        : message;
  }

  @override
  Future<List<String>> eligibleBooks(String language, int questionCount) async {
    _requireUser();
    try {
      final rows = await _client.rpc(
        'battle_get_eligible_books',
        params: {'p_language': language, 'p_question_count': questionCount},
      );
      if (rows is! List) throw const FormatException();
      return rows
          .whereType<Map>()
          .map((row) => row['book_id'] as String)
          .toList();
    } on PostgrestException catch (error) {
      throw BattleException(_friendlyMessage(error.message, error.code));
    }
  }

  @override
  Future<BattleRoomCreation> createRoom(
    String language,
    int questionCount,
  ) async {
    final result = await _rpc('battle_create_room', {
      'p_language': language,
      'p_question_count': questionCount,
      'p_request_id': _secureUuid(),
    });
    return BattleRoomCreation(
      roomId: result['room_id'] as String,
      code: result['room_code'] as String,
      state: _map(result['state']),
    );
  }

  @override
  Future<Map<String, dynamic>> joinRoom(String code) async {
    final state = await _rpc('battle_join_room', {
      'p_room_code': code.trim().toUpperCase(),
    });
    if (state.containsKey('error')) {
      throw BattleException(_friendlyMessage(state['error'].toString(), null));
    }
    return state;
  }

  @override
  Future<Map<String, dynamic>> getState(String roomId) =>
      _rpc('battle_get_state', {'p_room_id': roomId});

  @override
  Future<Map<String, dynamic>> resumeRoom() =>
      _rpc('battle_resume_room', const {});

  @override
  Future<Map<String, dynamic>> getMyStats() =>
      _rpc('battle_get_my_stats', const {});

  @override
  Future<List<Map<String, dynamic>>> getLeaderboard({int limit = 10}) async {
    final value = await _client.rpc(
      'battle_get_leaderboard',
      params: {'p_limit': limit.clamp(1, 100)},
    );
    if (value is! List) {
      throw const FormatException('The Battle leaderboard response is invalid.');
    }
    return value.whereType<Map>().map(Map<String, dynamic>.from).toList();
  }

  @override
  Future<Map<String, dynamic>> chooseBook(
    String roomId, {
    String? bookId,
    required bool random,
  }) => _rpc('battle_choose_book', {
    'p_room_id': roomId,
    'p_book_id': bookId,
    'p_random': random,
  });

  @override
  Future<Map<String, dynamic>> submitRps(String roomId, String choice) =>
      _rpc('battle_submit_rps', {'p_room_id': roomId, 'p_choice': choice});

  @override
  Future<Map<String, dynamic>> submitAnswer(
    String roomId,
    int questionNumber,
    int option,
  ) => _rpc('battle_submit_answer', {
    'p_room_id': roomId,
    'p_question_no': questionNumber,
    'p_option': option,
  });

  @override
  Future<Map<String, dynamic>> heartbeat(String roomId) =>
      _rpc('battle_heartbeat', {'p_room_id': roomId});

  @override
  Future<Map<String, dynamic>> forfeit(String roomId) =>
      _rpc('battle_forfeit', {'p_room_id': roomId});

  @override
  Stream<void> watchRoom(String roomId) {
    if (_channel != null && _watchedRoomId == roomId) {
      return _roomEvents!.stream;
    }
    if (_channel != null) unawaited(stopWatching());
    final events = StreamController<void>.broadcast();
    _roomEvents = events;
    _watchedRoomId = roomId;
    _channel =
        _client
            .channel(
              'battle:$roomId',
              opts: const RealtimeChannelConfig(private: true),
            )
            .onBroadcast(
              event: 'battle_state',
              callback: (_) => events.add(null),
            )
          ..subscribe();
    return events.stream;
  }

  @override
  Future<void> stopWatching() async {
    final channel = _channel;
    final events = _roomEvents;
    _channel = null;
    _roomEvents = null;
    _watchedRoomId = null;
    if (channel != null) await _client.removeChannel(channel);
    if (events != null && !events.isClosed) await events.close();
  }

  static String _secureUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
