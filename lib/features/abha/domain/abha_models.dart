// File: lib/features/abha/domain/abha_models.dart
// Purpose: Synthetic fake ABHA/ABDM response models marking every stub response as non-live test data.

/// Integration status reported by [AbhaAdapter].
enum AbhaIntegrationStatus {
  /// No live ABDM sandbox or production credentials configured; fake stub only.
  notIntegrated('Not connected (Fake sandbox stub only)');

  const AbhaIntegrationStatus(this.label);

  /// Human-readable status label clarifying ABHA/ABDM is not live.
  final String label;
}

/// Fake ABHA M1 profile lookup payload matching synthetic `@sbx` test formats.
class AbhaProfileLookupResult {
  /// Creates a fake [AbhaProfileLookupResult].
  const AbhaProfileLookupResult({
    required this.abhaNumber,
    required this.abhaAddress,
    required this.displayName,
    required this.notice,
    this.isFakeResponse = true,
    this.isVerifiedWithAbdm = false,
  });

  final String abhaNumber;
  final String abhaAddress;
  final String displayName;
  final String notice;

  /// Why: Always true for fake stub responses so callers never treat stubs as real ABHA profiles.
  final bool isFakeResponse;

  /// Why: Always false until a NHA-certified M1/M2/M3 integration exits ABDM Sandbox.
  final bool isVerifiedWithAbdm;
}

/// Fake ABDM M2 HIP care-context link response for adapter testing only.
class AbhaCareContextLinkResult {
  /// Creates a fake [AbhaCareContextLinkResult].
  const AbhaCareContextLinkResult({
    required this.careContextRef,
    required this.milestoneTag,
    required this.notice,
    this.isFakeResponse = true,
    this.isVerifiedWithAbdm = false,
  });

  final String careContextRef;
  final String milestoneTag;
  final String notice;
  final bool isFakeResponse;
  final bool isVerifiedWithAbdm;
}

/// Fake ABDM M3 HIU consent-artefact preview response for adapter testing only.
class AbhaConsentPullResult {
  /// Creates a fake [AbhaConsentPullResult].
  const AbhaConsentPullResult({
    required this.consentRequestId,
    required this.milestoneTag,
    required this.bundleCount,
    required this.notice,
    this.isFakeResponse = true,
    this.isVerifiedWithAbdm = false,
  });

  final String consentRequestId;
  final String milestoneTag;
  final int bundleCount;
  final String notice;
  final bool isFakeResponse;
  final bool isVerifiedWithAbdm;
}
