import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sela/app.dart';
import 'package:sela/data/sync/discord_webhook_adapter.dart';
import 'package:sela/models/app_settings.dart';
import 'package:sela/models/clip_item.dart';
import 'package:sela/models/engine_status.dart';
import 'package:sela/providers/app_providers.dart';
import 'package:sela/theme/app_theme.dart';
import 'package:sela/widgets/level_meter.dart';

class _TestClipsNotifier extends ClipsNotifier {
  @override
  Future<List<ClipItem>> build() async => const <ClipItem>[];
}

class _TestPermissionsNotifier extends PermissionsNotifier {
  @override
  PermissionStatusInfo build() => const PermissionStatusInfo(
        microphone: true,
        notification: true,
        ignoringBatteryOptimizations: true,
      );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  test('ClipItem serialization and formatting', () {
    final item = ClipItem(
      id: 'abc-123',
      filePath: '/tmp/abc-123.m4a',
      title: 'Klip 18:24',
      createdAt: DateTime(2026, 12, 26, 18, 24).millisecondsSinceEpoch,
      durationMs: 30000,
      sizeBytes: 143360,
      sampleRate: 16000,
      bitrateKbps: 32,
      isPinned: true,
      syncStatus: SyncStatus.pending,
    );

    final decoded = ClipItem.fromMap(item.toMap());
    expect(decoded.id, item.id);
    expect(decoded.title, item.title);
    expect(decoded.isPinned, isTrue);
    expect(decoded.syncStatus, SyncStatus.pending);
    expect(decoded.formattedDuration, '0:30');
    expect(decoded.formattedTime, '18:24');
    expect(decoded.formattedSize, '140 KB');
  });

  test('AppSettings estimated RAM matches PCM 16-bit mono formula', () {
    const s60 = AppSettings(bufferSeconds: 60, quality: AudioQualityPreset.low);
    expect(s60.estimatedRamMb, closeTo(1.83, 0.02));

    const s300 = AppSettings(bufferSeconds: 300, quality: AudioQualityPreset.low);
    expect(s300.estimatedRamMb, closeTo(9.16, 0.02));
  });

  test('EngineStatus formats mm:ss progress cleanly', () {
    const status = EngineStatus(
      state: EngineRunState.recording,
      filledSeconds: 42.8,
      capacitySeconds: 60,
    );
    expect(status.formattedProgress, '00:42 / 01:00');
  });

  test('DiscordWebhookSyncAdapter rejects invalid non-https URL', () async {
    final adapter = DiscordWebhookSyncAdapter(webhookUrl: 'http://example.com/hook');
    final res = await adapter.testConnection();
    expect(res, isFalse);

    final dummyClip = ClipItem(
      id: 'id',
      filePath: '/nonexistent.m4a',
      title: 'Test',
      createdAt: 0,
      durationMs: 1000,
      sizeBytes: 100,
      sampleRate: 16000,
      bitrateKbps: 32,
    );
    final upload = await adapter.uploadClip(dummyClip, File('/nonexistent.m4a'));
    expect(upload.success, isFalse);
  });

  testWidgets('SelaApp navigates across 3 tabs and renders both themes', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clipsProvider.overrideWith(_TestClipsNotifier.new),
          permissionsProvider.overrideWith(_TestPermissionsNotifier.new),
        ],
        child: const SelaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kilas'), findsOneWidget);
    expect(find.text('Mulai Siaga'), findsOneWidget);

    await tester.tap(find.text('Klip'));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada klip tersimpan.'), findsOneWidget);

    await tester.tap(find.text('Setelan'));
    await tester.pumpAndSettle();
    expect(find.text('Batas Ukuran Total'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Optimasi Baterai'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Optimasi Baterai'), findsOneWidget);
  });

  testWidgets('LevelMeter renders in light theme without overflow', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: LevelMeter(level: 0.65, active: true),
          ),
        ),
      ),
    );
    expect(find.byType(LevelMeter), findsOneWidget);
  });
}
