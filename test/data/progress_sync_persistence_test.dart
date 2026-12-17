import 'dart:typed_data';

import 'package:bible_track/data/books_data.dart';
import 'package:bible_track/data/progress_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'pending marker and offline chapter survive controller recreation',
    () async {
      final box = await Hive.openBox<dynamic>(
        'pending_restart_progress',
        bytes: Uint8List(0),
      );
      final first = ProgressController(box);
      first.markChapterRead(bookById('gen'), 4);
      first.setPendingCloudSync(true);
      first.dispose();

      final restored = ProgressController(box);
      expect(restored.chaptersRead('gen'), contains(4));
      expect(restored.hasPendingCloudSync, isTrue);
      restored.dispose();
    },
  );
}
