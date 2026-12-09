part of 'forge_sessions_screen.dart';

extension _ForgeSessionsDisplayExecutionConsentItems
    on _ForgeSessionsScreenState {
  List<Widget> _executionConsentMutationItems(BuildContext context) {
    final grantResult = _executionConsentGrantResult;
    if (grantResult != null) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: ForgeExecutionConsentReceiptCard(
            grantResult: grantResult,
            revocationResult: _executionConsentRevocationResult,
            revoking: _submittingExecutionConsentRevocation,
            retryPending: _pendingExecutionConsentRevocation != null,
            error: _executionConsentRevocationError,
            onRevoke: _revokeExecutionConsentGrant,
            onRetry: () =>
                unawaited(_submitPendingExecutionConsentRevocation()),
            onDiscard: _discardPendingExecutionConsentRevocation,
          ),
        ),
      ];
    }
    final preview = _executionConsentMutationDisplayPreview;
    if (preview != null) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: ForgeExecutionConsentControlsCard(
            preview: preview,
            pendingRequest: _pendingExecutionConsentGrant?.request,
            submitting:
                _reviewingExecutionConsentGrant ||
                _submittingExecutionConsentGrant,
            retryPending: _pendingExecutionConsentGrant != null,
            error: _executionConsentGrantError,
            onReviewGrant: () => _reviewExecutionConsentGrant(context),
            onRetry: () => unawaited(_submitPendingExecutionConsentGrant()),
            onDiscard: _discardPendingExecutionConsentGrant,
          ),
        ),
      ];
    }
    final error = _executionConsentGrantError;
    if (error == null) return const [];
    return [_executionConsentMutationStatusCard(error)];
  }

  Widget _executionConsentMutationStatusCard(String error) => Card(
    key: const ValueKey('forge-execution-consent-mutation-status-card'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: LocalizedText(error),
    ),
  );
}
