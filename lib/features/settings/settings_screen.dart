import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../data/local_db.dart';
import '../../data/settings_store.dart';
import '../../data/sync/discord_webhook_adapter.dart';
import '../../data/sync_worker.dart';
import '../../models/app_settings.dart';
import '../../providers/app_providers.dart';
import '../../services/native_audio_bridge.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _webhookCtrl = TextEditingController();
  bool _obscureWebhook = true;
  bool _testingWebhook = false;
  bool _syncingNow = false;
  int _totalBytes = 0;

  @override
  void initState() {
    super.initState();
    _loadExtras();
  }

  @override
  void dispose() {
    _webhookCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExtras() async {
    final url = await SettingsStore.instance.readWebhookUrl();
    final bytes = await LocalDb.instance.totalSizeBytes();
    if (!mounted) return;
    _webhookCtrl.text = url ?? '';
    setState(() => _totalBytes = bytes);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _saveWebhookUrl(String value) async {
    await SettingsStore.instance.writeWebhookUrl(value);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          value.trim().isEmpty ? 'URL webhook dihapus.' : 'URL webhook disimpan aman.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _testWebhook() async {
    final url = _webhookCtrl.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi URL Discord Webhook terlebih dahulu.')),
      );
      return;
    }
    setState(() => _testingWebhook = true);
    await SettingsStore.instance.writeWebhookUrl(url);
    final adapter = DiscordWebhookSyncAdapter(webhookUrl: url);
    final ok = await adapter.testConnection();
    if (!mounted) return;
    setState(() => _testingWebhook = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Tes kirim berhasil.'
              : 'Tes kirim gagal. Periksa URL webhook dan koneksi.',
        ),
      ),
    );
  }

  Future<void> _syncNow() async {
    setState(() => _syncingNow = true);
    final report = await SyncWorker.runPendingSync();
    await ref.read(clipsProvider.notifier).reload();
    final bytes = await LocalDb.instance.totalSizeBytes();
    if (!mounted) return;
    setState(() {
      _syncingNow = false;
      _totalBytes = bytes;
    });
    final msg = report.syncedCount > 0 || report.failedCount > 0
        ? 'Berhasil: ${report.syncedCount}, gagal: ${report.failedCount}'
        : (report.message ?? 'Tidak ada klip menunggu sync.');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final settings = ref.watch(settingsProvider);
    final perms = ref.watch(permissionsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: <Widget>[
          Text(
            'Setelan',
            style: TextStyle(
              color: p.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 18),

          _SectionHeader('Perekaman'),
          _InsetGroup(
            children: <Widget>[
              _PickerTile<int>(
                title: 'Durasi Buffer',
                valueLabel: '${settings.bufferSeconds} dtk',
                value: settings.bufferSeconds,
                options: const <int, String>{
                  30: '30 dtk',
                  60: '60 dtk',
                  120: '120 dtk',
                  300: '300 dtk',
                },
                onSelected: (v) => notifier.update(settings.copyWith(bufferSeconds: v)),
              ),
              Divider(height: 1, indent: 14, color: p.border),
              _PickerTile<AudioQualityPreset>(
                title: 'Kualitas Audio',
                valueLabel: settings.quality.label,
                value: settings.quality,
                options: {
                  for (final q in AudioQualityPreset.values) q: '${q.label} (${q.subtitle})',
                },
                onSelected: (v) => notifier.update(settings.copyWith(quality: v)),
              ),
              Divider(height: 1, indent: 14, color: p.border),
              _PickerTile<int>(
                title: 'Aksi Cepat Notifikasi',
                valueLabel: 'Simpan ${settings.quickActionSec} dtk',
                value: settings.quickActionSec,
                options: const <int, String>{
                  15: '15 dtk',
                  30: '30 dtk',
                  45: '45 dtk',
                  60: '60 dtk',
                },
                onSelected: (v) => notifier.update(settings.copyWith(quickActionSec: v)),
              ),
            ],
          ),

          const SizedBox(height: 20),
          _SectionHeader('Penyimpanan'),
          _InsetGroup(
            children: <Widget>[
              _PickerTile<int>(
                title: 'Batas Maksimal Klip',
                valueLabel: '${settings.maxClips} klip',
                value: settings.maxClips,
                options: const <int, String>{
                  50: '50 klip',
                  100: '100 klip',
                  250: '250 klip',
                  500: '500 klip',
                },
                onSelected: (v) => notifier.update(settings.copyWith(maxClips: v)),
              ),
              Divider(height: 1, indent: 14, color: p.border),
              _PickerTile<int>(
                title: 'Batas Ukuran Total',
                valueLabel: settings.maxStorageMb == 0 ? 'Tanpa batas' : '${settings.maxStorageMb} MB',
                value: settings.maxStorageMb,
                options: const <int, String>{
                  0: 'Tanpa batas',
                  50: '50 MB',
                  100: '100 MB',
                  250: '250 MB',
                  500: '500 MB',
                },
                onSelected: (v) => notifier.update(settings.copyWith(maxStorageMb: v)),
              ),
              Divider(height: 1, indent: 14, color: p.border),
              _SwitchTile(
                title: 'Auto-cleanup klip lama',
                subtitle: 'Klip yang disematkan tidak dihapus',
                value: settings.autoCleanup,
                onChanged: (v) => notifier.update(settings.copyWith(autoCleanup: v)),
              ),
              Divider(height: 1, indent: 14, color: p.border),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      'Ruang terpakai',
                      style: TextStyle(color: p.textPrimary, fontSize: 14),
                    ),
                    Text(
                      _formatBytes(_totalBytes),
                      style: AppTheme.tabular(
                        TextStyle(color: p.textSecondary, fontSize: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          _SectionHeader('Cadangan (Wi-Fi)'),
          _InsetGroup(
            children: <Widget>[
              _SwitchTile(
                title: 'Auto-sync via Wi-Fi',
                subtitle: 'Berjalan hanya pada jaringan unmetered',
                value: settings.autoSyncWifi,
                onChanged: (v) => notifier.update(
                  settings.copyWith(autoSyncWifi: v),
                  syncNative: false,
                ),
              ),
              Divider(height: 1, indent: 14, color: p.border),
              _PickerTile<SyncDestination>(
                title: 'Tujuan Cadangan',
                valueLabel: settings.syncDestination.label,
                value: settings.syncDestination,
                options: {
                  for (final d in SyncDestination.values) d: d.label,
                },
                onSelected: (v) => notifier.update(
                  settings.copyWith(syncDestination: v),
                  syncNative: false,
                ),
              ),
              if (settings.syncDestination == SyncDestination.discord) ...<Widget>[
                Divider(height: 1, indent: 14, color: p.border),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      TextField(
                        controller: _webhookCtrl,
                        obscureText: _obscureWebhook,
                        enableSuggestions: false,
                        autocorrect: false,
                        style: TextStyle(color: p.textPrimary, fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'https://discord.com/api/webhooks/...',
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscureWebhook = !_obscureWebhook),
                            icon: Icon(
                              _obscureWebhook
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 18,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                        onSubmitted: _saveWebhookUrl,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _saveWebhookUrl(_webhookCtrl.text),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: p.textPrimary,
                                side: BorderSide(color: p.border, width: 1),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: const Text('Simpan URL', style: TextStyle(fontSize: 13)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _testingWebhook ? null : _testWebhook,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: p.textPrimary,
                                side: BorderSide(color: p.border, width: 1),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(
                                _testingWebhook ? 'Menguji...' : 'Tes Kirim',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, indent: 14, color: p.border),
                _SwitchTile(
                  title: 'Hapus lokal setelah sync',
                  subtitle: 'Hanya dihapus jika upload 2xx berhasil',
                  value: settings.deleteLocalAfterSync,
                  onChanged: (v) => notifier.update(
                    settings.copyWith(deleteLocalAfterSync: v),
                    syncNative: false,
                  ),
                ),
                Divider(height: 1, indent: 14, color: p.border),
                ListTile(
                  title: Text(
                    _syncingNow ? 'Menyinkronkan...' : 'Sync Sekarang',
                    style: TextStyle(color: p.textPrimary, fontSize: 14),
                  ),
                  trailing: _syncingNow
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.textSecondary,
                          ),
                        )
                      : Icon(Icons.sync, size: 18, color: p.textSecondary),
                  onTap: _syncingNow ? null : _syncNow,
                ),
              ],
            ],
          ),

          const SizedBox(height: 20),
          _SectionHeader('Tampilan'),
          _InsetGroup(
            children: <Widget>[
              _PickerTile<AppThemePreference>(
                title: 'Tema',
                valueLabel: settings.themePreference.label,
                value: settings.themePreference,
                options: {
                  for (final t in AppThemePreference.values) t: t.label,
                },
                onSelected: (v) => notifier.update(
                  settings.copyWith(themePreference: v),
                  syncNative: false,
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          _SectionHeader('Sistem'),
          _InsetGroup(
            children: <Widget>[
              ListTile(
                title: Text('Izin Mikrofon', style: TextStyle(color: p.textPrimary, fontSize: 14)),
                trailing: Text(
                  perms.microphone ? 'Aktif' : 'Minta',
                  style: TextStyle(
                    color: perms.microphone ? p.statusGreen : p.statusAmber,
                    fontSize: 13,
                  ),
                ),
                onTap: () async {
                  await Permission.microphone.request();
                  await ref.read(permissionsProvider.notifier).refresh();
                },
              ),
              Divider(height: 1, indent: 14, color: p.border),
              ListTile(
                title: Text('Izin Notifikasi', style: TextStyle(color: p.textPrimary, fontSize: 14)),
                trailing: Text(
                  perms.notification ? 'Aktif' : 'Minta',
                  style: TextStyle(
                    color: perms.notification ? p.statusGreen : p.statusAmber,
                    fontSize: 13,
                  ),
                ),
                onTap: () async {
                  await Permission.notification.request();
                  await ref.read(permissionsProvider.notifier).refresh();
                },
              ),
              Divider(height: 1, indent: 14, color: p.border),
              ListTile(
                title: Text(
                  'Optimasi Baterai',
                  style: TextStyle(color: p.textPrimary, fontSize: 14),
                ),
                subtitle: Text(
                  perms.ignoringBatteryOptimizations
                      ? 'Dikecualikan dari pembatasan baterai'
                      : 'Buka setelan agar service tidak dihentikan OEM',
                  style: TextStyle(color: p.textSecondary, fontSize: 12),
                ),
                trailing: Icon(Icons.chevron_right, size: 18, color: p.textMuted),
                onTap: () => NativeAudioBridge.instance.openBatterySettings(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          color: p.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _InsetGroup extends StatelessWidget {
  final List<Widget> children;
  const _InsetGroup({required this.children});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchTile({
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return SwitchListTile(
      title: Text(title, style: TextStyle(color: p.textPrimary, fontSize: 14)),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: TextStyle(color: p.textSecondary, fontSize: 12)),
      value: value,
      onChanged: onChanged,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
    );
  }
}

class _PickerTile<T> extends StatelessWidget {
  final String title;
  final String valueLabel;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onSelected;

  const _PickerTile({
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.options,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return ListTile(
      title: Text(title, style: TextStyle(color: p.textPrimary, fontSize: 14)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            valueLabel,
            style: AppTheme.tabular(
              TextStyle(color: p.textSecondary, fontSize: 13),
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right, size: 18, color: p.textMuted),
        ],
      ),
      onTap: () async {
        final chosen = await showModalBottomSheet<T>(
          context: context,
          builder: (ctx) {
            final mp = AppPalette.of(ctx);
            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        title,
                        style: TextStyle(
                          color: mp.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  Divider(height: 1, color: mp.border),
                  ...options.entries.map((entry) {
                    final selected = entry.key == value;
                    return ListTile(
                      title: Text(
                        entry.value,
                        style: TextStyle(
                          color: mp.textPrimary,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      trailing: selected
                          ? Icon(Icons.check, size: 18, color: mp.interactivePrimary)
                          : null,
                      onTap: () => Navigator.of(ctx).pop(entry.key),
                    );
                  }),
                  const SizedBox(height: 8),
                ],
              ),
            );
          },
        );
        if (chosen != null) {
          onSelected(chosen);
        }
      },
    );
  }
}
