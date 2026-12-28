enum ARTrackingState {
  initializing,
  tracking,
  paused,
  stopped,
  error,
}

extension ARTrackingStateX on ARTrackingState {
  String get displayName {
    switch (this) {
      case ARTrackingState.initializing:
        return 'INITIALIZING';
      case ARTrackingState.tracking:
        return 'TRACKING';
      case ARTrackingState.paused:
        return 'PAUSED';
      case ARTrackingState.stopped:
        return 'STOPPED';
      case ARTrackingState.error:
        return 'ERROR';
    }
  }

  static ARTrackingState fromString(String? state) {
    switch (state?.toUpperCase()) {
      case 'TRACKING':
        return ARTrackingState.tracking;
      case 'PAUSED':
        return ARTrackingState.paused;
      case 'STOPPED':
        return ARTrackingState.stopped;
      case 'ERROR':
        return ARTrackingState.error;
      case 'INITIALIZING':
      default:
        return ARTrackingState.initializing;
    }
  }
}

/// Why AR does not know its position (ARCore's TrackingFailureReason).
enum TrackingProblem {
  none,
  tooDark,
  tooFast,
  tooPlain,
  cameraTaken;

  static TrackingProblem fromString(String? reason) => switch (reason) {
        'INSUFFICIENT_LIGHT' => tooDark,
        'EXCESSIVE_MOTION' => tooFast,
        'INSUFFICIENT_FEATURES' => tooPlain,
        'CAMERA_UNAVAILABLE' => cameraTaken,
        _ => none,
      };

  /// What the user can do about it.
  String get advice => switch (this) {
        none => 'Point the phone at the floor and move it slowly.',
        tooDark => 'It is too dark. Turn on the light, or uncover the camera.',
        tooFast => 'The phone moves too fast. Hold it still for a moment.',
        tooPlain => 'The camera sees only a plain surface. Stick a printed page on the wall, '
            'or point the phone at the floor or an edge.',
        cameraTaken => 'Another app uses the camera. Close it, then press Reset.',
      };
}
