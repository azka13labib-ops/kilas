import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../models/clip_item.dart';
import '../../providers/app_providers.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import 'widgets/clip_tile.dart';
import 'widgets/mini_player.dart';

enum _LibraryFilter {
  all('Semua'),
  pinned('Disematkan'),
  unsynced('Belum Sync');

  final String label;
  const _LibraryFilter(this.label);
}

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  _LibraryFilter _filter = _LibraryFilter.all;
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _playOrSelect(ClipItem item) async {
    final player = ref.read(audioPlayerServiceProvider);
    final ok = await player.playClip(item);
    if (!mounted) return;
    if (!ok) {
      final remoteUrl = item.remoteUrl;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            remoteUrl != null && remoteUrl.isNotEmpty
                ? 'File lokal sudah dihapus. Klip tersimpan di Cloud.'
                : 'File audio lokal sudah tidak tersedia.',
          ),
          action: remoteUrl != null && remoteUrl.isNotEmpty
              ? SnackBarAction(
                  label: 'Salin URL',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: remoteUrl));
                  },
                )
              : null,
        ),
      );
      return;
    }
    ref.read(activePlayerClipProvider.notifier).select(item);
  }

  Future<void> _promptRename(ClipItem item) async {
    final controller = TextEditingController(text: item.title);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final p = AppPalette.of(ctx);
        return AlertDialog(
          title: Text(
            'Ubah Nama Klip',
            style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w600),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 60,
            decoration: const InputDecoration(hintText: 'Judul klip'),
            onSubmitted: (v) => Navigator.of(ctx).pop(v),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Batal', style: TextStyle(color: p.textSecondary)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text),
              child: Text('Simpan', style: TextStyle(color: p.interactivePrimary)),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result != null && result.trim().isNotEmpty) {
      await ref.read(clipsProvider.notifier).rename(item, result);
      final active = ref.read(activePlayerClipProvider);
      if (active?.id == item.id) {
        ref.read(activePlayerClipProvider.notifier).select(item.copyWith(title: result.trim()));
      }
    }
  }

  Future<void> _confirmDelete(ClipItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final p = AppPalette.of(ctx);
        return AlertDialog(
          title: Text(
            'Hapus klip ini?',
            style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w600),
          ),
          content: Text(
            '"${item.title}" akan dihapus dari perangkat ini.',
            style: TextStyle(color: p.textSecondary, fontSize: 14),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Batal', style: TextStyle(color: p.textSecondary)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('Hapus', style: TextStyle(color: p.recordingRed)),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      final active = ref.read(activePlayerClipProvider);
      if (active?.id == item.id) {
        ref.read(activePlayerClipProvider.notifier).select(null);
      }
      await ref.read(clipsProvider.notifier).delete(item);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Klip dihapus.')),
      );
    }
  }

  List<ClipItem> _applyFilters(List<ClipItem> all) {
    final q = _query.trim().toLowerCase();
    return all.where((clip) {
      if (_filter == _LibraryFilter.pinned && !clip.isPinned) return false;
      if (_filter == _LibraryFilter.unsynced && clip.syncStatus == SyncStatus.synced) {
        return false;
      }
      if (q.isNotEmpty && !clip.title.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  String _dateGroupLabel(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final target = DateTime(dt.year, dt.month, dt.day);

    if (target == today) return 'Hari Ini';
    if (target == yesterday) return 'Kemarin';
    const months = <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final clipsAsync = ref.watch(clipsProvider);
    final activeClip = ref.watch(activePlayerClipProvider);
    final playerService = ref.read(audioPlayerServiceProvider);

    return SafeArea(
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      'Klip',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.4,
                      ),
                    ),
                    clipsAsync.maybeWhen(
                      data: (list) => Text(
                        '${list.length} klip',
                        style: AppTheme.tabular(
                          TextStyle(color: p.textMuted, fontSize: 13),
                        ),
                      ),
                      orElse: () => const SizedBox.shrink(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  style: TextStyle(color: p.textPrimary, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Cari judul klip',
                    prefixIcon: Icon(Icons.search, size: 18, color: p.textMuted),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                            icon: Icon(Icons.close, size: 16, color: p.textMuted),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: _LibraryFilter.values.map((f) {
                    final selected = _filter == f;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InkWell(
                        onTap: () => setState(() => _filter = f),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: selected ? p.interactivePrimary : p.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: selected ? p.interactivePrimary : p.border,
                              width: 1,
                            ),
                          ),
                          child: Text(
                            f.label,
                            style: TextStyle(
                              color: selected ? p.interactiveOnPrimary : p.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.border),
          Expanded(
            child: clipsAsync.when(
              loading: () => Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: p.textSecondary,
                ),
              ),
              error: (_, __) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.error_outline, size: 28, color: p.textMuted),
                      const SizedBox(height: 10),
                      Text(
                        'Gagal memuat daftar klip lokal.',
                        style: TextStyle(color: p.textSecondary, fontSize: 14),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => ref.read(clipsProvider.notifier).reload(),
                        child: const Text('Coba Lagi'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (all) {
                final filtered = _applyFilters(all);
                if (filtered.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(Icons.mic_none_outlined, size: 28, color: p.textMuted),
                          const SizedBox(height: 10),
                          Text(
                            all.isEmpty
                                ? 'Belum ada klip tersimpan.'
                                : 'Tidak ada klip yang cocok dengan filter ini.',
                            style: TextStyle(color: p.textSecondary, fontSize: 14),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }

                // Group by date header.
                final items = <_ListEntry>[];
                String? lastHeader;
                for (final clip in filtered) {
                  final header = _dateGroupLabel(clip.createdDateTime);
                  if (header != lastHeader) {
                    lastHeader = header;
                    items.add(_ListEntry.header(header));
                  }
                  items.add(_ListEntry.clip(clip));
                }

                return StreamBuilder<PlayerState>(
                  stream: playerService.playerStateStream,
                  builder: (context, playerSnap) {
                    final isPlaying = playerSnap.data?.playing == true &&
                        playerSnap.data?.processingState != ProcessingState.completed;

                    return RefreshIndicator(
                      onRefresh: () => ref.read(clipsProvider.notifier).reload(),
                      child: ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final entry = items[index];
                          if (entry.header != null) {
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                              child: Text(
                                entry.header!,
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            );
                          }
                          final clip = entry.clip!;
                          final selected = activeClip?.id == clip.id;
                          return Column(
                            children: <Widget>[
                              ClipTile(
                                clip: clip,
                                isSelected: selected,
                                isPlaying: isPlaying,
                                onTap: () => _playOrSelect(clip),
                                onTogglePin: () async {
                                  await ref.read(clipsProvider.notifier).togglePin(clip);
                                  if (selected) {
                                    ref
                                        .read(activePlayerClipProvider.notifier)
                                        .select(clip.copyWith(isPinned: !clip.isPinned));
                                  }
                                },
                                onRename: () => _promptRename(clip),
                                onDelete: () => _confirmDelete(clip),
                              ),
                              Divider(height: 1, indent: 50, color: p.border),
                            ],
                          );
                        },
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (activeClip != null)
            MiniPlayer(
              clip: activeClip,
              playerService: playerService,
              onTogglePin: () async {
                await ref.read(clipsProvider.notifier).togglePin(activeClip);
                ref
                    .read(activePlayerClipProvider.notifier)
                    .select(activeClip.copyWith(isPinned: !activeClip.isPinned));
              },
              onRename: () => _promptRename(activeClip),
              onDelete: () => _confirmDelete(activeClip),
              onClose: () async {
                await playerService.stop();
                ref.read(activePlayerClipProvider.notifier).select(null);
              },
            ),
        ],
      ),
    );
  }
}

class _ListEntry {
  final String? header;
  final ClipItem? clip;

  const _ListEntry.header(this.header) : clip = null;
  const _ListEntry.clip(this.clip) : header = null;
}
