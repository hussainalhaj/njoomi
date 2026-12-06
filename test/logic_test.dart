import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:njoomi/core/api.dart';
import 'package:njoomi/core/format.dart';
import 'package:njoomi/core/media.dart';
import 'package:njoomi/core/offline.dart';
import 'package:njoomi/features/child/child_tasks.dart';
import 'package:njoomi/l10n/ar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('activity status', () {
    Map<String, dynamic> a({int approved = 0, int pending = 0, int max = 1, String? day, String? note}) => {
          'approved': approved, 'pending': pending, 'max_per_period': max, 'day_status': day, 'last_review_note': note,
        };

    test('available, pending, done', () {
      expect(activityStatus(a()), 'available');
      expect(activityStatus(a(pending: 1)), 'pending');
      expect(activityStatus(a(approved: 1)), 'done');
    });
    test('multi-per-day stays available until the limit', () {
      expect(activityStatus(a(approved: 1, max: 2)), 'available');
      expect(activityStatus(a(approved: 1, pending: 1, max: 2)), 'pending');
      expect(activityStatus(a(approved: 2, max: 2)), 'done');
    });
    test('excused wins and returned shows review', () {
      expect(activityStatus(a(day: 'excused', approved: 1)), 'excused');
      expect(activityStatus(a(note: 'رتّب السرير')), 'review');
    });
    test('queued offline item is marked', () {
      expect(activityStatus(a(), queued: true), 'offline');
    });
  });

  group('error mapping', () {
    test('server codes map to Arabic', () {
      final e = mapError(const PostgrestException(message: 'INSUFFICIENT_POINTS', code: 'P0001'));
      expect(e.code, 'INSUFFICIENT_POINTS');
      expect(e.message, Ar.errors['INSUFFICIENT_POINTS']);
    });
    test('unknown errors never leak raw text', () {
      expect(mapError(const PostgrestException(message: 'relation x does not exist')).message, Ar.errors['unknown']);
    });
    test('every server error code used by the backend has a translation', () {
      for (final c in ['FORBIDDEN', 'LIMIT_REACHED', 'DUPLICATE', 'OUT_OF_STOCK', 'RATE_LIMITED', 'INVALID_CODE', 'EXCUSED']) {
        expect(Ar.errors.containsKey(c), isTrue, reason: c);
      }
    });
  });

  group('offline queue', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
    });

    test('same idempotency key is queued once and survives serialization', () async {
      final q = QueuedSubmission(idem: 'k1', childId: 'c', activityId: 'a', localDate: '2026-12-05',
          details: {'duration_minutes': 20}, activityName: 'قراءة');
      await OfflineQueue.add(q);
      await OfflineQueue.add(q);
      final all = await OfflineQueue.all();
      expect(all.length, 1);
      expect(all.first.details['duration_minutes'], 20);
      expect(all.first.localDate, '2026-12-05');
    });
  });

  group('photos', () {
    test('square crop, 512px, metadata removed', () {
      final src = img.Image(width: 1200, height: 800);
      src.exif.imageIfd['Make'] = 'Camera';
      final out = processPhoto((Uint8List.fromList(img.encodeJpg(src)), 512));
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, 512);
      expect(decoded.height, 512);
      expect(decoded.exif.imageIfd['Make'], isNull);
    });
  });

  group('format', () {
    test('numbers and stars', () {
      expect(fmtNum(1250), '1,250');
      expect(fmtStars(20), '20 ${Ar.star}');
      expect(asInt('15'), 15);
    });
    test('day labels', () {
      expect(dayLabel('2026-12-05', today: '2026-12-05'), Ar.today);
      expect(dayLabel('2026-12-04', today: '2026-12-05'), Ar.yesterday);
    });
  });
}
