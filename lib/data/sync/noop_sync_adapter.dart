import 'dart:io';

import '../../models/clip_item.dart';
import 'sync_repository.dart';

/// Default adapter when cloud sync is disabled.
class NoopSyncAdapter implements SyncRepository {
  const NoopSyncAdapter();

  @override
  Future<SyncResult> uploadClip(ClipItem clip, File audioFile) async {
    return const SyncResult.fail('Sync dimatikan');
  }

  @override
  Future<bool> testConnection() async => false;
}
