import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sso_admin/api/forge_device_inventory_declaration.dart';
import 'package:sso_admin/screens/forge/forge_sessions_gate.dart';
import 'package:sso_admin/services/forge_credential_store.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/memory_forge_credential_backend.dart';

class _LiveHttpTestWidgetsBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _LiveHttpTestWidgetsBinding();
  final inputPath =
      Platform.environment['FORGE_EXECUTION_CONSENT_GATE_E2E_INPUT'];

  setUpAll(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets(
    'authenticated Sessions Gate explicitly recovers consent mutations',
    (tester) => _runGateE2E(tester, _GateInput.read(inputPath!)),
    skip: inputPath == null || inputPath.isEmpty,
  );
}

Future<void> _runGateE2E(WidgetTester tester, _GateInput input) async {
  final credentialStore = ForgeCredentialStore(
    backend: MemoryForgeCredentialBackend(),
    forcePersistentStorage: true,
  );
  expect(await credentialStore.store(accessToken: input.accessToken), isTrue);
  addTearDown(credentialStore.clear);
  tester.view.physicalSize = const Size(1280, 2800);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(MaterialApp(home: _gate(input, credentialStore)));
  await _expectRetainedPreview(tester, input);
  await _grantWithExplicitRetry(tester, input);
  await _revokeWithExplicitRetry(tester);
  _expectNoExecutionExpansion(input);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 21));
}

ForgeSessionsGate _gate(
  _GateInput input,
  ForgeCredentialStore credentialStore,
) => ForgeSessionsGate(
  credentialStore: credentialStore,
  initialConversationID: input.conversationID,
  executionConsentPreviewOwner: ForgeDeviceOwner(
    issuer: input.issuer,
    subject: input.subject,
    tenantID: input.tenantID,
  ),
  enableExecutionConsentPreviewCandidate: true,
  executionConsentPreviewCandidateApiOrigin: input.apiURL,
  enableExecutionConsentMutationCandidate: true,
  executionConsentMutationCandidateApiOrigin: input.apiURL,
);

Future<void> _expectRetainedPreview(
  WidgetTester tester,
  _GateInput input,
) async {
  await _pumpUntil(
    tester,
    () => _hasKey('forge-execution-consent-review-grant'),
    waitFor: 'retained execution-consent preview and review action',
  );
  final preview = find.byKey(
    const ValueKey('forge-execution-consent-preview-card'),
  );
  expect(preview, findsOneWidget);
  _expectTextWithin(preview, input.expectedProjectID);
  _expectTextWithin(preview, input.expectedProfileID);
  _expectTextWithin(preview, input.expectedProfileSHA256);
  _expectTextWithin(preview, '${input.expectedMaximumTTLMS} ms');
  expect(
    find.text('No runs are linked to this conversation yet.'),
    findsOneWidget,
  );
}

Future<void> _grantWithExplicitRetry(
  WidgetTester tester,
  _GateInput input,
) async {
  final review = find.byKey(
    const ValueKey('forge-execution-consent-review-grant'),
  );
  await tester.ensureVisible(review);
  await tester.tap(review);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  final dialog = find.byKey(
    const ValueKey('forge-execution-consent-confirmation-dialog'),
  );
  expect(dialog, findsOneWidget);
  _expectTextWithin(dialog, input.expectedProjectID);
  _expectTextWithin(dialog, input.expectedProfileID);
  _expectTextWithin(dialog, input.expectedProfileSHA256);
  await tester.enterText(
    find.byKey(const ValueKey('forge-execution-consent-expiry-ms')),
    '${input.expiresAtMS}',
  );
  final confirm = find.byKey(
    const ValueKey('forge-execution-consent-confirm-grant'),
  );
  await tester.ensureVisible(confirm);
  await tester.pump();
  expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
  await tester.tap(confirm);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await _expectUnknownWithoutAutomaticRetry(
    tester,
    retryKey: 'forge-execution-consent-retry-grant',
    discardKey: 'forge-execution-consent-discard-grant',
    absentReceiptKey: 'forge-execution-consent-grant-receipt-card',
  );
  await _tapVisibleKey(tester, 'forge-execution-consent-retry-grant');
  await _pumpUntil(
    tester,
    () => _hasKey('forge-execution-consent-grant-receipt-card'),
    waitFor: 'replayed execution-consent grant receipt',
  );
  expect(
    find.byKey(const ValueKey('forge-execution-consent-grant-replayed')),
    findsOneWidget,
  );
  _expectReceiptHasNoExecutionEffect(
    'forge-execution-consent-grant-receipt-card',
  );
  expect(find.textContaining('${input.expiresAtMS}'), findsWidgets);
}

