import 'dart:io';

import 'package:flutter/material.dart';

import '../../../models/clip_item.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';

/// Compact Voice-Memos-style clip row with swipe actions for Pin and Delete.
class ClipTile extends StatelessWidget {
  final ClipItem clip;
  final bool isSelected;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;
  final VoidCallback onDelete;
  final VoidCallback onRename;

  const ClipTile({
    super.key,
    required this.clip,
    required this.isSelected,
    required this.isPlaying,
    required this.onTap,
    required this.onTogglePin,
    required this.onDelete,
    required this.onRename,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final hasLocalFile = File(clip.filePath).existsSync();
    final showSyncDot = clip.syncStatus == SyncStatus.synced ||
        clip.syncStatus == SyncStatus.pending ||
        clip.syncStatus == SyncStatus.failed;
    final syncColor = switch (clip.syncStatus) {
      SyncStatus.synced => p.statusGreen,
      SyncStatus.pending => p.statusAmber,
      SyncStatus.failed => p.recordingRed,
      _ => p.textMuted,
    };

    return Dismissible(
      key: ValueKey<String>(clip.id),
      background: Container(
        color: p.surfaceElevated,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Icon(
          clip.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
          color: p.textPrimary,
          size: 20,
        ),
      ),
      secondaryBackground: Container(
        color: p.recordingRed,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: const Icon(Icons.delete_outline, color: Colors.white, size: 20),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          onTogglePin();
          return false;
        }
        onDelete();
        return false;
      },
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          color: isSelected ? p.surfaceElevated : Colors.transparent,
          child: Row(
            children: <Widget>[
              Icon(
                !hasLocalFile
                    ? Icons.cloud_done_outlined
                    : (isSelected && isPlaying
                        ? Icons.pause_circle_outline
                        : Icons.play_circle_outline),
                size: 22,
                color: !hasLocalFile
                    ? p.textMuted
                    : (isSelected ? p.interactivePrimary : p.textSecondary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    GestureDetector(
                      onLongPress: onRename,
                      child: Text(
                        clip.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 15,
                          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasLocalFile
                          ? '${clip.formattedTime} \u2022 ${clip.formattedDuration} \u2022 ${clip.formattedSize}'
                          : '${clip.formattedTime} \u2022 ${clip.formattedDuration} \u2022 Di Cloud',
                      style: AppTheme.tabular(
                        TextStyle(color: p.textSecondary, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              if (clip.isPinned) ...<Widget>[
                Icon(Icons.push_pin_outlined, size: 15, color: p.textSecondary),
                const SizedBox(width: 8),
              ],
              if (showSyncDot)
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: syncColor,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
