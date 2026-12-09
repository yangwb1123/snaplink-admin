import 'package:flutter/material.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';
import 'package:sso_admin/i18n/localized_text.dart';

Future<int?> showForgeExecutionConsentConfirmationDialog({
  required BuildContext context,
  required ForgeExecutionConsentPreview preview,
  required int nowMS,
  required ValueChanged<Route<dynamic>> onPresented,
}) => showDialog<int>(
  context: context,
  barrierDismissible: false,
  builder: (dialogContext) {
    final route = ModalRoute.of(dialogContext);
    if (route != null) onPresented(route);
    return _ForgeExecutionConsentConfirmationDialog(
      preview: preview,
      nowMS: nowMS,
    );
  },
);

class _ForgeExecutionConsentConfirmationDialog extends StatefulWidget {
  final ForgeExecutionConsentPreview preview;
  final int nowMS;

  const _ForgeExecutionConsentConfirmationDialog({
    required this.preview,
    required this.nowMS,
  });

  @override
  State<_ForgeExecutionConsentConfirmationDialog> createState() =>
      _ForgeExecutionConsentConfirmationDialogState();
}

class _ForgeExecutionConsentConfirmationDialogState
    extends State<_ForgeExecutionConsentConfirmationDialog> {
  late final TextEditingController _expiryController = TextEditingController(
    text: '${widget.nowMS + widget.preview.maximumTTLMS}',
  );
  String? _error;
  bool _confirming = false;

  @override
  void dispose() {
    _expiryController.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_confirming) return;
    final expiry = int.tryParse(_expiryController.text.trim());
    final nowMS = DateTime.now().millisecondsSinceEpoch;
    if (expiry == null ||
        expiry <= nowMS ||
        expiry - nowMS > widget.preview.maximumTTLMS) {
      setState(() => _error = 'Expiry must be future and within maximum TTL.');
      return;
    }
    setState(() => _confirming = true);
    Navigator.of(context).pop(expiry);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const ValueKey('forge-execution-consent-confirmation-dialog'),
    title: const LocalizedText('Confirm execution consent'),
    content: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _row('Project', widget.preview.projectID),
          _row('Profile ID', widget.preview.profileID),
          _row('Profile SHA-256', widget.preview.profileSHA256),
          _row('Maximum TTL', '${widget.preview.maximumTTLMS} ms'),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('forge-execution-consent-expiry-ms'),
            controller: _expiryController,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Expiry (Unix ms)'.localized,
              errorText: _error?.localized,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const LocalizedText('Cancel'),
      ),
      FilledButton(
        key: const ValueKey('forge-execution-consent-confirm-grant'),
        onPressed: _confirming ? null : _confirm,
        child: const LocalizedText('Grant consent'),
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