Future<void> _revokeWithExplicitRetry(WidgetTester tester) async {
  await _tapVisibleKey(tester, 'forge-execution-consent-revoke');
  await _expectUnknownWithoutAutomaticRetry(
    tester,
    retryKey: 'forge-execution-consent-retry-revoke',
    discardKey: 'forge-execution-consent-discard-revoke',
    absentReceiptKey: 'forge-execution-consent-revocation-receipt-card',
  );
  expect(
    find.byKey(const ValueKey('forge-execution-consent-grant-receipt-card')),
    findsOneWidget,
  );
  await _tapVisibleKey(tester, 'forge-execution-consent-retry-revoke');
  await _pumpUntil(
    tester,
    () => _hasKey('forge-execution-consent-revocation-receipt-card'),
    waitFor: 'replayed execution-consent revocation receipt',
  );
  expect(
    find.byKey(const ValueKey('forge-execution-consent-revocation-replayed')),
    findsOneWidget,
  );
  _expectReceiptHasNoExecutionEffect(
    'forge-execution-consent-revocation-receipt-card',
  );
}

Future<void> _expectUnknownWithoutAutomaticRetry(
  WidgetTester tester, {
  required String retryKey,
  required String discardKey,
  required String absentReceiptKey,
}) async {
  await _pumpUntil(
    tester,
    () => _buttonEnabled(tester, retryKey),
    waitFor: 'enabled explicit consent mutation recovery action',
  );
  expect(find.byKey(ValueKey(discardKey)), findsOneWidget);
  expect(find.byKey(ValueKey(absentReceiptKey)), findsNothing);
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pump();
  expect(_buttonEnabled(tester, retryKey), isTrue);
  expect(find.byKey(ValueKey(discardKey)), findsOneWidget);
  expect(find.byKey(ValueKey(absentReceiptKey)), findsNothing);
}

