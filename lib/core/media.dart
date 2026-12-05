import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'config.dart';

/// Picks a photo, crops it to a centred square, resizes and re-encodes as JPEG.
/// Re-encoding drops all EXIF metadata (including GPS location).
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
  static Future<String?> signedUrl(String? path) async {
    if (path == null || path.isEmpty) return null;
    final c = _signed[path];
    if (c != null && c.$2.isAfter(DateTime.now())) return c.$1;
    try {
      final url = await _bucket.createSignedUrl(path, 3600);
      _signed[path] = (url, DateTime.now().add(const Duration(minutes: 50)));
      return url;
    } catch (_) {
      return null;
    }
  }

  /// Deletes every object in the family's folder (used before family deletion).
  static Future<void> purgeFamily(String familyId) async {
    for (final sub in ['children', 'rewards', 'family']) {
      try {
        final top = await _bucket.list(path: '$familyId/$sub');
        final paths = <String>[];
        for (final o in top) {
          if (o.id == null) {
            final inner = await _bucket.list(path: '$familyId/$sub/${o.name}');
            paths.addAll(inner.map((f) => '$familyId/$sub/${o.name}/${f.name}'));
          } else {
            paths.add('$familyId/$sub/${o.name}');
          }
        }
        await remove(paths);
      } catch (_) {}
    }
  }
}
