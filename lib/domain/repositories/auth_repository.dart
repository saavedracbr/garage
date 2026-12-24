/// Authenticated user identity abstraction decoupled from Firebase Auth.
class AppUser {
  /// Stable Firebase Auth user identifier.
  final String uid;

  /// Optional display name from Google profile.
  final String? displayName;

  /// Optional email address from Google profile.
  final String? email;

  /// Optional profile photo URL.
  final String? photoUrl;

  /// Creates an immutable [AppUser].
  const AppUser({
    required this.uid,
    this.displayName,
    this.email,
    this.photoUrl,
  });

  /// Returns a copy with selectively updated or cleared nullable fields.
  AppUser copyWith({
    String? uid,
    String? displayName,
    bool clearDisplayName = false,
    String? email,
    bool clearEmail = false,
    String? photoUrl,
    bool clearPhotoUrl = false,
  }) {
    return AppUser(
      uid: uid ?? this.uid,
      displayName: clearDisplayName ? null : (displayName ?? this.displayName),
      email: clearEmail ? null : (email ?? this.email),
      photoUrl: clearPhotoUrl ? null : (photoUrl ?? this.photoUrl),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppUser &&
        other.uid == uid &&
        other.displayName == displayName &&
        other.email == email &&
        other.photoUrl == photoUrl;
  }

  @override
  int get hashCode => Object.hash(uid, displayName, email, photoUrl);

  @override
  String toString() => 'AppUser(uid: $uid, displayName: $displayName)';
}

/// Abstract authentication contract implemented by `FirebaseAuthRepository`
/// and `FakeAuthRepository`.
abstract interface class AuthRepository {
  /// Emits the authenticated [AppUser], or `null` when signed out.
  Stream<AppUser?> authStateChanges();

  /// Synchronously returns the currently signed-in user, if any.
  AppUser? get currentUser;

  /// Launches Google Sign-In and returns the authenticated user (or `null` if cancelled).
  Future<AppUser?> signInWithGoogle();

  /// Signs out the current user.
  Future<void> signOut();
}
