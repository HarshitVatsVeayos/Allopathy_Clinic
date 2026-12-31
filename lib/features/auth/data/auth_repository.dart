// File: lib/features/auth/data/auth_repository.dart
// Purpose: Authentication repository abstracting Cognito sign-in, session lookup, and sign-out.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/amplify_service.dart';
import '../domain/auth_models.dart';

/// Contract for staff authentication.
abstract class AuthRepository {
  /// Returns the active session or `null` if signed out.
  Future<AuthSession?> getCurrentSession();

  /// Signs in with email and password and returns the verified [AuthSession].
  Future<AuthSession> signIn({required String email, required String password});

  /// Signs out the current user.
  Future<void> signOut();
}

/// Optional capability for repositories supporting Cognito `NEW_PASSWORD_REQUIRED` challenge.
abstract interface class NewPasswordAuthRepository {
  /// Completes a forced new-password sign-in challenge and returns the active [AuthSession].
  Future<AuthSession> completeNewPassword({required String newPassword});
}

/// Optional capability for repositories supporting Cognito password update & TOTP MFA setup.
abstract interface class SecurityAuthRepository {
  /// Changes the signed-in user's password.
  Future<void> updatePassword({
    required String oldPassword,
    required String newPassword,
  });

  /// Starts TOTP Authenticator setup.
  Future<({String sharedSecret, String setupUri})> setupTotpMfa();

  /// Verifies and activates TOTP Authenticator MFA.
  Future<void> verifyTotpMfa(String totpCode);
}

/// Amplify Cognito implementation of [AuthRepository].
class AmplifyAuthRepository
    implements
        AuthRepository,
        NewPasswordAuthRepository,
        SecurityAuthRepository {
  /// Creates an [AmplifyAuthRepository].
  AmplifyAuthRepository(this._amplify);

  final AmplifyService _amplify;

  @override
  Future<AuthSession?> getCurrentSession() async {
    final claims = await _amplify.currentUserClaims();
    if (claims == null) return null;
    return AuthSession(
      userId: claims.userId,
      email: claims.email,
      clinicId: claims.clinicId,
      role: ClinicRole.fromString(claims.role),
    );
  }

  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async {
    await _amplify.signIn(email: email, password: password);
    final session = await getCurrentSession();
    if (session == null) {
      throw Exception('Signed in, but could not load clinic session.');
    }
    return session;
  }

  @override
  Future<AuthSession> completeNewPassword({required String newPassword}) async {
    await _amplify.confirmNewPassword(newPassword);
    final session = await getCurrentSession();
    if (session == null) {
      throw Exception('Password updated, but could not load clinic session.');
    }
    return session;
  }

  @override
  Future<void> signOut() => _amplify.signOut();

  @override
  Future<void> updatePassword({
    required String oldPassword,
    required String newPassword,
  }) => _amplify.updatePassword(
    oldPassword: oldPassword,
    newPassword: newPassword,
  );

  @override
  Future<({String sharedSecret, String setupUri})> setupTotpMfa() =>
      _amplify.setupTotpMfa();

  @override
  Future<void> verifyTotpMfa(String totpCode) =>
      _amplify.verifyTotpMfa(totpCode);
}

/// Shared [AmplifyService] provider.
final amplifyServiceProvider = Provider<AmplifyService>(
  (ref) => AmplifyService(),
);

/// Repository provider for authentication.
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AmplifyAuthRepository(ref.watch(amplifyServiceProvider)),
);

/// Manages the reactive [AuthSession] state for `go_router` and screens.
class AuthController extends StateNotifier<AsyncValue<AuthSession?>> {
  /// Creates an [AuthController] and loads any existing session.
  AuthController(this._repo) : super(const AsyncValue.loading()) {
    refresh();
  }

  final AuthRepository _repo;

  /// Reloads the current Cognito session.
  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_repo.getCurrentSession);
  }

  /// Signs in with email and password.
  Future<void> signIn({required String email, required String password}) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => _repo.signIn(email: email, password: password),
    );
  }

  /// Completes a pending forced password change (`NEW_PASSWORD_REQUIRED`).
  Future<void> completeNewPassword(String newPassword) async {
    if (_repo case final NewPasswordAuthRepository challengeRepo) {
      state = const AsyncValue.loading();
      state = await AsyncValue.guard(
        () => challengeRepo.completeNewPassword(newPassword: newPassword),
      );
      return;
    }
    state = AsyncValue.error(
      Exception('New password challenge not supported by this auth provider.'),
      StackTrace.current,
    );
  }

  /// Signs out and clears the session.
  Future<void> signOut() async {
    await _repo.signOut();
    state = const AsyncValue.data(null);
  }
}

/// Global auth state provider watched by `go_router` and the app shell.
final authControllerProvider =
    StateNotifierProvider<AuthController, AsyncValue<AuthSession?>>(
      (ref) => AuthController(ref.watch(authRepositoryProvider)),
    );
