import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings.dart';

/// Persists non-sensitive preferences in SharedPreferences and the Discord Webhook URL
/// in FlutterSecureStorage. Never logs the webhook URL.
class SettingsStore {
  SettingsStore._();
  static final SettingsStore instance = SettingsStore._();

  static const _kBufferSec = 'sela_buffer_sec';
  static const _kSampleRate = 'sela_sample_rate';
  static const _kBitrate = 'sela_bitrate_kbps';
  static const _kQuickActionSec = 'sela_quick_action_sec';
  static const _kMaxClips = 'sela_max_clips';
  static const _kMaxStorageMb = 'sela_max_storage_mb';
  static const _kAutoCleanup = 'sela_auto_cleanup';
  static const _kAutoSyncWifi = 'sela_auto_sync_wifi';
  static const _kSyncDest = 'sela_sync_destination';
  static const _kDeleteAfterSync = 'sela_delete_local_after_sync';
  static const _kTheme = 'sela_theme_pref';
  static const _kWebhookUrl = 'sela_discord_webhook_url';

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final sampleRate = prefs.getInt(_kSampleRate) ?? 16000;
    final bitrate = prefs.getInt(_kBitrate) ?? 32;
    return AppSettings(
      bufferSeconds: prefs.getInt(_kBufferSec) ?? 60,
      quality: AudioQualityPreset.fromValues(sampleRate, bitrate),
      quickActionSec: prefs.getInt(_kQuickActionSec) ?? 30,
      maxClips: prefs.getInt(_kMaxClips) ?? 100,
      maxStorageMb: prefs.getInt(_kMaxStorageMb) ?? 0,
      autoCleanup: prefs.getBool(_kAutoCleanup) ?? true,
      autoSyncWifi: prefs.getBool(_kAutoSyncWifi) ?? false,
      syncDestination: SyncDestination.fromString(prefs.getString(_kSyncDest)),
      deleteLocalAfterSync: prefs.getBool(_kDeleteAfterSync) ?? false,
      themePreference: AppThemePreference.fromString(prefs.getString(_kTheme)),
    );
  }

  Future<void> save(AppSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait(<Future<bool>>[
      prefs.setInt(_kBufferSec, s.bufferSeconds),
      prefs.setInt(_kSampleRate, s.quality.sampleRate),
      prefs.setInt(_kBitrate, s.quality.bitrateKbps),
      prefs.setInt(_kQuickActionSec, s.quickActionSec),
      prefs.setInt(_kMaxClips, s.maxClips),
      prefs.setInt(_kMaxStorageMb, s.maxStorageMb),
      prefs.setBool(_kAutoCleanup, s.autoCleanup),
      prefs.setBool(_kAutoSyncWifi, s.autoSyncWifi),
      prefs.setString(_kSyncDest, s.syncDestination.value),
      prefs.setBool(_kDeleteAfterSync, s.deleteLocalAfterSync),
      prefs.setString(_kTheme, s.themePreference.value),
    ]);
  }

  Future<String?> readWebhookUrl() async {
    try {
      final raw = await _secureStorage.read(key: _kWebhookUrl);
      if (raw == null || raw.trim().isEmpty) return null;
      return raw.trim();
    } catch (_) {
      return null;
    }
  }

  Future<void> writeWebhookUrl(String? url) async {
    final trimmed = url?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _secureStorage.delete(key: _kWebhookUrl);
      return;
    }
    await _secureStorage.write(key: _kWebhookUrl, value: trimmed);
  }
}
