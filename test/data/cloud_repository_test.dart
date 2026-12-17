import 'package:bible_track/data/cloud_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'guest cloud reads return empty values without making requests',
    () async {
      final client = SupabaseClient(
        'https://project-ref.supabase.co',
        'sb_publishable_test-key',
      );
      addTearDown(client.dispose);
      final cloud = SupabaseCloudRepository(client);

      expect(await cloud.fetchPrivateProfile(), isNull);
      expect(await cloud.setLeaderboardOptIn(true), isFalse);
      expect(await cloud.fetchPublicProfile('another-user'), isNull);
      expect(await cloud.fetchLeaderboard(), isEmpty);
      expect(await cloud.fetchOwnRank('guest', 0), isNull);
      expect(await cloud.fetchBookFinishers('gen'), isEmpty);
      expect(await cloud.leaderboardStream().first, isEmpty);
    },
  );

  test(
    'default cloud repository stays disabled after Firebase retirement',
    () async {
      final cloud = CloudRepository();
      expect(await cloud.fetchLeaderboard(), isEmpty);
      expect(await cloud.fetchBookFinishers('gen'), isEmpty);
      expect(cloud.currentUserId, isNull);
    },
  );
}
