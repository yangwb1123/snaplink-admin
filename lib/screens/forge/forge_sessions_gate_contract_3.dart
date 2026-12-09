part of 'forge_sessions_gate.dart';

/// Typed documentation for the unchanged ForgeSessionsGate constructor surface.
abstract interface class _ForgeSessionsGateContract3 {
  /// Enables the separately reviewed execution-consent grant/revoke seam.
  /// Preview enablement never opts a shared Gate into these mutations.
  bool get enableExecutionConsentMutationCandidate;

  /// Explicit candidate origin for both strict consent mutation routes.
  String? get executionConsentMutationCandidateApiOrigin;

  /// Enables the explicitly reviewed metadata-only credential candidate for
  /// a test or candidate harness. Production construction keeps this false.
  bool get enableDeviceCredentialCandidate;

  /// Candidate-only origin for the credential lifecycle POST. It must be
  /// explicit when [enableDeviceCredentialCandidate] is true.
  String? get deviceCredentialCandidateApiOrigin;

  Widget Function(String)? get testScreenBuilder;

  Widget Function(String, String?)? get testScreenBuilderWithRoute;
}
