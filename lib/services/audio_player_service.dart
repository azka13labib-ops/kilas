import 'dart:io';

import 'package:just_audio/just_audio.dart';

import '../models/clip_item.dart';

/// Thin wrapper over `just_audio` for mini-player playback in LibraryScreen.
class AudioPlayerService {
  final AudioPlayer _player = AudioPlayer();
  String? _currentClipId;

  AudioPlayer get player => _player;
  String? get currentClipId => _currentClipId;

  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;

  Future<bool> playClip(ClipItem clip) async {
    final file = File(clip.filePath);
    if (!await file.exists()) {
      return false;
    }

    if (_currentClipId == clip.id) {
      if (_player.playing) {
        await _player.pause();
      } else {
        if (_player.processingState == ProcessingState.completed) {
          await _player.seek(Duration.zero);
        }
        await _player.play();
      }
      return true;
    }

    _currentClipId = clip.id;
    await _player.setFilePath(clip.filePath);
    await _player.play();
    return true;
  }

  Future<void> togglePlayPause() async {
    if (_player.playing) {
      await _player.pause();
    } else {
      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }
      await _player.play();
    }
  }

  Future<void> seek(Duration position) async {
    await _player.seek(position);
  }

  Future<void> setSpeed(double speed) async {
    await _player.setSpeed(speed);
  }

  Future<void> stop() async {
    _currentClipId = null;
    await _player.stop();
  }

  Future<void> dispose() async {
    await _player.dispose();
  }
}
