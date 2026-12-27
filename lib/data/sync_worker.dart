import 'dart:io';

import 'package:workmanager/workmanager.dart';

import '../models/app_settings.dart';
import '../models/clip_item.dart';
import 'local_db.dart';
import 'settings_store.dart';
import 'sync/discord_webhook_adapter.dart';
import 'sync/noop_sync_adapter.dart';
import 'sync/sync_repository.dart';

const String selaSyncTaskName = 'sela_wifi_sync_task';
const String selaSyncUniqueName = 'sela_wifi_sync_unique';

@pragma('vm:entry-point')
void selaWorkmanagerDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task == selaSyncTaskName) {
      final result = await SyncWorker.runPendingSync();
      return result.allSucceeded || !result.shouldRetry;
    }
    return true;
  });
}

class SyncBatchReport {
  final int syncedCount;
  final int failedCount;
  final bool shouldRetry;
  final String? message;

  const SyncBatchReport({
    required this.syncedCount,
    required this.failedCount,
    this.shouldRetry = false,
    this.message,
  });

  bool get allSucceeded => failedCount == 0;
}

class SyncWorker {
  const SyncWorker._();

  static Future<void> initialize() async {
    await Workmanager().initialize(selaWorkmanagerDispatcher);
  }

  /// Schedules a Wi-Fi-only (`NetworkType.unmetered`) one-off background sync.
  static Future<void> scheduleWifiSync() async {
    await Workmanager().registerOneOffTask(
      selaSyncUniqueName,
      selaSyncTaskName,
      existingWorkPolicy: ExistingWorkPolicy.replace,
      constraints: Constraints(
        networkType: NetworkType.unmetered,
      ),
      backoffPolicy: BackoffPolicy.exponential,
      backoffPolicyDelay: const Duration(minutes: 2),
    );
  }

  static Future<void> cancelScheduledSync() async {
    await Workmanager().cancelByUniqueName(selaSyncUniqueName);
  }

  static Future<SyncRepository> resolveAdapter(AppSettings settings) async {
    if (settings.syncDestination == SyncDestination.discord) {
      final url = await SettingsStore.instance.readWebhookUrl();
      if (url != null && url.isNotEmpty) {
        return DiscordWebhookSyncAdapter(webhookUrl: url);
      }
    }
    return const NoopSyncAdapter();
  }

  static Future<SyncBatchReport> runPendingSync() async {
    final settings = await SettingsStore.instance.load();
    final adapter = await resolveAdapter(settings);
    if (adapter is NoopSyncAdapter) {
      return const SyncBatchReport(
        syncedCount: 0,
        failedCount: 0,
        message: 'Tujuan sync belum diatur.',
      );
    }

    await LocalDb.instance.importSidecars(queueForWifiSync: settings.autoSyncWifi);
    final pending = await LocalDb.instance.getPendingSyncClips();
    if (pending.isEmpty) {
      return const SyncBatchReport(
        syncedCount: 0,
        failedCount: 0,
        message: 'Semua klip sudah tersinkron.',
      );
    }

    int synced = 0;
    int failed = 0;
    bool shouldRetry = false;
    String? lastError;

    for (final clip in pending) {
      final file = File(clip.filePath);
      if (!await file.exists()) {
        await LocalDb.instance.updateSyncState(
          id: clip.id,
          status: SyncStatus.failed,
          error: 'File lokal tidak ditemukan.',
        );
        failed++;
        continue;
      }

      await LocalDb.instance.updateSyncState(
        id: clip.id,
        status: SyncStatus.syncing,
      );

      final result = await adapter.uploadClip(clip, file);
      if (result.success) {
        await LocalDb.instance.updateSyncState(
          id: clip.id,
          status: SyncStatus.synced,
          remoteId: result.remoteId,
          remoteUrl: result.remoteUrl,
          error: null,
        );
        synced++;
        if (settings.deleteLocalAfterSync) {
          try {
            if (await file.exists()) {
              await file.delete();
            }
          } catch (_) {}
        }
      } else {
        await LocalDb.instance.updateSyncState(
          id: clip.id,
          status: SyncStatus.failed,
          error: result.error,
        );
        failed++;
        lastError = result.error;
        if (result.shouldRetry) shouldRetry = true;
      }
    }

    return SyncBatchReport(
      syncedCount: synced,
      failedCount: failed,
      shouldRetry: shouldRetry,
      message: lastError,
    );
  }
}
