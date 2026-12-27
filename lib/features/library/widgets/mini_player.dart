import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:share_plus/share_plus.dart';

import '../../../models/clip_item.dart';
import '../../../services/audio_player_service.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';

/// Docked audio mini player above the bottom navigation bar.
class MiniPlayer extends StatefulWidget {
  final ClipItem clip;
  final AudioPlayerService playerService;
  final VoidCallback onTogglePin;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback onClose;

  const MiniPlayer({
    super.key,
    required this.clip,
    required this.playerService,
    required this.onTogglePin,
    required this.onRename,
    required this.onDelete,
    required this.onClose,
  });

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> {
  static const List<double> _speeds = <double>[1.0, 1.5, 2.0];
  int _speedIndex = 0;

  Future<void> _cycleSpeed() async {
    final next = (_speedIndex + 1) % _speeds.length;
    setState(() => _speedIndex = next);
    await widget.playerService.setSpeed(_speeds[next]);
  }

  Future<void> _share() async {
    final file = File(widget.clip.filePath);
    if (!await file.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('File audio lokal tidak ditemukan.')),
      );
      return;
    }
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(file.path)],
        text: widget.clip.title,
      ),
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final speed = _speeds[_speedIndex];
    final speedLabel = speed == speed.roundToDouble() ? '${speed.toInt()}x' : '${speed}x';

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(
          top: BorderSide(color: p.border, width: 1),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  widget.clip.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: _cycleSpeed,
                style: TextButton.styleFrom(
                  foregroundColor: p.textPrimary,
                  minimumSize: const Size(44, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  speedLabel,
                  style: AppTheme.tabular(
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              IconButton(
                onPressed: widget.onClose,
                icon: Icon(Icons.close, size: 18, color: p.textSecondary),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: EdgeInsets.zero,
                tooltip: 'Tutup pemutar',
              ),
            ],
          ),
          StreamBuilder<Duration>(
            stream: widget.playerService.positionStream,
            builder: (context, posSnap) {
              final position = posSnap.data ?? Duration.zero;
              return StreamBuilder<Duration?>(
                stream: widget.playerService.durationStream,
                builder: (context, durSnap) {
                  final total = durSnap.data ??
                      Duration(milliseconds: widget.clip.durationMs);
                  final maxMs = total.inMilliseconds.clamp(1, 1 << 30).toDouble();
                  final curMs = position.inMilliseconds
                      .clamp(0, maxMs.toInt())
                      .toDouble();
                  return Row(
                    children: <Widget>[
                      Text(
                        _fmt(position),
                        style: AppTheme.tabular(
                          TextStyle(color: p.textSecondary, fontSize: 11),
                        ),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderThemeData(
                            trackHeight: 2,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                            activeTrackColor: p.interactivePrimary,
                            inactiveTrackColor: p.border,
                            thumbColor: p.interactivePrimary,
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                          ),
                          child: Slider(
                            value: curMs,
                            min: 0,
                            max: maxMs,
                            onChanged: (v) {
                              widget.playerService.seek(Duration(milliseconds: v.round()));
                            },
                          ),
                        ),
                      ),
                      Text(
                        _fmt(total),
                        style: AppTheme.tabular(
                          TextStyle(color: p.textSecondary, fontSize: 11),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              StreamBuilder<PlayerState>(
                stream: widget.playerService.playerStateStream,
                builder: (context, snap) {
                  final playing = snap.data?.playing == true &&
                      snap.data?.processingState != ProcessingState.completed;
                  return IconButton(
                    onPressed: widget.playerService.togglePlayPause,
                    icon: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: 26,
                      color: p.interactivePrimary,
                    ),
                    tooltip: playing ? 'Jeda' : 'Putar',
                  );
                },
              ),
              Row(
                children: <Widget>[
                  IconButton(
                    onPressed: widget.onTogglePin,
                    icon: Icon(
                      widget.clip.isPinned
                          ? Icons.push_pin
                          : Icons.push_pin_outlined,
                      size: 19,
                      color: p.textSecondary,
                    ),
                    tooltip: widget.clip.isPinned ? 'Lepas sematan' : 'Sematkan',
                  ),
                  IconButton(
                    onPressed: _share,
                    icon: Icon(Icons.share_outlined, size: 19, color: p.textSecondary),
                    tooltip: 'Bagikan',
                  ),
                  IconButton(
                    onPressed: widget.onRename,
                    icon: Icon(Icons.edit_outlined, size: 19, color: p.textSecondary),
                    tooltip: 'Ubah nama',
                  ),
                  IconButton(
                    onPressed: widget.onDelete,
                    icon: Icon(Icons.delete_outline, size: 19, color: p.recordingRed),
                    tooltip: 'Hapus',
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
