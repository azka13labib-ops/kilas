import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local_db.dart';
import '../data/settings_store.dart';
import '../data/sync_worker.dart';
import '../models/app_settings.dart';
import '../models/clip_item.dart';
import '../models/engine_status.dart';
import '../services/audio_player_service.dart';
import '../services/native_audio_bridge.dart';
import '../services/storage_cleanup.dart';

final audioPlayerServiceProvider = Provider<AudioPlayerService>((ref) {
  final service = AudioPlayerService();
  ref.onDispose(() {
    service.dispose();
  });
  return service;
});

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    _hydrate();
    return const AppSettings();
  }

  Future<void> _hydrate() async {
    final loaded = await SettingsStore.instance.load();
    state = loaded;
    await NativeAudioBridge.instance.updateConfig(
      sampleRate: loaded.quality.sampleRate,
      bitrate: loaded.quality.bitrateKbps,
      bufferSec: loaded.bufferSeconds,
      quickActionSec: loaded.quickActionSec,
    );
  }

  Future<void> update(AppSettings next, {bool syncNative = true}) async {
    state = next;
    await SettingsStore.instance.save(next);
    if (syncNative) {
      await NativeAudioBridge.instance.updateConfig(
        sampleRate: next.quality.sampleRate,
        bitrate: next.quality.bitrateKbps,
        bufferSec: next.bufferSeconds,
        quickActionSec: next.quickActionSec,
      );
    }
    if (next.autoCleanup) {
      final deleted = await StorageCleanupService.enforceLimit(
        autoCleanup: next.autoCleanup,
        maxClips: next.maxClips,
        maxStorageMb: next.maxStorageMb,
      );
      if (deleted > 0) {
        await ref.read(clipsProvider.notifier).reload();
      }
    }
    if (next.autoSyncWifi && next.syncDestination == SyncDestination.discord) {
      await LocalDb.instance.markAllLocalAsPending();
      await SyncWorker.scheduleWifiSync();
      await ref.read(clipsProvider.notifier).reload();
    } else if (!next.autoSyncWifi) {
      await SyncWorker.cancelScheduledSync();
    }
  }
}

final engineStatusProvider = NotifierProvider<EngineStatusNotifier, EngineStatus>(
  EngineStatusNotifier.new,
);

class EngineStatusNotifier extends Notifier<EngineStatus> {
  StreamSubscription<NativeAudioEvent>? _sub;
  final StreamController<ClipItem> _clipSavedController =
      StreamController<ClipItem>.broadcast();

  Stream<ClipItem> get onClipSaved => _clipSavedController.stream;

  @override
  EngineStatus build() {
    _init();
    ref.onDispose(() {
      _sub?.cancel();
      _clipSavedController.close();
    });
    return const EngineStatus();
  }

  Future<void> _init() async {
    final current = await NativeAudioBridge.instance.getEngineStatus();
    state = current;

    _sub = NativeAudioBridge.instance.events.listen((event) async {
      switch (event.type) {
        case 'status':
          state = state.copyWith(
            state: event.state ?? state.state,
            filledSeconds: event.filledSeconds ?? state.filledSeconds,
            capacitySeconds: event.capacitySeconds ?? state.capacitySeconds,
            amplitude: event.amplitude ?? (event.state == EngineRunState.recording ? state.amplitude : 0),
            errorMessage: event.errorMessage,
            clearError: event.errorMessage == null && event.state == EngineRunState.recording,
          );
          break;
        case 'amplitude':
          state = state.copyWith(
            amplitude: event.amplitude ?? 0,
            filledSeconds: event.filledSeconds ?? state.filledSeconds,
            capacitySeconds: event.capacitySeconds ?? state.capacitySeconds,
          );
          break;
        case 'clipSaved':
          final clip = event.savedClip;
          if (clip != null) {
            final settings = ref.read(settingsProvider);
            final clipsDir = await NativeAudioBridge.instance.getClipsDir();
            // Import sidecar into SQLite cleanly (and remove sidecar file).
            await LocalDb.instance.importSidecars(
              clipsDirOverride: clipsDir,
              queueForWifiSync: settings.autoSyncWifi && settings.syncDestination == SyncDestination.discord,
            );
            await StorageCleanupService.enforceLimit(
              autoCleanup: settings.autoCleanup,
              maxClips: settings.maxClips,
              maxStorageMb: settings.maxStorageMb,
            );
            await ref.read(clipsProvider.notifier).reload();
            if (settings.autoSyncWifi && settings.syncDestination == SyncDestination.discord) {
              await SyncWorker.scheduleWifiSync();
            }
            _clipSavedController.add(clip);
          }
          break;
        case 'error':
          state = state.copyWith(errorMessage: event.errorMessage);
          break;
      }
    });
  }

  Future<void> refresh() async {
    final current = await NativeAudioBridge.instance.getEngineStatus();
    state = current;
  }

  void clearAmplitude() {
    state = state.copyWith(amplitude: 0);
  }
}

final permissionsProvider =
    NotifierProvider<PermissionsNotifier, PermissionStatusInfo>(
  PermissionsNotifier.new,
);

class PermissionsNotifier extends Notifier<PermissionStatusInfo> {
  @override
  PermissionStatusInfo build() {
    refresh();
    return const PermissionStatusInfo();
  }

  Future<void> refresh() async {
    state = await NativeAudioBridge.instance.checkPermissions();
  }
}

final clipsProvider = AsyncNotifierProvider<ClipsNotifier, List<ClipItem>>(
  ClipsNotifier.new,
);

class ClipsNotifier extends AsyncNotifier<List<ClipItem>> {
  @override
  Future<List<ClipItem>> build() async {
    final clipsDir = await NativeAudioBridge.instance.getClipsDir();
    final settings = ref.read(settingsProvider);
    await LocalDb.instance.importSidecars(
      clipsDirOverride: clipsDir,
      queueForWifiSync: settings.autoSyncWifi && settings.syncDestination == SyncDestination.discord,
    );
    return LocalDb.instance.getAllClips();
  }

  Future<void> reload() async {
    final clipsDir = await NativeAudioBridge.instance.getClipsDir();
    final settings = ref.read(settingsProvider);
    await LocalDb.instance.importSidecars(
      clipsDirOverride: clipsDir,
      queueForWifiSync: settings.autoSyncWifi && settings.syncDestination == SyncDestination.discord,
    );
    state = AsyncData(await LocalDb.instance.getAllClips());
  }

  Future<void> togglePin(ClipItem item) async {
    await LocalDb.instance.setPinned(item.id, !item.isPinned);
    await reload();
  }

  Future<void> rename(ClipItem item, String newTitle) async {
    final clean = newTitle.trim();
    if (clean.isEmpty) return;
    await LocalDb.instance.renameClip(item.id, clean);
    await reload();
  }

  Future<void> delete(ClipItem item) async {
    final player = ref.read(audioPlayerServiceProvider);
    if (player.currentClipId == item.id) {
      await player.stop();
    }
    await LocalDb.instance.deleteClip(item.id, deleteFile: true);
    await reload();
  }
}

final activePlayerClipProvider = NotifierProvider<ActivePlayerClipNotifier, ClipItem?>(
  ActivePlayerClipNotifier.new,
);

class ActivePlayerClipNotifier extends Notifier<ClipItem?> {
  @override
  ClipItem? build() => null;

  void select(ClipItem? item) => state = item;
}
