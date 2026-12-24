import 'dart:async';
import 'dart:developer' as developer;

/// One screen's claim on the camera. Create it together with the screen: a newer
/// claim goes before an older one, however late the older one asks.
class CameraUser {
  static int _count = 0;
  final int _age = _count++;
}

class _Request {
  _Request(this.user, this.open, this.close);

  final CameraUser user;
  final Future<bool> Function() open;
  final Future<void> Function() close;
  final Completer<bool> isOpen = Completer<bool>();
}

/// Decides which screen may use the phone's camera.
///
/// AR and the QR scanner share one camera, and all AR screens share one native
/// session. During a screen change two screens are alive at the same time, so
/// every open and close runs here, one after another:
///  * the previous user is closed, and that has finished, before the next opens;
///  * the newest screen gets the camera; an older one that asks while it is taken
///    (it may be on its way out) waits until the newer one gives it back;
///  * closing by a screen that no longer has the camera does nothing;
///  * a screen that was left before its turn is skipped.
class CameraLease {
  CameraLease();

  /// Replaced only by tests, which need a fresh one each.
  static CameraLease instance = CameraLease();

  CameraUser? _wanted;
  CameraUser? _owner;
  Future<void> Function()? _closeOwner;
  final List<_Request> _waiting = [];

  /// The last job in the queue, or null when nothing is running.
  Future<void>? _last;

  /// Whether the camera is, or is about to be, given to [user].
  bool isWantedBy(CameraUser user) => identical(_wanted, user);

  /// Asks for the camera. The result is whether [open] worked, or false if [user]
  /// gave up or was overtaken first. [close] must leave the camera free, also
  /// after a failed [open].
  Future<bool> acquire(
    CameraUser user, {
    required Future<bool> Function() open,
    required Future<void> Function() close,
  }) {
    final request = _Request(user, open, close);
    _stopWaiting(user);
    final wanted = _wanted;
    if (wanted != null && wanted._age > user._age) {
      _waiting.add(request);
    } else {
      _grant(request);
    }
    return request.isOpen.future;
  }

  /// Gives the camera back. Does nothing if another user has taken it over.
  Future<void> release(CameraUser user) {
    _stopWaiting(user);
    final closed = _enqueue(() async {
      if (identical(_owner, user)) await _closeCurrent();
    });
    if (isWantedBy(user)) {
      _wanted = null;
      if (_waiting.isNotEmpty) {
        _waiting.sort((a, b) => a.user._age.compareTo(b.user._age));
        _grant(_waiting.removeLast());
      }
    }
    return closed;
  }

  void _stopWaiting(CameraUser user) {
    _waiting.removeWhere((request) {
      if (!identical(request.user, user)) return false;
      request.isOpen.complete(false);
      return true;
    });
  }

  void _grant(_Request request) {
    _wanted = request.user;
    _enqueue(() async => request.isOpen.complete(await _open(request)));
  }

  Future<bool> _open(_Request request) async {
    if (!isWantedBy(request.user)) return false;
    await _closeCurrent();
    _owner = request.user;
    _closeOwner = request.close;
    var isOpen = false;
    try {
      isOpen = await request.open();
    } catch (e) {
      developer.log('Opening the camera failed: $e', name: 'PATHLUME.Camera');
    }
    if (!isOpen) await _closeCurrent();
    return isOpen;
  }

  Future<void> _closeCurrent() async {
    final close = _closeOwner;
    _owner = null;
    _closeOwner = null;
    try {
      await close?.call();
    } catch (e) {
      developer.log('Closing the camera failed: $e', name: 'PATHLUME.Camera');
    }
  }

  Future<T> _enqueue<T>(Future<T> Function() work) {
    // Never run directly: screens call this while they are being built.
    final result = (_last ?? Future<void>.value()).then((_) => work());
    late final Future<void> job;
    void finished() {
      if (identical(_last, job)) _last = null;
    }

    job = result.then((_) => finished(), onError: (_) => finished());
    _last = job;
    return result;
  }
}