Future<void> _tapVisibleKey(WidgetTester tester, String value) async {
  final finder = find.byKey(ValueKey(value));
  await tester.ensureVisible(finder);
  await tester.pump();
  final button = tester.widget<ButtonStyleButton>(finder);
  expect(button.onPressed, isNotNull, reason: '$value must be enabled.');
  await tester.tap(finder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
}

void _expectReceiptHasNoExecutionEffect(String receiptKey) {
  final receipt = find.byKey(ValueKey(receiptKey));
  expect(
    find.descendant(
      of: receipt,
      matching: find.textContaining(
        'does not create a Run, select a device, acquire a lease, '
        'dispatch work, or contact a Runner',
      ),
    ),
    findsOneWidget,
  );
}

void _expectNoExecutionExpansion(_GateInput input) {
  expect(
    find.text('No runs are linked to this conversation yet.'),
    findsOneWidget,
  );
  for (final key in _executionEffectKeys) {
    expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
  }
  expect(find.textContaining(input.accessToken), findsNothing);
  expect(find.text('Idempotency key'), findsNothing);
}

const _executionEffectKeys = <String>[
  'forge-pending-run-intent-submission-card',
  'forge-pending-run-intent-metadata-card',
  'forge-device-inventory-panel',
  'forge-device-inventory-v2-panel',
  'forge-scheduler-selection-lease-panel',
  'forge-runner-lease-fencing-preview-card',
  'forge-runner-dispatch-plan-preview-card',
  'forge-runner-dispatch-admission-card',
  'forge-runner-transport-admission-card',
  'forge-runner-execution-boundary-card',
  'forge-runner-attempt-boundary-card',
];

bool _hasKey(String value) => find.byKey(ValueKey(value)).evaluate().isNotEmpty;

bool _buttonEnabled(WidgetTester tester, String value) {
  final finder = find.byKey(ValueKey(value));
  return finder.evaluate().isNotEmpty &&
      tester.widget<ButtonStyleButton>(finder).onPressed != null;
}

void _expectTextWithin(Finder parent, String value) {
  expect(
    find.descendant(of: parent, matching: find.textContaining(value)),
    findsWidgets,
  );
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String waitFor,
}) async {
  for (var count = 0; count < 400; count++) {
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  final visibleKeys = _diagnosticConsentKeys.where(_hasKey).join(', ');
  final expiryError = find
      .text('Expiry must be future and within maximum TTL.')
      .evaluate()
      .isNotEmpty;
  final confirmFinder = find.byKey(
    const ValueKey('forge-execution-consent-confirm-grant'),
  );
  final confirmEnabled = confirmFinder.evaluate().isEmpty
      ? null
      : tester.widget<FilledButton>(confirmFinder).onPressed != null;
  final previewStale = find
      .textContaining('execution consent preview is refreshing or unavailable')
      .evaluate()
      .isNotEmpty;
  expect(
    condition(),
    isTrue,
    reason:
        'Timed out waiting for $waitFor. '
        'Visible consent keys: [$visibleKeys]; expiryError=$expiryError; '
        'confirmEnabled=$confirmEnabled; previewStale=$previewStale.',
  );
}

const _diagnosticConsentKeys = <String>[
  'forge-execution-consent-preview-card',
  'forge-execution-consent-controls-card',
  'forge-execution-consent-review-grant',
  'forge-execution-consent-confirmation-dialog',
  'forge-execution-consent-confirm-grant',
  'forge-execution-consent-retry-grant',
  'forge-execution-consent-grant-receipt-card',
  'forge-execution-consent-retry-revoke',
  'forge-execution-consent-revocation-receipt-card',
  'forge-execution-consent-mutation-status-card',
];

final class _GateInput {
  final String apiURL;
  final String accessToken;
  final String issuer;
  final String subject;
  final String tenantID;
  final String conversationID;
  final String expectedProjectID;
  final String expectedProfileID;
  final String expectedProfileSHA256;
  final int expectedMaximumTTLMS;
  final int expiresAtMS;

  const _GateInput({
    required this.apiURL,
    required this.accessToken,
    required this.issuer,
    required this.subject,
    required this.tenantID,
    required this.conversationID,
    required this.expectedProjectID,
    required this.expectedProfileID,
    required this.expectedProfileSHA256,
    required this.expectedMaximumTTLMS,
    required this.expiresAtMS,
  });

  factory _GateInput.read(String path) {
    final decoded = jsonDecode(File(path).readAsStringSync());
    if (decoded is! Map) {
      throw const FormatException('Invalid execution-consent Gate input.');
    }
    final input = Map<String, dynamic>.from(decoded);
    return _GateInput(
      apiURL: _requiredText(input, 'api_url'),
      accessToken: _requiredText(input, 'access_token'),
      issuer: _requiredText(input, 'issuer'),
      subject: _requiredText(input, 'subject'),
      tenantID: _requiredText(input, 'tenant_id'),
      conversationID: _requiredText(input, 'conversation_id'),
      expectedProjectID: _requiredText(input, 'expected_project_id'),
      expectedProfileID: _requiredText(input, 'expected_profile_id'),
      expectedProfileSHA256: _requiredText(input, 'expected_profile_sha256'),
      expectedMaximumTTLMS: _requiredInt(input, 'expected_maximum_ttl_ms'),
      expiresAtMS: _requiredInt(input, 'expires_at_ms'),
    );
  }
}

String _requiredText(Map<String, dynamic> input, String key) {
  final value = input[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Missing execution-consent Gate $key.');
  }
  return value;
}

int _requiredInt(Map<String, dynamic> input, String key) {
  final value = input[key];
  if (value is! int || value < 1) {
    throw FormatException('Missing execution-consent Gate $key.');
  }
  return value;
}
