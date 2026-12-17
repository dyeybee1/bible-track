import 'dart:io';

import 'package:bible_track/data/books_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Phase 3B SQL book allowlist matches the Flutter Bible catalog', () {
    final migration = File(
      'supabase/migrations/20261215000200_reading_profiles_and_progress.sql',
    ).readAsStringSync();
    final seed = migration
        .split('insert into private.bible_books')[1]
        .split(';')
        .first;
    final sqlBooks = <String, int>{};
    final rows = RegExp(r"\('([a-z0-9]+)',\s*(\d+)\)");
    for (final match in rows.allMatches(seed)) {
      sqlBooks[match.group(1)!] = int.parse(match.group(2)!);
    }
    final flutterBooks = {
      for (final book in allBooks) book.id: book.totalChapters,
    };
    expect(sqlBooks, flutterBooks);
    expect(sqlBooks.length, 73);
    expect(
      sqlBooks.values.fold<int>(0, (sum, chapters) => sum + chapters),
      1334,
    );
  });
}
