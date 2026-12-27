enum EngineRunState {
  idle('idle'),
  recording('recording'),
  interrupted('interrupted'),
  error('error');

  final String value;
  const EngineRunState(this.value);

  static EngineRunState fromString(String? raw) {
    for (final s in EngineRunState.values) {
      if (s.value == raw) return s;
    }
    return EngineRunState.idle;
  }

  String get label {
    switch (this) {
      case EngineRunState.idle:
        return 'Tidak Aktif';
      case EngineRunState.recording:
        return 'Siaga';
      case EngineRunState.interrupted:
        return 'Terjeda';
      case EngineRunState.error:
        return 'Gangguan';
    }
  }
}

class EngineStatus {
  final EngineRunState state;
  final double filledSeconds;
  final int capacitySeconds;
  final double amplitude;
  final String? errorMessage;

  const EngineStatus({
    this.state = EngineRunState.idle,
    this.filledSeconds = 0,
    this.capacitySeconds = 60,
    this.amplitude = 0,
    this.errorMessage,
  });

  bool get isRecording => state == EngineRunState.recording;

  EngineStatus copyWith({
    EngineRunState? state,
    double? filledSeconds,
    int? capacitySeconds,
    double? amplitude,
    String? errorMessage,
    bool clearError = false,
  }) {
    return EngineStatus(
      state: state ?? this.state,
      filledSeconds: filledSeconds ?? this.filledSeconds,
      capacitySeconds: capacitySeconds ?? this.capacitySeconds,
      amplitude: amplitude ?? this.amplitude,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  String get formattedProgress {
    final filled = filledSeconds.floor().clamp(0, capacitySeconds);
    return '${_mmss(filled)} / ${_mmss(capacitySeconds)}';
  }

  static String _mmss(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

class PermissionStatusInfo {
  final bool microphone;
  final bool notification;
  final bool ignoringBatteryOptimizations;

  const PermissionStatusInfo({
    this.microphone = false,
    this.notification = false,
    this.ignoringBatteryOptimizations = false,
  });

  bool get allRequiredGranted => microphone && notification;
}
