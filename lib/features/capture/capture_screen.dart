import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../models/clip_item.dart';
import '../../models/engine_status.dart';
import '../../providers/app_providers.dart';
import '../../services/native_audio_bridge.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/level_meter.dart';
import '../../widgets/permission_banner.dart';

class CaptureScreen extends ConsumerStatefulWidget {
  const CaptureScreen({super.key});

  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen> {
  StreamSubscription<ClipItem>? _clipSub;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _clipSub = ref.read(engineStatusProvider.notifier).onClipSaved.listen((clip) {
        if (!mounted) return;
        setState(() => _saving = false);
        final sec = (clip.durationMs / 1000).round();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Tersimpan \u2022 $sec dtk \u2022 ${clip.formattedSize}',
              style: AppTheme.tabular(const TextStyle(fontSize: 13)),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      });
    });
  }

  @override
  void dispose() {
    _clipSub?.cancel();
    super.dispose();
  }

  Future<void> _requestMic() async {
    await Permission.microphone.request();
    await ref.read(permissionsProvider.notifier).refresh();
  }

  Future<void> _requestNotif() async {
    await Permission.notification.request();
    await ref.read(permissionsProvider.notifier).refresh();
  }

  Future<void> _toggleService() async {
    final perms = ref.read(permissionsProvider);
    final engine = ref.read(engineStatusProvider);

    if (engine.isRecording) {
      HapticFeedback.lightImpact();
      await NativeAudioBridge.instance.stopService();
      return;
    }

    if (!perms.microphone) {
      await _requestMic();
      if (!mounted) return;
      final refreshed = ref.read(permissionsProvider);
      if (!refreshed.microphone) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Izin mikrofon diperlukan untuk mulai merekam.')),
        );
        return;
      }
    }

    HapticFeedback.mediumImpact();
    await NativeAudioBridge.instance.startService();
  }

  Future<void> _saveClip(int durationSec) async {
    if (_saving) return;
    HapticFeedback.lightImpact();
    setState(() => _saving = true);
    await NativeAudioBridge.instance.saveClip(durationSec);
    // Safety reset in case clip is too short (<0.5s) and native skips emit.
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && _saving) {
        setState(() => _saving = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final engine = ref.watch(engineStatusProvider);
    final settings = ref.watch(settingsProvider);
    final perms = ref.watch(permissionsProvider);
    final clipsAsync = ref.watch(clipsProvider);
    final clipCount = clipsAsync.asData?.value.length ?? 0;

    final statusDotColor = switch (engine.state) {
      EngineRunState.recording => p.recordingRed,
      EngineRunState.interrupted => p.statusAmber,
      EngineRunState.error => p.recordingRed,
      EngineRunState.idle => p.textMuted,
    };

    final ramStr = settings.estimatedRamMb.toStringAsFixed(1).replaceAll('.', ',');

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: 12),
            // Minimal header: app name + neutral status pill
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  'Kilas',
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.4,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border, width: 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: statusDotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        engine.state.label,
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            if (!perms.allRequiredGranted) ...<Widget>[
              const SizedBox(height: 16),
              PermissionBanner(
                permissions: perms,
                onRequestMicrophone: _requestMic,
                onRequestNotification: _requestNotif,
              ),
            ],

            if (engine.errorMessage != null && engine.errorMessage!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.statusAmber, width: 1),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.info_outline, size: 16, color: p.statusAmber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        engine.errorMessage!,
                        style: TextStyle(color: p.textPrimary, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const Spacer(),

            // Main calm center readout
            Center(
              child: Text(
                engine.isRecording ? engine.formattedProgress : 'Tidak Aktif',
                style: AppTheme.tabular(
                  TextStyle(
                    color: p.textPrimary,
                    fontSize: engine.isRecording ? 40 : 28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.8,
                  ),
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                engine.isRecording
                    ? 'Buffer ${settings.bufferSeconds} dtk aktif di memori'
                    : 'Tekan Mulai untuk menyiagakan buffer mikrofon',
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 13,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 28),
            LevelMeter(
              level: engine.amplitude,
              active: engine.isRecording,
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  'RAM ~$ramStr MB \u2022 0 kuota',
                  style: AppTheme.tabular(
                    TextStyle(color: p.textMuted, fontSize: 12),
                  ),
                ),
                Text(
                  '$clipCount klip tersimpan',
                  style: AppTheme.tabular(
                    TextStyle(color: p.textMuted, fontSize: 12),
                  ),
                ),
              ],
            ),

            const Spacer(),

            // Quick clip buttons when recording
            if (engine.isRecording) ...<Widget>[
              Builder(
                builder: (context) {
                  final durations = settings.bufferSeconds <= 30
                      ? const <int>[10, 20, 30]
                      : const <int>[15, 30, 60];
                  return Row(
                    children: <Widget>[
                      Expanded(
                        child: _QuickClipButton(
                          label: '${durations[0]} dtk',
                          disabled: _saving,
                          onTap: () => _saveClip(durations[0]),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _QuickClipButton(
                          label: '${durations[1]} dtk',
                          disabled: _saving,
                          onTap: () => _saveClip(durations[1]),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _QuickClipButton(
                          label: '${durations[2]} dtk',
                          disabled: _saving,
                          onTap: () => _saveClip(durations[2]),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
            ],

            // Primary Start / Stop thumb button (no glow, solid flat fill)
            SizedBox(
              height: 54,
              child: ElevatedButton(
                onPressed: _toggleService,
                style: ElevatedButton.styleFrom(
                  backgroundColor: engine.isRecording
                      ? p.recordingRed
                      : p.interactivePrimary,
                  foregroundColor: engine.isRecording
                      ? Colors.white
                      : p.interactiveOnPrimary,
                  elevation: 0,
                  shadowColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  engine.isRecording ? 'Berhenti' : 'Mulai Siaga',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

class _QuickClipButton extends StatelessWidget {
  final String label;
  final bool disabled;
  final VoidCallback onTap;

  const _QuickClipButton({
    required this.label,
    required this.disabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return SizedBox(
      height: 46,
      child: OutlinedButton(
        onPressed: disabled ? null : onTap,
        style: OutlinedButton.styleFrom(
          backgroundColor: p.surface,
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.border, width: 1),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          label,
          style: AppTheme.tabular(
            const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      ),
    );
  }
}
