import 'package:flutter/material.dart';

enum AudioQualityPreset {
  low(16000, 32, 'Hemat', '16 kHz / 32 kbps'),
  balanced(24000, 48, 'Seimbang', '24 kHz / 48 kbps'),
  clear(48000, 64, 'Jernih', '48 kHz / 64 kbps');

  final int sampleRate;
  final int bitrateKbps;
  final String label;
  final String subtitle;

  const AudioQualityPreset(this.sampleRate, this.bitrateKbps, this.label, this.subtitle);

  static AudioQualityPreset fromValues(int sampleRate, int bitrateKbps) {
    for (final p in AudioQualityPreset.values) {
      if (p.sampleRate == sampleRate && p.bitrateKbps == bitrateKbps) return p;
    }
    return AudioQualityPreset.low;
  }
}

enum SyncDestination {
  off('off', 'Mati'),
  discord('discord', 'Discord Webhook');

  final String value;
  final String label;
  const SyncDestination(this.value, this.label);

  static SyncDestination fromString(String? raw) {
    return raw == 'discord' ? SyncDestination.discord : SyncDestination.off;
  }
}

enum AppThemePreference {
  dark('dark', 'Gelap', ThemeMode.dark),
  light('light', 'Terang', ThemeMode.light),
  system('system', 'Ikuti Sistem', ThemeMode.system);

  final String value;
  final String label;
  final ThemeMode mode;
  const AppThemePreference(this.value, this.label, this.mode);

  static AppThemePreference fromString(String? raw) {
    for (final t in AppThemePreference.values) {
      if (t.value == raw) return t;
    }
    return AppThemePreference.dark;
  }
}

class AppSettings {
  final int bufferSeconds;
  final AudioQualityPreset quality;
  final int quickActionSec;
  final int maxClips;
  final int maxStorageMb; // 0 = no MB limit
  final bool autoCleanup;
  final bool autoSyncWifi;
  final SyncDestination syncDestination;
  final bool deleteLocalAfterSync;
  final AppThemePreference themePreference;

  const AppSettings({
    this.bufferSeconds = 60,
    this.quality = AudioQualityPreset.low,
    this.quickActionSec = 30,
    this.maxClips = 100,
    this.maxStorageMb = 0,
    this.autoCleanup = true,
    this.autoSyncWifi = false,
    this.syncDestination = SyncDestination.off,
    this.deleteLocalAfterSync = false,
    this.themePreference = AppThemePreference.dark,
  });

  /// Estimated RAM used by PCM 16-bit mono circular buffer.
  double get estimatedRamMb {
    final bytes = quality.sampleRate * 2 * bufferSeconds;
    return bytes / (1024 * 1024);
  }

  AppSettings copyWith({
    int? bufferSeconds,
    AudioQualityPreset? quality,
    int? quickActionSec,
    int? maxClips,
    int? maxStorageMb,
    bool? autoCleanup,
    bool? autoSyncWifi,
    SyncDestination? syncDestination,
    bool? deleteLocalAfterSync,
    AppThemePreference? themePreference,
  }) {
    return AppSettings(
      bufferSeconds: bufferSeconds ?? this.bufferSeconds,
      quality: quality ?? this.quality,
      quickActionSec: quickActionSec ?? this.quickActionSec,
      maxClips: maxClips ?? this.maxClips,
      maxStorageMb: maxStorageMb ?? this.maxStorageMb,
      autoCleanup: autoCleanup ?? this.autoCleanup,
      autoSyncWifi: autoSyncWifi ?? this.autoSyncWifi,
      syncDestination: syncDestination ?? this.syncDestination,
      deleteLocalAfterSync: deleteLocalAfterSync ?? this.deleteLocalAfterSync,
      themePreference: themePreference ?? this.themePreference,
    );
  }
}
