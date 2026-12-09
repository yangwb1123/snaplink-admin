part of 'forge_sessions_screen.dart';

extension _ForgeSessionsScreenExecutionConsentRevocation
    on _ForgeSessionsScreenState {
  void _revokeExecutionConsentGrant() {
    final result = _executionConsentGrantResult;
    final owner = widget.executionConsentPreviewOwner;
    final conversationID = _selected?.conversation.id;
    if (result == null ||
        owner == null ||
        conversationID == null ||
        _pendingExecutionConsentRevocation != null) {
      return;
    }
    final pending = _PendingExecutionConsentRevocation(
      snapshot: _captureExecutionConsentSnapshot(owner, conversationID),
      grantID: result.grant.grantID,
      idempotencyKey: newForgeIdempotencyKey(),
      transportProjection: _captureConsentProjection(_selectedClientInstanceID),
    );
    _update(() {
      _pendingExecutionConsentRevocation = pending;
      _executionConsentRevocationError = null;
    });
    unawaited(_submitPendingExecutionConsentRevocation());
  }

  Future<void> _submitPendingExecutionConsentRevocation() async {
    final pending = _pendingExecutionConsentRevocation;
    if (pending == null ||
        _submittingExecutionConsentRevocation ||
        !_pendingExecutionConsentRevocationIsCurrent(pending)) {
      return;
    }
    _update(() {
      _submittingExecutionConsentRevocation = true;
      _executionConsentRevocationError = null;
    });
    pending.transportProjection = _captureConsentProjection(
      pending.snapshot.clientInstanceID,
    );
    try {
      final result = ForgeExecutionConsentRevocationResult.fromJson(
        (await widget.executionConsentRevocationSubmitter!(
          owner: pending.snapshot.owner,
          grantID: pending.grantID,
          idempotencyKey: pending.idempotencyKey,
        )).toJson(),
      );
      _acceptExecutionConsentRevocation(pending, result);
    } catch (error) {
      await _handleExecutionConsentRevocationFailure(pending, error);
    }
  }

  bool _pendingExecutionConsentRevocationIsCurrent(
    _PendingExecutionConsentRevocation pending,
  ) =>
      identical(_pendingExecutionConsentRevocation, pending) &&
      _executionConsentSnapshotIsCurrent(pending.snapshot) &&
      _executionConsentGrantResult?.grant.grantID == pending.grantID &&
      _executionConsentRevocationResult == null &&
      widget.executionConsentRevocationSubmitter != null;

  void _acceptExecutionConsentRevocation(
    _PendingExecutionConsentRevocation pending,
    ForgeExecutionConsentRevocationResult result,
  ) {
    if (result.revocation.grantID != pending.grantID) {
      throw const FormatException(
        'Invalid execution consent revocation binding.',
      );
    }
    if (!_pendingExecutionConsentRevocationIsCurrent(pending)) return;
    if (!_consentProjectionIsCurrent(pending.transportProjection)) {
      _dropExecutionConsentAfterProjectionDrift();
      return;
    }
    _update(() {
      _pendingExecutionConsentRevocation = null;
      _executionConsentRevocationResult = result;
      _executionConsentRevocationError = null;
      _submittingExecutionConsentRevocation = false;
    });
  }

  Future<void> _handleExecutionConsentRevocationFailure(
    _PendingExecutionConsentRevocation pending,
    Object error,
  ) async {
    if (!_pendingExecutionConsentRevocationIsCurrent(pending)) return;
    if (!_consentProjectionIsCurrent(pending.transportProjection)) {
      _dropExecutionConsentAfterProjectionDrift();
      return;
    }
    if (_isAuthorizationFailure(error)) {
      await _clearSessionIfUnauthorized(error);
      return;
    }
    if (_isExecutionConsentConflict(error)) {
      _clearExecutionConsentAfterConflict(
        'Consent state changed. Load a new preview before another action.',
      );
      return;
    }
    _update(() {
      if (_isDeterministicExecutionConsentFailure(error)) {
        _pendingExecutionConsentRevocation = null;
      }
      _submittingExecutionConsentRevocation = false;
      _executionConsentRevocationError = _executionConsentMutationError(error);
    });
  }

  bool _isExecutionConsentConflict(Object error) =>
      error is ForgeConversationsApiException && error.statusCode == 409;

  bool _isDeterministicExecutionConsentFailure(Object error) {
    if (error is! ForgeConversationsApiException) return false;
    final status = error.statusCode;
    return status >= 400 &&
        status < 500 &&
        status != 408 &&
        status != 425 &&
        status != 429;
  }

  String _executionConsentMutationError(Object error) {
    if (!_isDeterministicExecutionConsentFailure(error)) {
      return 'The result is unknown. Retry reuses the exact request and key.';
    }
    return _friendlyError(error, 'Forge rejected the consent mutation.');
  }

  void _clearExecutionConsentAfterConflict(String message) {
    _update(() {
      _clearExecutionConsentPreview();
      _executionConsentGrantError = message;
    });
  }

  void _dropExecutionConsentAfterProjectionDrift() {
    _update(() {
      _clearExecutionConsentPreview();
      _executionConsentGrantError =
          'Client-instance state changed; the late result was not attached.';
    });
  }

  void _discardPendingExecutionConsentGrant() {
    if (_submittingExecutionConsentGrant) return;
    _executionConsentMutationGeneration++;
    _update(() {
      _pendingExecutionConsentGrant = null;
      _executionConsentGrantError = null;
    });
  }

  void _discardPendingExecutionConsentRevocation() {
    if (_submittingExecutionConsentRevocation) return;
    _executionConsentMutationGeneration++;
    _update(() {
      _pendingExecutionConsentRevocation = null;
      _executionConsentRevocationError = null;
    });
  }

  void _clearExecutionConsentMutationState() {
    _dismissExecutionConsentConfirmationDialog();
    _executionConsentMutationGeneration++;
    _pendingExecutionConsentGrant = null;
    _pendingExecutionConsentRevocation = null;
    _executionConsentGrantResult = null;
    _executionConsentRevocationResult = null;
    _executionConsentGrantError = null;
    _executionConsentRevocationError = null;
    _submittingExecutionConsentGrant = false;
    _submittingExecutionConsentRevocation = false;
    _reviewingExecutionConsentGrant = false;
  }

  void _dismissExecutionConsentConfirmationDialog() {
    final route = _executionConsentConfirmationRoute;
    _executionConsentConfirmationRoute = null;
    if (route == null) return;
    _removeExecutionConsentConfirmationRoute(route);
  }

  void _removeExecutionConsentConfirmationRoute(Route<dynamic> route) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = route.navigator;
      if (navigator != null && route.isActive) {
        navigator.removeRoute(route);
      }
    });
  }
}
