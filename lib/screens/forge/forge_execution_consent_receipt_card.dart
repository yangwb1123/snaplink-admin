import 'package:flutter/material.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';
import 'package:sso_admin/i18n/localized_text.dart';

class ForgeExecutionConsentReceiptCard extends StatelessWidget {
  final ForgeExecutionConsentGrantResult grantResult;
  final ForgeExecutionConsentRevocationResult? revocationResult;
  final bool revoking;
  final bool retryPending;
  final String? error;
  final VoidCallback onRevoke;
  final VoidCallback onRetry;
  final VoidCallback onDiscard;

  const ForgeExecutionConsentReceiptCard({
    super.key,
    required this.grantResult,
    required this.revocationResult,
    required this.revoking,
    required this.retryPending,
    required this.error,
    required this.onRevoke,
    required this.onRetry,
    required this.onDiscard,
  });

  @override
  Widget build(BuildContext context) {
    final revoked = revocationResult?.revocation;
    return Card(
      key: ValueKey(
        revoked == null
            ? 'forge-execution-consent-grant-receipt-card'
            : 'forge-execution-consent-revocation-receipt-card',
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _receiptItems(context),
        ),
      ),
    );
  }

  List<Widget> _receiptItems(BuildContext context) {
    final grant = grantResult.grant;
    final revoked = revocationResult?.revocation;
    return [
      LocalizedText(
        revoked == null
            ? 'Execution consent granted'
            : 'Execution consent revoked',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const LocalizedText(
        'This consent receipt does not create a Run, select a device, acquire a lease, dispatch work, or contact a Runner.',
      ),
      const SizedBox(height: 8),
      _row('Grant ID', grant.grantID),
      _row(
        'Grant receipt',
        grantResult.replayed ? 'replayed'.localized : 'created'.localized,
        key: const ValueKey('forge-execution-consent-grant-replayed'),
      ),
      _row('Project', grant.projectID),
      _row('Profile ID', grant.profileID),
      _row('Profile SHA-256', grant.profileSHA256),
      _row('Expires at (ms)', '${grant.expiresAtMS}'),
      if (revoked != null) ..._revocationItems(),
      if (error != null) ..._errorItems(context),
      if (revoked == null) ...[
        const SizedBox(height: 12),
        if (retryPending) _retryActions() else _revokeAction(),
      ],
    ];
  }

  List<Widget> _revocationItems() {
    final result = revocationResult!;
    final revoked = result.revocation;
    return [
      _row('Revocation event', revoked.eventID),
      _row(
        'Revocation receipt',
        result.replayed ? 'replayed'.localized : 'created'.localized,
        key: const ValueKey('forge-execution-consent-revocation-replayed'),
      ),
      _row('Revoked at (ms)', '${revoked.revokedAtMS}'),
    ];
  }

  List<Widget> _errorItems(BuildContext context) => [
    const SizedBox(height: 8),
    LocalizedText(
      error!,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  ];

  Widget _revokeAction() => OutlinedButton.icon(
    key: const ValueKey('forge-execution-consent-revoke'),
    onPressed: revoking ? null : onRevoke,
    icon: const Icon(Icons.block_outlined),
    label: const LocalizedText('Revoke this grant'),
  );

  Widget _retryActions() => Wrap(
    spacing: 8,
    children: [
      FilledButton(
        key: const ValueKey('forge-execution-consent-retry-revoke'),
        onPressed: revoking ? null : onRetry,
        child: const LocalizedText('Retry same revoke request'),
      ),
      TextButton(
        key: const ValueKey('forge-execution-consent-discard-revoke'),
        onPressed: revoking ? null : onDiscard,
        child: const LocalizedText('Discard pending revoke'),
      ),
    ],
  );

  Widget _row(String label, String value, {Key? key}) => Padding(
    key: key,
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
