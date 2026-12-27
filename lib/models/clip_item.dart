enum SyncStatus {
  localOnly('local_only'),
  pending('pending'),
  syncing('syncing'),
  synced('synced'),
  failed('failed');

  final String value;
  const SyncStatus(this.value);

  static SyncStatus fromString(String? raw) {
    for (final s in SyncStatus.values) {
      if (s.value == raw) return s;
    }
    return SyncStatus.localOnly;
  }

  String get label {
    switch (this) {
      case SyncStatus.localOnly:
        return 'Lokal';
      case SyncStatus.pending:
        return 'Menunggu Wi-Fi';
      case SyncStatus.syncing:
        return 'Mengirim';
      case SyncStatus.synced:
        return 'Tersimpan di Cloud';
      case SyncStatus.failed:
        return 'Gagal sync';
    }
  }
}

class ClipItem {
  final String id;
  final String filePath;
  final String title;
  final int createdAt; // epoch ms
  final int durationMs;
  final int sizeBytes;
  final int sampleRate;
  final int bitrateKbps;
  final bool isPinned;
  final SyncStatus syncStatus;
  final String? remoteId;
  final String? remoteUrl;
  final String? lastSyncError;

  const ClipItem({
    required this.id,
    required this.filePath,
    required this.title,
    required this.createdAt,
    required this.durationMs,
    required this.sizeBytes,
    required this.sampleRate,
    required this.bitrateKbps,
    this.isPinned = false,
    this.syncStatus = SyncStatus.localOnly,
    this.remoteId,
    this.remoteUrl,
    this.lastSyncError,
  });

  DateTime get createdDateTime => DateTime.fromMillisecondsSinceEpoch(createdAt);

  ClipItem copyWith({
    String? id,
    String? filePath,
    String? title,
    int? createdAt,
    int? durationMs,
    int? sizeBytes,
    int? sampleRate,
    int? bitrateKbps,
    bool? isPinned,
    SyncStatus? syncStatus,
    String? remoteId,
    String? remoteUrl,
    String? lastSyncError,
    bool clearError = false,
  }) {
    return ClipItem(
      id: id ?? this.id,
      filePath: filePath ?? this.filePath,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      durationMs: durationMs ?? this.durationMs,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      sampleRate: sampleRate ?? this.sampleRate,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      isPinned: isPinned ?? this.isPinned,
      syncStatus: syncStatus ?? this.syncStatus,
      remoteId: remoteId ?? this.remoteId,
      remoteUrl: remoteUrl ?? this.remoteUrl,
      lastSyncError: clearError ? null : (lastSyncError ?? this.lastSyncError),
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'file_path': filePath,
      'title': title,
      'created_at': createdAt,
      'duration_ms': durationMs,
      'size_bytes': sizeBytes,
      'sample_rate': sampleRate,
      'bitrate_kbps': bitrateKbps,
      'is_pinned': isPinned ? 1 : 0,
      'sync_status': syncStatus.value,
      'remote_id': remoteId,
      'remote_url': remoteUrl,
      'last_sync_error': lastSyncError,
    };
  }

  factory ClipItem.fromMap(Map<String, dynamic> map) {
    return ClipItem(
      id: map['id'] as String,
      filePath: map['file_path'] as String,
      title: (map['title'] as String?) ?? 'Klip',
      createdAt: (map['created_at'] as num).toInt(),
      durationMs: (map['duration_ms'] as num).toInt(),
      sizeBytes: (map['size_bytes'] as num).toInt(),
      sampleRate: (map['sample_rate'] as num?)?.toInt() ?? 16000,
      bitrateKbps: (map['bitrate_kbps'] as num?)?.toInt() ?? 32,
      isPinned: ((map['is_pinned'] as num?)?.toInt() ?? 0) == 1,
      syncStatus: SyncStatus.fromString(map['sync_status'] as String?),
      remoteId: map['remote_id'] as String?,
      remoteUrl: map['remote_url'] as String?,
      lastSyncError: map['last_sync_error'] as String?,
    );
  }

  String get formattedDuration {
    final totalSec = (durationMs / 1000).round();
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String get formattedTime {
    final dt = createdDateTime;
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String get formattedSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      final kb = (sizeBytes / 1024).round();
      return '$kb KB';
    }
    final mb = sizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}
