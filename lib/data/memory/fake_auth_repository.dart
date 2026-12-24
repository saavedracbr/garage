import 'dart:async';

import 'package:garage/domain/repositories/auth_repository.dart';

/// Deterministic in-memory [AuthRepository] for Preview Mode and unit/widget/E2E tests.
///
/// Immediately replays the current [AppUser] (or `null`) to every new subscriber
/// of [authStateChanges] and supports sign-in cancellation, error injection,
/// and imperative user transitions without touching Firebase Auth.
class FakeAuthRepository implements AuthRepository {
  /// Default zero-PII synthetic user used when [signInUser] is omitted.
  static const AppUser defaultSyntheticUser = AppUser(
    uid: 'demo-user-1',
    displayName: 'Usuario Demo',
    email: 'demo@example.invalid',
  );

  AppUser? _currentUser;
  AppUser _signInUser;
  bool _cancelNextSignIn;
  Object? _nextSignInError;
  Object? _nextSignOutError;
  final Duration? _simulatedDelay;
  final Set<StreamController<AppUser?>> _subscribers =
      <StreamController<AppUser?>>{};
  bool _isDisposed = false;
  int _signInCallCount = 0;
  int _signOutCallCount = 0;

  /// Creates a [FakeAuthRepository].
  FakeAuthRepository({
    AppUser? initialUser,
    this._signInUser = defaultSyntheticUser,
    this._cancelNextSignIn = false,
    this._nextSignInError,
    this._nextSignOutError,
    this._simulatedDelay,
  }) : _currentUser = initialUser;

  /// Total number of times [signInWithGoogle] has been invoked.
  int get signInCallCount => _signInCallCount;

  /// Total number of times [signOut] has been invoked.
  int get signOutCallCount => _signOutCallCount;

  @override
  AppUser? get currentUser => _currentUser;

  @override
  Stream<AppUser?> authStateChanges() {
    late StreamController<AppUser?> controller;
    controller = StreamController<AppUser?>(
      onListen: () {
        if (_isDisposed) {
          controller.close();
          return;
        }
        _subscribers.add(controller);
        controller.add(_currentUser);
      },
      onCancel: () {
        _subscribers.remove(controller);
        if (!controller.isClosed) {
          return controller.close();
        }
        return null;
      },
    );
    return controller.stream;
  }

  @override
  Future<AppUser?> signInWithGoogle() async {
    _signInCallCount++;
    if (_simulatedDelay != null) {
      await Future<void>.delayed(_simulatedDelay);
    }
    if (_nextSignInError != null) {
      final Object err = _nextSignInError!;
      _nextSignInError = null;
      throw err;
    }
    if (_cancelNextSignIn) {
      _cancelNextSignIn = false;
      return null;
    }
    setUser(_signInUser);
    return _currentUser;
  }

  @override
  Future<void> signOut() async {
    _signOutCallCount++;
    if (_simulatedDelay != null) {
      await Future<void>.delayed(_simulatedDelay);
    }
    if (_nextSignOutError != null) {
      final Object err = _nextSignOutError!;
      _nextSignOutError = null;
      throw err;
    }
    setUser(null);
  }

  /// Directly updates the active user and notifies all [authStateChanges] listeners.
  void setUser(AppUser? user) {
    _currentUser = user;
    if (_isDisposed) return;
    for (final StreamController<AppUser?> controller
        in List<StreamController<AppUser?>>.of(_subscribers)) {
      if (!controller.isClosed) {
        controller.add(_currentUser);
      }
    }
  }

  /// Configures the [AppUser] returned by subsequent [signInWithGoogle] calls.
  void setNextSignInUser(AppUser user) {
    _signInUser = user;
  }

  /// Configures whether the next [signInWithGoogle] simulates user cancellation.
  void setCancelNextSignIn(bool cancel) {
    _cancelNextSignIn = cancel;
  }

  /// Queues a one-shot error to be thrown by the next [signInWithGoogle] call.
  void setNextSignInError(Object? error) {
    _nextSignInError = error;
  }

  /// Queues a one-shot error to be thrown by the next [signOut] call.
  void setNextSignOutError(Object? error) {
    _nextSignOutError = error;
  }

  /// Closes all active auth-state stream controllers cleanly without blocking
  /// on paused single-subscription listeners.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    final List<StreamController<AppUser?>> controllers =
        List<StreamController<AppUser?>>.of(_subscribers);
    _subscribers.clear();

    final List<Future<void>> closings = <Future<void>>[];
    for (final StreamController<AppUser?> controller in controllers) {
      if (controller.isClosed) continue;
      if (controller.isPaused || !controller.hasListener) {
        unawaited(controller.close());
      } else {
        closings.add(controller.close());
      }
    }
    if (closings.isNotEmpty) {
      await Future.wait(closings);
    }
  }
}
