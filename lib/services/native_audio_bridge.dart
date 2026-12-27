import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/clip_item.dart';
import '../models/engine_status.dart';

class NativeAudioEvent {
  final String type;
  final EngineRunState? state;
  final double? filledSeconds;
  final int? capacitySeconds;
  final double? amplitude;
  final String? errorMessage;
  final ClipItem? savedClip;

  const NativeAudioEvent({
    required this.type,
    this.state,
    this.filledSeconds,
    this.capacitySeconds,
    this.amplitude,
    this.errorMessage,
    this.savedClip,
  });
}

/// Thin Dart wrapper around Kotlin `CaptureBridge` MethodChannel/EventChannel.
class NativeAudioBridge {
  NativeAudioBridge._();
  static final NativeAudioBridge instance = NativeAudioBridge._();

  static const MethodChannel _methods = MethodChannel('id.sela.app/capture');
  static const EventChannel _events = EventChannel('id.sela.app/capture_events');

  Stream<NativeAudioEvent>? _eventStream;

  bool get isSupported => Platform.isAndroid;

  Stream<NativeAudioEvent> get events {
    if (!isSupported) return const Stream<NativeAudioEvent>.empty();
    return _eventStream ??= _events.receiveBroadcastStream().map((dynamic raw) {
      if (raw is! Map) {
        return const NativeAudioEvent(type: 'unknown');
      }
      final map = Map<String, dynamic>.from(raw);
      final type = (map['type'] as String?) ?? 'unknown';
      if (type == 'clipSaved' && map['clip'] is Map) {
        final clipMap = Map<String, dynamic>.from(map['clip'] as Map);
        return NativeAudioEvent(
          type: type,
          savedClip: ClipItem.fromMap(clipMap),
        );
      }
      return NativeAudioEvent(
        type: type,
        state: map['status'] != null
            ? EngineRunState.fromString(map['status'] as String?)
            : null,
        filledSeconds: (map['filledSeconds'] as num?)?.toDouble(),
        capacitySeconds: (map['capacitySeconds'] as num?)?.toInt(),
        amplitude: (map['amplitude'] as num?)?.toDouble(),
        errorMessage: (map['errorMessage'] ?? map['message']) as String?,
      );
    }).asBroadcastStream();
  }

  Future<void> startService() async {
    if (!isSupported) return;
    await _methods.invokeMethod<bool>('startService');
  }

  Future<void> stopService() async {
    if (!isSupported) return;
    await _methods.invokeMethod<bool>('stopService');
  }

  Future<void> saveClip(int durationSec) async {
    if (!isSupported) return;
    await _methods.invokeMethod<bool>(
      'saveClip',
      <String, Object>{'durationSec': durationSec},
    );
  }

  Future<void> updateConfig({
    required int sampleRate,
    required int bitrate,
    required int bufferSec,
    required int quickActionSec,
  }) async {
    if (!isSupported) return;
    await _methods.invokeMethod<bool>(
      'updateConfig',
      <String, Object>{
        'sampleRate': sampleRate,
        'bitrate': bitrate,
        'bufferSec': bufferSec,
        'quickActionSec': quickActionSec,
      },
    );
  }

  Future<EngineStatus> getEngineStatus() async {
    if (!isSupported) return const EngineStatus();
    final raw = await _methods.invokeMapMethod<String, dynamic>('getEngineStatus');
    if (raw == null) return const EngineStatus();
    return EngineStatus(
      state: EngineRunState.fromString(raw['status'] as String?),
      filledSeconds: (raw['filledSeconds'] as num?)?.toDouble() ?? 0,
      capacitySeconds: (raw['capacitySeconds'] as num?)?.toInt() ?? 60,
    );
  }

  Future<void> openBatterySettings() async {
    if (!isSupported) return;
    await _methods.invokeMethod<bool>('openBatterySettings');
  }

  Future<PermissionStatusInfo> checkPermissions() async {
    if (!isSupported) return const PermissionStatusInfo();
    final raw = await _methods.invokeMapMethod<String, dynamic>('checkPermissions');
    if (raw == null) return const PermissionStatusInfo();
    return PermissionStatusInfo(
      microphone: raw['microphone'] == true,
      notification: raw['notification'] == true,
      ignoringBatteryOptimizations: raw['ignoringBatteryOptimizations'] == true,
    );
  }

  Future<void> setUiForeground(bool foreground) async {
    if (!isSupported) return;
    try {
      await _methods.invokeMethod<bool>(
        'setUiForeground',
        <String, Object>{'foreground': foreground},
      );
    } catch (_) {}
  }

  Future<String?> getClipsDir() async {
    if (!isSupported) return null;
    try {
      return await _methods.invokeMethod<String>('getClipsDir');
    } catch (_) {
      return null;
    }
  }
}
