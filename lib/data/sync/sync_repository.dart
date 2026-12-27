import 'dart:io';

import '../../models/clip_item.dart';

class SyncResult {
  final bool success;
  final String? remoteId;
  final String? remoteUrl;
  final String? error;
  final bool shouldRetry;

  const SyncResult({
    required this.success,
    this.remoteId,
    this.remoteUrl,
    this.error,
    this.shouldRetry = false,
  });

  const SyncResult.ok({this.remoteId, this.remoteUrl})
      : success = true,
        error = null,
        shouldRetry = false;
  
  const SyncResult.fail(this.error, {this.shouldRetry = false})
      : success = false,
        remoteId = null,
        remoteUrl = null;
}

/// Abstract sync repository for cloud backup adapters.
///
/// Architecture note for adding future backends without changing UI or core services:
/// - `SupabaseSyncAdapter`: implement `uploadClip` using Supabase Storage bucket upload
///   plus row insert into a `clips` table, returning the public/signed URL in `remoteUrl`.
/// - `CustomApiSyncAdapter`: implement `uploadClip` as a multipart POST to your
///   Node.js/FastAPI endpoint with bearer auth token stored in `flutter_secure_storage`.
abstract class SyncRepository {
  Future<SyncResult> uploadClip(ClipItem clip, File audioFile);
  Future<bool> testConnection();
}
