import '../../domain/models/auth_user.dart';

/// Why an auth call failed. Implementations map their own errors onto these
/// so view models never see platform exceptions.
enum AuthFailureKind {
  /// Wrong password, or no account for the email. Never tells which.
  wrongCredentials,

  /// createAccount with an email that already has an account.
  emailInUse,

  /// createAccount with a password the service refuses as too weak.
  weakPassword,

  /// Offline or the service could not be reached.
  network,

  /// The service is rate limiting this device or account (too many attempts).
  tooManyRequests,

  /// Anything else (disabled account, operation not allowed, unknown errors).
  unknown,
}

/// The typed error every [AuthRepository] method throws.
class AuthFailure implements Exception {
  const AuthFailure(this.kind);

  final AuthFailureKind kind;

  @override
  bool operator ==(Object other) => other is AuthFailure && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;

  @override
  String toString() => 'AuthFailure(${kind.name})';
}

/// Email and password accounts. The fake lives in fake_auth_repository.dart;
/// the Firebase implementation arrives with T12.
abstract class AuthRepository {
  /// Emits the current user (or null) on listen, then every change.
  Stream<AuthUser?> authStateChanges();

  /// The signed-in user right now, or null when signed out.
  AuthUser? get currentUser;

  /// Throws [AuthFailure] ([AuthFailureKind.wrongCredentials] for an unknown
  /// email as well as a wrong password).
  Future<AuthUser> signIn(String email, String password);

  /// Creates the account and signs it in. Throws [AuthFailure]
  /// ([AuthFailureKind.emailInUse] when the email is taken).
  Future<AuthUser> createAccount(String email, String password);

  /// Sends a reset email if an account exists. Completes normally for an
  /// unknown email so callers cannot tell whether the account exists.
  /// Any other failure throws [AuthFailure] with the kind the sign-in calls
  /// use: [AuthFailureKind.wrongCredentials] for a malformed email,
  /// [AuthFailureKind.tooManyRequests], [AuthFailureKind.network], or
  /// [AuthFailureKind.unknown] for anything else.
  Future<void> sendPasswordReset(String email);

  Future<void> signOut();
}
