import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'secure_session_storage.dart' show secureStorage;

/// Read cache for offline viewing (activities, last confirmed balance, rewards).
/// It holds children's names and balances, so it is kept in encrypted storage
/// (Android Keystore / iOS Keychain / WebCrypto), not plain preferences (UAT NJM-021).
class OfflineCache {
  static Future<void> put(String key, Object value) async {
    try {
      await secureStorage.write(key: 'cache:$key', value: jsonEncode({'at': DateTime.now().toIso8601String(), 'v': value}));
    } catch (_) {/* caching is best effort */}
  }

  static Future<CachedValue?> get(String key) async {
    try {
      final s = await secureStorage.read(key: 'cache:$key');
      if (s == null) return null;
      final m = jsonDecode(s) as Map<String, dynamic>;
      return CachedValue(m['v'], DateTime.parse(m['at'] as String));
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearAll() async {
    try {
      final all = await secureStorage.readAll();
      for (final k in all.keys.where((k) => k.startsWith('cache:') || k == OfflineQueue.key)) {
        await secureStorage.delete(key: k);
      }
    } catch (_) {}
    // Older versions kept the cache in plain preferences: remove what is left there.
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys().where((k) => k.startsWith('cache:') || k == OfflineQueue.key)) {
      await p.remove(k);
    }
  }
}

class CachedValue {
  CachedValue(this.value, this.at);
  final dynamic value;
  final DateTime at;
}

/// Loads live data, falls back to the cached copy when offline.
/// Use Map<String, dynamic> or List<dynamic> for T (what JSON decoding returns).
Future<LiveOrCached<T>> liveOrCached<T>(String key, Future<T> Function() load) async {
  try {
    final v = await load();
    await OfflineCache.put(key, v as Object);
    return LiveOrCached(v, live: true);
  } on AppException catch (e) {
    if (!e.isNetwork) rethrow;
    final c = await OfflineCache.get(key);
    if (c == null) rethrow;
    return LiveOrCached(c.value as T, live: false, cachedAt: c.at);
  }
}

class LiveOrCached<T> {
  LiveOrCached(this.value, {required this.live, this.cachedAt});
  final T value;
  final bool live;
  final DateTime? cachedAt;
}

/// A completion prepared offline. It keeps its idempotency key and original
/// local date, so replaying it any number of times creates one submission.
class QueuedSubmission {
  QueuedSubmission({required this.idem, required this.childId, required this.activityId,
      required this.localDate, required this.details, this.activityName = ''});
  final String idem, childId, activityId, localDate, activityName;
  final Map<String, dynamic> details;

  Map<String, dynamic> toJson() => {
        'idem': idem, 'child': childId, 'activity': activityId, 'date': localDate,
        'details': details, 'name': activityName,
      };

  factory QueuedSubmission.fromJson(Map<String, dynamic> j) => QueuedSubmission(
        idem: j['idem'] as String, childId: j['child'] as String, activityId: j['activity'] as String,
        localDate: j['date'] as String, details: Map<String, dynamic>.from(j['details'] as Map),
        activityName: (j['name'] ?? '') as String);
}

class OfflineQueue {
  static const key = 'offline_queue_v1';

  static Future<List<QueuedSubmission>> all() async {
    String? s;
    try {
      s = await secureStorage.read(key: key);
    } catch (_) {}
    if (s == null) {
      // Move a queue saved by an older version into encrypted storage.
      final p = await SharedPreferences.getInstance();
      s = p.getString(key);
      if (s != null) {
        await p.remove(key);
        try {
          await secureStorage.write(key: key, value: s);
        } catch (_) {}
      }
    }
    if (s == null) return [];
    return (jsonDecode(s) as List).map((e) => QueuedSubmission.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  static Future<void> _save(List<QueuedSubmission> items) async {
    await secureStorage.write(key: key, value: jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  static Future<void> add(QueuedSubmission s) async {
    final items = await all();
    if (items.any((e) => e.idem == s.idem)) return;
    items.add(s);
    await _save(items);
  }

  /// Sends queued items. Items the server rejects for a business reason
  /// (limit reached, date too old...) are dropped and reported; network
  /// failures stay queued.
  static Future<SyncResult> sync(Api api) async {
    final items = await all();
    final keep = <QueuedSubmission>[];
    var sent = 0;
    final failed = <String>[];
    for (final s in items) {
      try {
        await api.rpc('submit_activity', {
          'p_child': s.childId, 'p_activity': s.activityId, 'p_idem': s.idem,
          'p_local_date': s.localDate, 'p_details': s.details,
        });
        sent++;
      } on AppException catch (e) {
        if (e.isNetwork || e.code == 'session_expired') {
          keep.add(s);
        } else {
          failed.add('${s.activityName}: ${e.message}');
        }
      }
    }
    await _save(keep);
    return SyncResult(sent, keep.length, failed);
  }
}

class SyncResult {
  SyncResult(this.sent, this.remaining, this.failed);
  final int sent, remaining;
  final List<String> failed;
}
