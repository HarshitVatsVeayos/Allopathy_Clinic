// File: lib/features/abha/domain/abha_adapter.dart
// Purpose: Replaceable ABDM / ABHA adapter boundary isolated behind fake sandbox responses until Sandbox Exit.

import 'abha_models.dart';

/// Replaceable contract for future NHA-certified ABDM M1/M2/M3 gateway workflows.
/// Why: Keeps clinical UI and repositories decoupled from ABDM gateway endpoints until
/// HTC review, NHA functional audit, and CERT-In/STQC WASA certification are complete.
abstract class AbhaAdapter {
  /// Whether live ABDM endpoints are active (`false` in current builds).
  bool get isLiveIntegrated;

  /// Honest status description; must never claim live ABHA support when unintegrated.
  AbhaIntegrationStatus get integrationStatus;

  /// Returns a fake synthetic `@sbx` profile preview (never calls real Aadhaar/ABHA services).
  Future<AbhaProfileLookupResult> lookupFakeSandboxProfile({
    required String syntheticHandle,
  });

  /// Simulates an M2 HIP care-context link response using synthetic data only.
  Future<AbhaCareContextLinkResult> prepareFakeCareContextLink({
    required String visitId,
    required String patientUhid,
  });

  /// Simulates an M3 HIU consent request preview using synthetic data only.
  Future<AbhaConsentPullResult> previewFakeConsentPull({
    required String syntheticAbhaAddress,
  });
}
