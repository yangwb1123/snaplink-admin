part of 'forge_sessions_screen.dart';

extension _ForgeSessionsScreenExecutionConsentMutations
    on _ForgeSessionsScreenState {
  ForgeExecutionConsentPreview? get _actionableExecutionConsentPreview {
    final preview = _fetchedExecutionConsentPreview;
    if (widget.executionConsentPreviewOwner == null ||
        widget.executionConsentGrantSubmitter == null ||
        widget.executionConsentRevocationSubmitter == null ||
        preview == null ||
        _loadingExecutionConsentPreview ||
        _executionConsentPreviewStale ||
        _executionConsentPreviewError != null ||
        _selected?.conversation.id != preview.conversationID ||
        !_conversationVisibleFromSelectedClientInstance(
          preview.conversationID,
        )) {
      return null;
    }
    return ForgeExecutionConsentPreview.fromJson(preview.toJson());
  }

  ForgeExecutionConsentPreview? get _executionConsentMutationDisplayPreview {
    final pending = _pendingExecutionConsentGrant;
    final preview = _fetchedExecutionConsentPreview;
    if (pending == null ||
        preview == null ||
        !_executionConsentSnapshotIsCurrent(pending.snapshot) ||
        preview.conversationID != pending.snapshot.conversationID ||
        widget.executionConsentGrantSubmitter == null ||
        widget.executionConsentRevocationSubmitter == null) {
      return _actionableExecutionConsentPreview;
    }
    return ForgeExecutionConsentPreview.fromJson(preview.toJson());
  }

  _ExecutionConsentSnapshot _captureExecutionConsentSnapshot(
    ForgeDeviceOwner owner,
    String conversationID,
  ) => _ExecutionConsentSnapshot(
    owner: ForgeDeviceOwner.fromJson(owner.toJson()),
    conversationID: conversationID,
    clientInstanceID: _selectedClientInstanceID,
    selectionGeneration: _executionConsentSelectionGeneration,
    instanceGeneration: _clientInstanceFilterGeneration,
    authorizationGeneration: _authorizationGeneration,
    mutationGeneration: _executionConsentMutationGeneration,
  );

  bool _executionConsentSnapshotIsCurrent(_ExecutionConsentSnapshot snapshot) =>
      mounted &&
      !_sessionViewInvalidated &&
      !_authorizationInvalidated &&
      snapshot.authorizationGeneration == _authorizationGeneration &&
      snapshot.selectionGeneration == _executionConsentSelectionGeneration &&
      snapshot.instanceGeneration == _clientInstanceFilterGeneration &&
      snapshot.mutationGeneration == _executionConsentMutationGeneration &&
      snapshot.owner == widget.executionConsentPreviewOwner &&
      snapshot.conversationID == _selected?.conversation.id &&
      snapshot.clientInstanceID == _selectedClientInstanceID;

  _ExecutionConsentProjectionSnapshot? _captureConsentProjection(
    String? clientInstanceID,
  ) => clientInstanceID == null
      ? null
      : _ExecutionConsentProjectionSnapshot(
          convergenceGeneration:
              _clientInstanceSessionResourceConvergenceGeneration,
          sessionGeneration: _clientInstanceSessionViewGeneration,
          resourceGeneration: _clientInstanceResourceViewGeneration,
        );

  bool _consentProjectionIsCurrent(
    _ExecutionConsentProjectionSnapshot? snapshot,
  ) =>
      snapshot == null ||
      (snapshot.convergenceGeneration ==
              _clientInstanceSessionResourceConvergenceGeneration &&
          snapshot.sessionGeneration == _clientInstanceSessionViewGeneration &&
          snapshot.resourceGeneration == _clientInstanceResourceViewGeneration);

  Future<void> _reviewExecutionConsentGrant(BuildContext context) async {
    final preview = _actionableExecutionConsentPreview;
    if (preview == null ||
        _reviewingExecutionConsentGrant ||
        _pendingExecutionConsentGrant != null) {
      return;
    }
    final reviewSnapshot = _captureExecutionConsentSnapshot(
      widget.executionConsentPreviewOwner!,
      preview.conversationID,
    );
    _update(() => _reviewingExecutionConsentGrant = true);
    final expiry = await showForgeExecutionConsentConfirmationDialog(
      context: context,
      preview: preview,
      nowMS: DateTime.now().millisecondsSinceEpoch,
      onPresented: (route) {
        if (!mounted ||
            !_reviewingExecutionConsentGrant ||
            !_executionConsentSnapshotIsCurrent(reviewSnapshot)) {
          _removeExecutionConsentConfirmationRoute(route);
          return;
        }
        _executionConsentConfirmationRoute = route;
      },
    );
    _executionConsentConfirmationRoute = null;
    if (!mounted) return;
    _update(() => _reviewingExecutionConsentGrant = false);
    final current = _actionableExecutionConsentPreview;
    if (expiry == null ||
        !_executionConsentSnapshotIsCurrent(reviewSnapshot) ||
        current == null ||
        jsonEncode(current.toJson()) != jsonEncode(preview.toJson())) {
      return;
    }
    _prepareExecutionConsentGrant(current, expiry);
  }

  void _prepareExecutionConsentGrant(
    ForgeExecutionConsentPreview preview,
    int expiry,
  ) {
    try {
      final request = ForgeExecutionConsentGrantRequest.fromPreview(
        preview: preview,
        expiresAtMS: expiry,
        nowMS: DateTime.now().millisecondsSinceEpoch,
      );
      final pending = _PendingExecutionConsentGrant(
        snapshot: _captureExecutionConsentSnapshot(
          widget.executionConsentPreviewOwner!,
          preview.conversationID,
        ),
        request: request,
        idempotencyKey: newForgeIdempotencyKey(),
      );
      _update(() {
        _pendingExecutionConsentGrant = pending;
        _executionConsentGrantError = null;
      });
      unawaited(_submitPendingExecutionConsentGrant());
    } on FormatException {
      _update(() {
        _executionConsentGrantError =
            'Expiry must be future and within maximum TTL.';
      });
    }
  }

  Future<void> _submitPendingExecutionConsentGrant() async {
    final pending = _pendingExecutionConsentGrant;
    if (pending == null || _submittingExecutionConsentGrant) {
      return;
    }
    if (!_pendingExecutionConsentGrantIdentityIsCurrent(pending)) return;
    if (!_pendingExecutionConsentGrantIsCurrent(pending)) {
      _cancelUnsentGrantAfterPreviewDrift(pending);
      return;
    }
    if (!pending.hasTransportAttempt &&
        pending.request.expiresAtMS <= DateTime.now().millisecondsSinceEpoch) {
      _clearExpiredPendingExecutionConsentGrant(pending);
      return;
    }
    _update(() {
      _submittingExecutionConsentGrant = true;
      _executionConsentGrantError = null;
    });
    if (!await _refreshExecutionConsentInstanceBeforeGrant(pending)) {
      return;
    }
    if (!_pendingExecutionConsentGrantIdentityIsCurrent(pending)) return;
    if (!_pendingExecutionConsentGrantIsCurrent(pending)) {
      _cancelUnsentGrantAfterPreviewDrift(pending);
      return;
    }
    if (!pending.hasTransportAttempt &&
        pending.request.expiresAtMS <= DateTime.now().millisecondsSinceEpoch) {
      _clearExpiredPendingExecutionConsentGrant(pending);
      return;
    }
    pending.transportProjection = _captureConsentProjection(
      pending.snapshot.clientInstanceID,
    );
    pending.hasTransportAttempt = true;
    await _sendExecutionConsentGrant(pending);
  }

  bool _pendingExecutionConsentGrantIsCurrent(
    _PendingExecutionConsentGrant pending,
  ) {
    if (!_pendingExecutionConsentGrantIdentityIsCurrent(pending)) {
      return false;
    }
    if (pending.hasTransportAttempt) return true;
    final preview = _actionableExecutionConsentPreview;
    return preview != null &&
        preview.conversationID == pending.request.expectedConversationID &&
        preview.projectID == pending.request.expectedProjectID &&
        preview.profileID == pending.request.expectedProfileID &&
        preview.profileSHA256 == pending.request.expectedProfileSHA256 &&
        preview.maximumTTLMS == pending.request.maximumTTLMS;
  }

  bool _pendingExecutionConsentGrantIdentityIsCurrent(
    _PendingExecutionConsentGrant pending,
  ) =>
      identical(_pendingExecutionConsentGrant, pending) &&
      _executionConsentSnapshotIsCurrent(pending.snapshot);

  void _clearExpiredPendingExecutionConsentGrant(
    _PendingExecutionConsentGrant pending,
  ) {
    if (!_pendingExecutionConsentGrantIsCurrent(pending)) return;
    _update(() {
      _pendingExecutionConsentGrant = null;
      _submittingExecutionConsentGrant = false;
      _executionConsentGrantError =
          'The confirmed expiry passed. Review a new grant request.';
    });
  }

  Future<bool> _refreshExecutionConsentInstanceBeforeGrant(
    _PendingExecutionConsentGrant pending,
  ) async {
    if (pending.snapshot.clientInstanceID == null) return true;
    if (!_executionConsentInstanceRefreshConfigured(pending)) {
      _retainPendingGrantAfterPreflightFailure(
        pending,
        'A fresh converged client-instance session/resource read is required.',
      );
      return false;
    }
    final refreshed =
        await _refreshSelectedClientInstanceProjectionBeforeOwnerReads();
    if (!_pendingExecutionConsentGrantIdentityIsCurrent(pending)) return false;
    if (!refreshed) {
      _retainPendingGrantAfterPreflightFailure(
        pending,
        'Could not refresh the selected client instance. Retry explicitly.',
      );
      return false;
    }
    if (_freshInstanceDeclaresPendingGrant(pending)) return true;
    _update(() {
      _clearExecutionConsentPreview();
      _executionConsentGrantError =
          'The selected client instance no longer exposes this conversation.';
    });
    return false;
  }

  bool _executionConsentInstanceRefreshConfigured(
    _PendingExecutionConsentGrant pending,
  ) {
    final owner = pending.snapshot.owner;
    final pair =
        widget.clientInstanceSessionResourceConvergenceOwner == owner &&
        widget.clientInstanceSessionResourceConvergenceReader != null;
    final independent =
        widget.clientInstanceSessionViewOwner == owner &&
        widget.clientInstanceSessionViewReader != null &&
        widget.clientInstanceResourceViewOwner == owner &&
        widget.clientInstanceResourceViewReader != null;
    return pair || independent;
  }

  bool _freshInstanceDeclaresPendingGrant(
    _PendingExecutionConsentGrant pending,
  ) {
    Iterable<ForgeClientInstanceSessionViewInstance>? rows;
    final pair = _fetchedClientInstanceSessionResourceConvergence;
    if (pair != null &&
        pair.owner == pending.snapshot.owner &&
        pair.isDisplayOnly) {
      rows = pair.sessionView.instances;
    } else {
      final sessions = _fetchedClientInstanceSessionView;
      final resources = _fetchedClientInstanceResourceView;
      if (sessions == null ||
          resources == null ||
          sessions.owner != pending.snapshot.owner ||
          !forgeClientInstanceSessionResourceObservationsConverged(
            sessions,
            resources,
          )) {
        return false;
      }
      rows = sessions.instances;
    }
    return rows.any(
      (row) =>
          row.instanceID == pending.snapshot.clientInstanceID &&
          row.sessionIDs.contains(pending.snapshot.conversationID),
    );
  }

  void _retainPendingGrantAfterPreflightFailure(
    _PendingExecutionConsentGrant pending,
    String message,
  ) {
    if (!_pendingExecutionConsentGrantIdentityIsCurrent(pending)) return;
    _update(() {
      _submittingExecutionConsentGrant = false;
      _executionConsentGrantError = message;
    });
  }

  void _cancelUnsentGrantAfterPreviewDrift(
    _PendingExecutionConsentGrant pending,
  ) {
    if (!_pendingExecutionConsentGrantIdentityIsCurrent(pending) ||
        pending.hasTransportAttempt) {
      return;
    }
    _update(() {
      _pendingExecutionConsentGrant = null;
      _submittingExecutionConsentGrant = false;
      _executionConsentGrantError =
          'The consent preview changed. Review and confirm a new request.';
    });
  }

  Future<void> _sendExecutionConsentGrant(
    _PendingExecutionConsentGrant pending,
  ) async {
    try {
      final result = ForgeExecutionConsentGrantResult.fromJson(
        (await widget.executionConsentGrantSubmitter!(
          owner: pending.snapshot.owner,
          conversationID: pending.snapshot.conversationID,
          request: pending.request,
          idempotencyKey: pending.idempotencyKey,
        )).toJson(),
      );
      _acceptExecutionConsentGrant(pending, result);
    } catch (error) {
      await _handleExecutionConsentGrantFailure(pending, error);
    }
  }

  void _acceptExecutionConsentGrant(
    _PendingExecutionConsentGrant pending,
    ForgeExecutionConsentGrantResult result,
  ) {
    final grant = result.grant;
    final request = pending.request;
    if (grant.projectID != request.expectedProjectID ||
        grant.profileID != request.expectedProfileID ||
        grant.profileSHA256 != request.expectedProfileSHA256 ||
        grant.expiresAtMS != request.expiresAtMS) {
      throw const FormatException('Invalid execution consent grant binding.');
    }
    if (!_pendingExecutionConsentGrantIsCurrent(pending)) return;
    if (!_consentProjectionIsCurrent(pending.transportProjection)) {
      _dropExecutionConsentAfterProjectionDrift();
      return;
    }
    _update(() {
      _pendingExecutionConsentGrant = null;
      _executionConsentGrantResult = result;
      _executionConsentGrantError = null;
      _submittingExecutionConsentGrant = false;
    });
  }

  Future<void> _handleExecutionConsentGrantFailure(
    _PendingExecutionConsentGrant pending,
    Object error,
  ) async {
    if (!_pendingExecutionConsentGrantIsCurrent(pending)) return;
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
        'Consent anchors changed. Load and confirm a new preview.',
      );
      return;
    }
    _update(() {
      if (_isDeterministicExecutionConsentFailure(error)) {
        _pendingExecutionConsentGrant = null;
      }
      _submittingExecutionConsentGrant = false;
      _executionConsentGrantError = _executionConsentMutationError(error);
    });
  }
}
