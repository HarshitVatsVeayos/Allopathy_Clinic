// File: lib/core/network/amplify_service.dart
// Purpose: Initializes Amplify Gen 2 (Auth + API) and executes GraphQL operations without logging PII or tokens.

import 'dart:convert';

import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_flutter/amplify_flutter.dart';

import '../../amplify_outputs.dart' as outputs;

/// Thrown when Cognito requires changing a one-time invitation password (`NEW_PASSWORD_REQUIRED`).
class NewPasswordRequiredException implements Exception {
  /// Creates a [NewPasswordRequiredException].
  const NewPasswordRequiredException();

  @override
  String toString() =>
      'Temporary invitation password must be replaced with a new permanent password.';
}

/// Thin wrapper around Amplify Auth & AppSync GraphQL used only by repositories.
/// Screens must never import or call [AmplifyService] directly.
class AmplifyService {
  bool _configured = false;

  /// Configures Amplify once using generated `amplify_outputs.dart`.
  Future<void> ensureConfigured() async {
    if (_configured || Amplify.isConfigured) {
      _configured = true;
      return;
    }
    await Amplify.addPlugins([AmplifyAuthCognito(), AmplifyAPI()]);
    await Amplify.configure(outputs.amplifyConfig);
    _configured = true;
  }

  /// Signs in a staff user with email and password via Cognito.
  Future<void> signIn({required String email, required String password}) async {
    await ensureConfigured();
    final res = await Amplify.Auth.signIn(
      username: email.trim(),
      password: password,
    );
    if (!res.isSignedIn) {
      if (res.nextStep.signInStep ==
          AuthSignInStep.confirmSignInWithNewPassword) {
        throw const NewPasswordRequiredException();
      }
      throw Exception('Sign-in incomplete: ${res.nextStep.signInStep.name}');
    }
  }

  /// Completes Cognito forced new-password challenge after an invitation login.
  Future<void> confirmNewPassword(String newPassword) async {
    await ensureConfigured();
    final res = await Amplify.Auth.confirmSignIn(
      confirmationValue: newPassword,
    );
    if (!res.isSignedIn) {
      throw Exception(
        'Password setup incomplete: ${res.nextStep.signInStep.name}',
      );
    }
  }

  /// Signs out the current user.
  Future<void> signOut() async {
    if (!Amplify.isConfigured) return;
    await Amplify.Auth.signOut();
  }

  /// Updates the signed-in user's Cognito password.
  Future<void> updatePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    await ensureConfigured();
    await Amplify.Auth.updatePassword(
      oldPassword: oldPassword,
      newPassword: newPassword,
    );
  }

  /// Initiates Cognito TOTP authenticator MFA setup and returns the shared secret + setup URI.
  Future<({String sharedSecret, String setupUri})> setupTotpMfa() async {
    await ensureConfigured();
    final res = await Amplify.Auth.setUpTotp();
    return (
      sharedSecret: res.sharedSecret,
      setupUri: res.getSetupUri(appName: 'VEAYOS Allopathy').toString(),
    );
  }

  /// Confirms and enables Cognito TOTP MFA using the verification code.
  Future<void> verifyTotpMfa(String totpCode) async {
    await ensureConfigured();
    await Amplify.Auth.verifyTotpSetup(totpCode.trim());
  }

  /// Reads verified user attributes and Cognito groups from the active session.
  /// Why: clinicId and role come from Cognito claims, never client state.
  Future<({String userId, String email, String clinicId, String role})?>
  currentUserClaims() async {
    await ensureConfigured();
    final session = await Amplify.Auth.fetchAuthSession();
    if (!session.isSignedIn) return null;

    final user = await Amplify.Auth.getCurrentUser();
    final attrs = await Amplify.Auth.fetchUserAttributes();
    String email = '';
    String clinicId = '';
    for (final a in attrs) {
      if (a.userAttributeKey.key == 'email') email = a.value;
      if (a.userAttributeKey.key == 'custom:clinicId') clinicId = a.value;
    }

    String role = 'Receptionist';
    if (session is CognitoAuthSession) {
      final idToken = session.userPoolTokensResult.valueOrNull?.idToken;
      final groups = idToken?.groups ?? [];
      if (groups.isNotEmpty) role = groups.first;
      if (clinicId.isEmpty) {
        final claim = idToken?.claims.customClaims['custom:clinicId'];
        if (claim is String && claim.isNotEmpty) clinicId = claim;
      }
    }

    return (userId: user.userId, email: email, clinicId: clinicId, role: role);
  }

  /// Executes a GraphQL query or mutation and decodes the named field.
  Future<dynamic> executeGraphQL({
    required String document,
    required String fieldName,
    Map<String, dynamic> variables = const {},
    bool isMutation = false,
  }) async {
    await ensureConfigured();
    final request = GraphQLRequest<String>(
      document: document,
      variables: variables,
    );
    final response = isMutation
        ? await Amplify.API.mutate(request: request).response
        : await Amplify.API.query(request: request).response;

    if (response.hasErrors) {
      throw Exception(response.errors.map((e) => e.message).join('; '));
    }
    final data = response.data;
    if (data == null) return null;
    final decoded = jsonDecode(data) as Map<String, dynamic>;
    final raw = decoded[fieldName];
    if (raw is String) {
      try {
        return jsonDecode(raw);
      } catch (_) {
        return raw;
      }
    }
    return raw;
  }
}
