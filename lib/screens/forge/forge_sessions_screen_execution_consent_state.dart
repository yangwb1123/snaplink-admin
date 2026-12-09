part of 'forge_sessions_screen.dart';

final class _ExecutionConsentSnapshot {
  final ForgeDeviceOwner owner;
  final String conversationID;
  final String? clientInstanceID;
  final int selectionGeneration;
  final int instanceGeneration;
  final int authorizationGeneration;
  final int mutationGeneration;

  const _ExecutionConsentSnapshot({
    required this.owner,
    required this.conversationID,
    required this.clientInstanceID,
    required this.selectionGeneration,
    required this.instanceGeneration,
    required this.authorizationGeneration,
    required this.mutationGeneration,
  });
}

final class _ExecutionConsentProjectionSnapshot {
  final int convergenceGeneration;
  final int sessionGeneration;
  final int resourceGeneration;

  const _ExecutionConsentProjectionSnapshot({
    required this.convergenceGeneration,
    required this.sessionGeneration,
    required this.resourceGeneration,
  });
}

final class _PendingExecutionConsentGrant {
  final _ExecutionConsentSnapshot snapshot;
  final ForgeExecutionConsentGrantRequest request;
  final String idempotencyKey;
  _ExecutionConsentProjectionSnapshot? transportProjection;
  bool hasTransportAttempt = false;

  _PendingExecutionConsentGrant({
    required this.snapshot,
    required this.request,
    required this.idempotencyKey,
  });
}

final class _PendingExecutionConsentRevocation {
  final _ExecutionConsentSnapshot snapshot;
  final String grantID;
  final String idempotencyKey;
  _ExecutionConsentProjectionSnapshot? transportProjection;

  _PendingExecutionConsentRevocation({
    required this.snapshot,
    required this.grantID,
    required this.idempotencyKey,
    required this.transportProjection,
  });
}
