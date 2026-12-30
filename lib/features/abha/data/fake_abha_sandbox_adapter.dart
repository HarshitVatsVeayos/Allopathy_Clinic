// File: lib/features/abha/data/fake_abha_sandbox_adapter.dart
// Purpose: Fake ABDM Sandbox M1/M2/M3 adapter returning hardcoded synthetic @sbx responses with zero network I/O.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/abha_adapter.dart';
import '../domain/abha_models.dart';

/// Synthetic non-network ABHA stub adapter.
/// Why: Allows future ABDM adapter plumbing and tests without making false ABHA support claims
/// or connecting to live ABDM endpoints prior to HFR/HPR registration and NHA certification.
class FakeAbhaSandboxAdapter implements AbhaAdapter {
  /// Creates a [FakeAbhaSandboxAdapter].
  const FakeAbhaSandboxAdapter();

  static const String _fakeWarning =
      'FAKE ABDM SANDBOX STUB — Not connected to live ABDM/ABHA APIs.';

  @override
  bool get isLiveIntegrated => false;

  @override
  AbhaIntegrationStatus get integrationStatus =>
      AbhaIntegrationStatus.notIntegrated;

  @override
  Future<AbhaProfileLookupResult> lookupFakeSandboxProfile({
    required String syntheticHandle,
  }) async {
    final cleaned = syntheticHandle.trim().isEmpty
        ? 'fake.demo@sbx'
        : syntheticHandle.trim();
    final address = cleaned.contains('@') ? cleaned : '$cleaned@sbx';
    return AbhaProfileLookupResult(
      abhaNumber: '99-0000-0000-0001',
      abhaAddress: address,
      displayName: 'TEST Synthetic Sandbox Profile',
      notice: _fakeWarning,
      isFakeResponse: true,
      isVerifiedWithAbdm: false,
    );
  }

  @override
  Future<AbhaCareContextLinkResult> prepareFakeCareContextLink({
    required String visitId,
    required String patientUhid,
  }) async {
    return AbhaCareContextLinkResult(
      careContextRef: 'FAKE-CC-$patientUhid-$visitId',
      milestoneTag: 'M2-HIP-FAKE',
      notice: _fakeWarning,
      isFakeResponse: true,
      isVerifiedWithAbdm: false,
    );
  }

  @override
  Future<AbhaConsentPullResult> previewFakeConsentPull({
    required String syntheticAbhaAddress,
  }) async {
    return const AbhaConsentPullResult(
      consentRequestId: 'FAKE-CONSENT-SBX-0001',
      milestoneTag: 'M3-HIU-FAKE',
      bundleCount: 0,
      notice: _fakeWarning,
      isFakeResponse: true,
      isVerifiedWithAbdm: false,
    );
  }
}

/// Provider exposing the non-live fake ABHA sandbox stub adapter.
final abhaAdapterProvider = Provider<AbhaAdapter>(
  (ref) => const FakeAbhaSandboxAdapter(),
);
