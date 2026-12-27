import 'dart:io';

import '../data/local_db.dart';
import '../models/clip_item.dart';

/// Enforces local clip retention limits (count and optional MB cap).
/// Pinned clips (`isPinned == true`) are never auto-deleted.
class StorageCleanupService {
  const StorageCleanupService._();

  static Future<int> enforceLimit({
    required bool autoCleanup,
    required int maxClips,
    int maxStorageMb = 0,
  }) async {
    if (!autoCleanup) return 0;
    if (maxClips <= 0 && maxStorageMb <= 0) return 0;

    final all = await LocalDb.instance.getAllClips();
    if (all.isEmpty) return 0;

    int remainingCount = all.length;
    int remainingBytes = 0;
    for (final c in all) {
      if (File(c.filePath).existsSync()) {
        remainingBytes += c.sizeBytes;
      }
    }

    final maxBytes = maxStorageMb > 0 ? maxStorageMb * 1024 * 1024 : 0;
    // `all` is sorted newest-first, so inspect from oldest backwards.
    final unpinnedOldest = all.reversed.where((ClipItem c) => !c.isPinned);
    int deleted = 0;

    for (final clip in unpinnedOldest) {
      final overCount = maxClips > 0 && remainingCount > maxClips;
      final overBytes = maxBytes > 0 && remainingBytes > maxBytes;
      if (!overCount && !overBytes) break;

      await LocalDb.instance.deleteClip(clip.id, deleteFile: true);
      remainingCount--;
      remainingBytes = (remainingBytes - clip.sizeBytes).clamp(0, 1 << 60);
      deleted++;
    }
    return deleted;
  }
}
