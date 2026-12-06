import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'config.dart';

/// Picks a photo, crops it to a centred square, resizes to 512 px and re-encodes
/// as JPEG. Re-encoding drops all EXIF metadata (including GPS location).
/// Profile photos use 512 px; reward pictures use 800 px so they look sharp
/// as large cards in the rewards store.
Future<Uint8List?> pickProcessedPhoto(ImageSource source, {int size = 512}) async {
  final x = await ImagePicker().pickImage(source: source, maxWidth: 2048, maxHeight: 2048);
  if (x == null) return null;
  final raw = await x.readAsBytes();
  return compute(processPhoto, (raw, size));
}

Uint8List processPhoto((Uint8List, int) input) {
  final (raw, size) = input;
  final decoded = img.decodeImage(raw);
  if (decoded == null) throw AppException('INVALID_INPUT');
  final oriented = img.bakeOrientation(decoded);
  final square = img.copyResizeCropSquare(oriented, size: size);
  square.exif = img.ExifData();
  return Uint8List.fromList(img.encodeJpg(square, quality: 85));
}

class Media {
  static final _signed = <String, (String, DateTime)>{};

  static StorageFileApi get _bucket => Supabase.instance.client.storage.from(AppConfig.mediaBucket);

  /// Uploads to the family's private folder and returns the storage path.
  static Future<String> upload(String folderPath, Uint8List jpg) async {
    final path = '$folderPath/${newIdempotencyKey()}.jpg';
    try {
      await _bucket.uploadBinary(path, jpg, fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false));
    } catch (e) {
      throw mapError(e);
    }
    return path;
  }

  static Future<void> remove(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _bucket.remove(paths);
    } catch (_) {}
  }

  /// Short-lived (1 hour) signed URL, cached for 50 minutes.
  /// Requests made close together are signed in one call, and a path already being signed is not signed again
  /// (UAT NJM-027: the rewards screen used to make one slow request per picture).
  static Future<String?> signedUrl(String? path) {
    if (path == null || path.isEmpty) return Future.value(null);
    final c = _signed[path];
    if (c != null && c.$2.isAfter(DateTime.now())) return Future.value(c.$1);
    final waiting = _pending[path];
    if (waiting != null) return waiting.future;
    final done = Completer<String?>();
    _pending[path] = done;
    _flush ??= Timer(const Duration(milliseconds: 40), _signPending);
    return done.future;
  }

  static final _pending = <String, Completer<String?>>{};
  static Timer? _flush;

  static Future<void> _signPending() async {
    _flush = null;
    final batch = Map<String, Completer<String?>>.of(_pending);
    _pending.clear();
    if (batch.isEmpty) return;
    try {
      final signed = await _bucket.createSignedUrls(batch.keys.toList(), 3600);
      for (final s in signed) {
        final done = batch[s.path];
        if (done == null || done.isCompleted || s.signedUrl.isEmpty) continue;
        _signed[s.path] = (s.signedUrl, DateTime.now().add(const Duration(minutes: 50)));
        done.complete(s.signedUrl);
      }
    } catch (_) {/* pictures fall back to their icon */}
    for (final done in batch.values) {
      if (!done.isCompleted) done.complete(null);
    }
  }
}
