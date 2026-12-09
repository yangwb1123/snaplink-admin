import 'package:flutter/material.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';
import 'package:sso_admin/i18n/localized_text.dart';

class ForgeExecutionConsentControlsCard extends StatelessWidget {
  final ForgeExecutionConsentPreview preview;
  final ForgeExecutionConsentGrantRequest? pendingRequest;
  final bool submitting;
  final bool retryPending;
  final String? error;
  final VoidCallback onReviewGrant;
  final VoidCallback onRetry;
  final VoidCallback onDiscard;

  const ForgeExecutionConsentControlsCard({
    super.key,
    required this.preview,
    required this.pendingRequest,
    required this.submitting,
    required this.retryPending,
    required this.error,
    required this.onReviewGrant,
    required this.onRetry,
    required this.onDiscard,
  });

  @override
  Widget build(BuildContext context) {
    final request = pendingRequest;
    final projectID = request?.expectedProjectID ?? preview.projectID;
    final profileID = request?.expectedProfileID ?? preview.profileID;
    final digest = request?.expectedProfileSHA256 ?? preview.profileSHA256;
    final maximumTTLMS = request?.maximumTTLMS ?? preview.maximumTTLMS;
    return Card(
      key: const ValueKey('forge-execution-consent-controls-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LocalizedText(
              'Execution consent control',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            const LocalizedText(
              'Consent applies only to this exact Project, profile, digest, and expiry. It does not submit work.',
            ),
            const LocalizedText(
              'This consent action does not create a Run, select a device, acquire a lease, dispatch work, or contact a Runner.',
            ),
            const SizedBox(height: 8),
            _row('Project', projectID),
            _row('Profile ID', profileID),
            _row('Profile SHA-256', digest),
            _row('Maximum TTL', '$maximumTTLMS ms'),
            if (request != null)
              _row('Expires at (ms)', '${request.expiresAtMS}'),
            if (error != null) ...[
              const SizedBox(height: 8),
              LocalizedText(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            if (retryPending) _retryActions() else _grantAction(),
          ],
        ),
      ),
    );
  }

  Widget _grantAction() => FilledButton.icon(
    key: const ValueKey('forge-execution-consent-review-grant'),
    onPressed: submitting ? null : onReviewGrant,
    icon: submitting
        ? const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.verified_user_outlined),
    label: const LocalizedText('Review and grant consent'),
  );

  Widget _retryActions() => Wrap(
    spacing: 8,
    children: [
      FilledButton(
        key: const ValueKey('forge-execution-consent-retry-grant'),
        onPressed: submitting ? null : onRetry,
        child: const LocalizedText('Retry same grant request'),
      ),
      TextButton(
        key: const ValueKey('forge-execution-consent-discard-grant'),
        onPressed: submitting ? null : onDiscard,
        child: const LocalizedText('Discard pending grant'),
      ),
    ],
  );

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 140, child: LocalizedText(label)),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );
}
