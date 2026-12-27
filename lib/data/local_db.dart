import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/clip_item.dart';

/// Local SQLite storage for clips plus safe import of native JSON sidecars.
/// SQLite is opened only from Flutter/Dart to avoid cross-engine lock/corruption.
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();

  static const String _dbName = 'sela_clips.db';
  static const String _table = 'clips';
  Database? _db;

  Future<Database> get database async {
    final existing = _db;
    if (existing != null && existing.isOpen) return existing;

    final dir = await getDatabasesPath();
    final path = p.join(dir, _dbName);
    final db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_table (
            id TEXT PRIMARY KEY,
            file_path TEXT NOT NULL,
            title TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL,
            size_bytes INTEGER NOT NULL,
            sample_rate INTEGER NOT NULL,
            bitrate_kbps INTEGER NOT NULL,
            is_pinned INTEGER NOT NULL DEFAULT 0,
            sync_status TEXT NOT NULL,
            remote_id TEXT NULL,
            remote_url TEXT NULL,
            last_sync_error TEXT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_clips_created_at ON $_table(created_at DESC)',
        );
      },
    );
    _db = db;
    return db;
  }

  Future<void> upsertClip(ClipItem clip) async {
    final db = await database;
    await db.insert(
      _table,
      clip.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> insertIfAbsent(ClipItem clip) async {
    final db = await database;
    await db.insert(
      _table,
      clip.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<List<ClipItem>> getAllClips() async {
    final db = await database;
    final rows = await db.query(_table, orderBy: 'created_at DESC');
    return rows.map(ClipItem.fromMap).toList();
  }

  Future<List<ClipItem>> getPendingSyncClips() async {
    final db = await database;
    final rows = await db.query(
      _table,
      where: 'sync_status IN (?, ?)',
      whereArgs: <Object>[SyncStatus.pending.value, SyncStatus.failed.value],
      orderBy: 'created_at ASC',
    );
    return rows.map(ClipItem.fromMap).toList();
  }

  Future<void> renameClip(String id, String title) async {
    final db = await database;
    await db.update(
      _table,
      <String, Object?>{'title': title.trim()},
      where: 'id = ?',
      whereArgs: <Object>[id],
    );
  }

  Future<void> setPinned(String id, bool pinned) async {
    final db = await database;
    await db.update(
      _table,
      <String, Object?>{'is_pinned': pinned ? 1 : 0},
      where: 'id = ?',
      whereArgs: <Object>[id],
    );
  }

  Future<void> updateSyncState({
    required String id,
    required SyncStatus status,
    String? remoteId,
    String? remoteUrl,
    String? error,
  }) async {
    final db = await database;
    final values = <String, Object?>{
      'sync_status': status.value,
      'last_sync_error': error,
    };
    if (remoteId != null) values['remote_id'] = remoteId;
    if (remoteUrl != null) values['remote_url'] = remoteUrl;
    await db.update(_table, values, where: 'id = ?', whereArgs: <Object>[id]);
  }

  Future<void> markAllLocalAsPending() async {
    final db = await database;
    await db.update(
      _table,
      <String, Object?>{'sync_status': SyncStatus.pending.value},
      where: 'sync_status = ?',
      whereArgs: <Object>[SyncStatus.localOnly.value],
    );
  }

  Future<void> deleteClip(String id, {bool deleteFile = true}) async {
    final db = await database;
    final rows = await db.query(
      _table,
      columns: <String>['file_path'],
      where: 'id = ?',
      whereArgs: <Object>[id],
      limit: 1,
    );
    await db.delete(_table, where: 'id = ?', whereArgs: <Object>[id]);
    if (deleteFile && rows.isNotEmpty) {
      final path = rows.first['file_path'] as String?;
      if (path != null) {
        final f = File(path);
        if (await f.exists()) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    }
  }

  /// Imports any sidecar `.json` files written by native AudioCaptureService
  /// while Flutter was closed, then deletes each imported sidecar.
  Future<int> importSidecars({
    String? clipsDirOverride,
    bool queueForWifiSync = false,
  }) async {
    Directory clipsDir;
    if (clipsDirOverride != null && clipsDirOverride.isNotEmpty) {
      clipsDir = Directory(clipsDirOverride);
    } else {
      final supportDir = await getApplicationSupportDirectory();
      // On Android, getApplicationSupportDirectory() resolves to Context.filesDir.
      clipsDir = Directory(p.join(supportDir.path, 'clips'));
    }

    if (!await clipsDir.exists()) return 0;

    int imported = 0;
    final entities = clipsDir.listSync();
    for (final entity in entities) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final raw = await entity.readAsString();
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final audioPath = decoded['file_path'] as String?;
        if (audioPath == null || !await File(audioPath).exists()) {
          await entity.delete();
          continue;
        }
        final item = ClipItem(
          id: decoded['id'] as String,
          filePath: audioPath,
          title: (decoded['title'] as String?) ?? 'Klip',
          createdAt: (decoded['created_at'] as num).toInt(),
          durationMs: (decoded['duration_ms'] as num).toInt(),
          sizeBytes: (decoded['size_bytes'] as num).toInt(),
          sampleRate: (decoded['sample_rate'] as num?)?.toInt() ?? 16000,
          bitrateKbps: (decoded['bitrate_kbps'] as num?)?.toInt() ?? 32,
          isPinned: false,
          syncStatus: queueForWifiSync ? SyncStatus.pending : SyncStatus.localOnly,
        );
        await insertIfAbsent(item);
        await entity.delete();
        imported++;
      } catch (_) {
        // Leave corrupt sidecar untouched or skip safely without crashing startup.
      }
    }
    return imported;
  }

  Future<int> totalSizeBytes() async {
    final db = await database;
    final result = await db.rawQuery('SELECT COALESCE(SUM(size_bytes), 0) AS total FROM $_table');
    final val = result.first['total'];
    return (val as num?)?.toInt() ?? 0;
  }
}
