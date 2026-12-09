import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sso_admin/api/forge_conversations_api.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';

class _LiveHttpTestWidgetsBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _LiveHttpTestWidgetsBinding();
  final inputPath = Platform.environment['FORGE_EXECUTION_CONSENT_E2E_INPUT'];

  test(
    'Flutter reads preview and explicitly retries keyed consent mutations',
    () => _runE2E(inputPath!),
    skip: inputPath == null || inputPath.isEmpty
        ? 'Set FORGE_EXECUTION_CONSENT_E2E_INPUT to a live-test JSON file.'
        : false,
  );
}

Future<void> _runE2E(String inputPath) async {
  final input = Map<String, dynamic>.from(
    jsonDecode(File(inputPath).readAsStringSync()) as Map,
  );
  final apiURL = input['api_url'];
  final accessToken = input['access_token'];
  final conversationID = input['conversation_id'];
  final enableMutations = input['enable_mutations'] ?? false;
  if (apiURL is! String ||
      accessToken is! String ||
      conversationID is! String ||
      enableMutations is! bool) {
    throw const FormatException('Invalid Forge execution-consent E2E input.');
  }
  final api = ForgeConversationsApi(baseUrl: apiURL, accessToken: accessToken);
  try {
    final preview = await api.getExecutionConsentPreview(
      conversationID: conversationID,
    );
    expect(preview.conversationID, conversationID);
    _expectOptionalString(input, 'expected_project_id', preview.projectID);
    _expectOptionalString(input, 'expected_profile_id', preview.profileID);
    _expectOptionalString(
      input,
      'expected_profile_sha256',
      preview.profileSHA256,
    );
    final expectedTTL = input['expected_maximum_ttl_ms'];
    if (expectedTTL != null && expectedTTL is! int) {
      throw const FormatException('Invalid expected_maximum_ttl_ms.');
    }
    if (expectedTTL is int) expect(preview.maximumTTLMS, expectedTTL);
    if (enableMutations) await _exerciseMutations(api, input, preview);
  } finally {
    api.close();
  }
}

Future<void> _exerciseMutations(
  ForgeConversationsApi api,
  Map<String, dynamic> input,
  ForgeExecutionConsentPreview preview,
) async {
  final expiresAtMS = input['expires_at_ms'];
  final grantKey = input['grant_idempotency_key'];
  final revokeKey = input['revoke_idempotency_key'];
  if (expiresAtMS is! int || grantKey is! String || revokeKey is! String) {
    throw const FormatException('Invalid consent mutation E2E input.');
  }
  final request = ForgeExecutionConsentGrantRequest.fromPreview(
    preview: preview,
    expiresAtMS: expiresAtMS,
    nowMS: DateTime.now().millisecondsSinceEpoch,
  );
  Future<ForgeExecutionConsentGrantResult> grant() => api.grantExecutionConsent(
    conversationID: preview.conversationID,
    request: request,
    idempotencyKey: grantKey,
  );
  await _expectUnconfirmed503(grant);
  final granted = await grant();
  expect(granted.replayed, isTrue);
  expect(granted.grant.projectID, preview.projectID);
  expect(granted.grant.profileID, preview.profileID);
  expect(granted.grant.profileSHA256, preview.profileSHA256);
  expect(granted.grant.expiresAtMS, expiresAtMS);
  Future<ForgeExecutionConsentRevocationResult> revoke() =>
      api.revokeExecutionConsent(
        grantID: granted.grant.grantID,
        idempotencyKey: revokeKey,
      );
  await _expectUnconfirmed503(revoke);
  final revoked = await revoke();
  expect(revoked.replayed, isTrue);
  expect(revoked.revocation.grantID, granted.grant.grantID);
}

Future<void> _expectUnconfirmed503<T>(Future<T> Function() operation) async {
  try {
    await operation();
    fail('The first consent mutation must surface its hidden committed 503.');
  } on ForgeConversationsApiException catch (error) {
    expect(error.statusCode, 503);
  }
}

void _expectOptionalString(
  Map<String, dynamic> input,
  String key,
  String actual,
) {
  final expected = input[key];
  if (expected == null) return;
  if (expected is! String) {
    throw FormatException('Invalid $key in E2E input.');
  }
  expect(actual, expected);
}
