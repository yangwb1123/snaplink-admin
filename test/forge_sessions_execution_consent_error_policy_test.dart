import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sso_admin/api/forge_conversations_api.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';
import 'package:sso_admin/api/forge_device_inventory_declaration.dart';
import 'package:sso_admin/screens/forge/forge_sessions_screen.dart';
import 'package:sso_admin/services/browser_navigation.dart';
import 'package:sso_admin/services/forge_credential_store.dart';
import 'package:sso_admin/session.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/forge_execution_consent_widget_support.dart';

void main() {
  setUpAll(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });
  setUp(BrowserNavigation.resetForTest);
  tearDown(() {
    BrowserNavigation.resetForTest();
    Session.clear();
  });

  for (final status in const [408, 425, 429, 500, 502]) {
    testWidgets('grant status $status retains exact explicit recovery', (
      tester,
    ) async {
      await _expectUncertainGrant(tester, status);
    });
  }

  testWidgets('invalid grant success retains exact explicit recovery', (
    tester,
  ) async {
    final requests = <ForgeExecutionConsentGrantRequest>[];
    final keys = <String>[];
    await _mount(
      tester,
      grant:
          ({
            required owner,
            required conversationID,
            required request,
            required idempotencyKey,
          }) async {
            requests.add(request);
            keys.add(idempotencyKey);
            return _foreignGrant(request);
          },
    );
    await _confirmGrant(tester);
    await _waitFor(tester, () => requests.length == 1);
    await _retryGrant(tester);
    await _waitFor(tester, () => requests.length == 2);
    _expectSameGrantRecovery(requests, keys);
  });

  testWidgets('deterministic grant 422 clears pending recovery', (
    tester,
  ) async {
    var calls = 0;
    await _mount(tester, grant: _failingGrant(422, () => calls++));
    await _confirmGrant(tester);
    await _waitFor(tester, () => calls == 1);
    expect(_key('forge-execution-consent-retry-grant'), findsNothing);
    expect(_key('forge-execution-consent-discard-grant'), findsNothing);
    expect(_key('forge-execution-consent-review-grant'), findsOneWidget);
  });

  testWidgets('deterministic revoke 422 clears only pending revoke', (
    tester,
  ) async {
    var revokes = 0;
    await _mount(
      tester,
      grant: _successfulGrant,
      revoke: ({required owner, required grantID, required idempotencyKey}) {
        revokes++;
        throw const ForgeConversationsApiException(
          statusCode: 422,
          code: 'invalid_revoke',
          message: 'Rejected revoke.',
        );
      },
    );
    await _confirmGrant(tester);
    await _waitFor(
      tester,
      () => _key('forge-execution-consent-revoke').evaluate().isNotEmpty,
    );
    await tester.tap(_key('forge-execution-consent-revoke'));
    await _waitFor(tester, () => revokes == 1);
    expect(_key('forge-execution-consent-retry-revoke'), findsNothing);
    expect(_key('forge-execution-consent-discard-revoke'), findsNothing);
    expect(_key('forge-execution-consent-revoke'), findsOneWidget);
  });

  testWidgets('grant 403 clears credential and owner-private state', (
    tester,
  ) async {
    final store = await consentCredentialStore('forbidden-token');
    var calls = 0;
    await _mount(
      tester,
      store: store,
      grant: _failingGrant(403, () => calls++),
    );
    await _confirmGrant(tester);
    await _waitFor(tester, () => calls == 1);
    await _waitForStoredToken(tester, store, null);
    expect(_key('forge-execution-consent-preview-card'), findsNothing);
    expect(_key('forge-execution-consent-controls-card'), findsNothing);
    expect(_key('forge-execution-consent-retry-grant'), findsNothing);
  });
}

Future<void> _expectUncertainGrant(WidgetTester tester, int status) async {
  final requests = <ForgeExecutionConsentGrantRequest>[];
  final keys = <String>[];
  await _mount(
    tester,
    grant:
        ({
          required owner,
          required conversationID,
          required request,
          required idempotencyKey,
        }) {
          requests.add(request);
          keys.add(idempotencyKey);
          throw ForgeConversationsApiException(
            statusCode: status,
            code: 'uncertain',
            message: 'Result unknown.',
          );
        },
  );
  await _confirmGrant(tester);
  await _waitFor(tester, () => requests.length == 1);
  await _retryGrant(tester);
  await _waitFor(tester, () => requests.length == 2);
  _expectSameGrantRecovery(requests, keys);
}

ForgeExecutionConsentGrantSubmitter _failingGrant(
  int status,
  void Function() record,
) =>
    ({
      required owner,
      required conversationID,
      required request,
      required idempotencyKey,
    }) {
      record();
      throw ForgeConversationsApiException(
        statusCode: status,
        code: 'rejected',
        message: 'Consent mutation rejected.',
      );
    };

Future<ForgeExecutionConsentGrantResult> _successfulGrant({
  required ForgeDeviceOwner owner,
  required String conversationID,
  required ForgeExecutionConsentGrantRequest request,
  required String idempotencyKey,
}) async => consentGrantResult(request, replayed: false);

ForgeExecutionConsentGrantResult _foreignGrant(
  ForgeExecutionConsentGrantRequest request,
) => ForgeExecutionConsentGrantResult.fromJson({
  'grant': {
    'grant_id': 'grant-foreign',
    'project_id': request.expectedProjectID,
    'profile_id': 'profile-foreign',
    'profile_sha256': request.expectedProfileSHA256,
    'granted_at_ms': 1,
    'expires_at_ms': request.expiresAtMS,
  },
  'replayed': false,
});

Future<void> _mount(
  WidgetTester tester, {
  required ForgeExecutionConsentGrantSubmitter grant,
  ForgeExecutionConsentRevocationSubmitter? revoke,
  ForgeCredentialStore? store,
}) async {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = consentScreenClient();
  addTearDown(client.close);
  await tester.pumpWidget(_screen(client, store, grant, revoke));
  await settleConsentWidget(tester);
}

Widget _screen(
  http.Client client,
  ForgeCredentialStore? store,
  ForgeExecutionConsentGrantSubmitter grant,
  ForgeExecutionConsentRevocationSubmitter? revoke,
) => MaterialApp(
  home: ForgeSessionsScreen(
    accessToken: 'error-policy-token',
    apiOrigin: 'https://forge.example',
    httpClient: client,
    credentialStore: store,
    executionConsentPreviewOwner: consentOwner,
    executionConsentPreviewReader:
        ({required owner, required conversationID}) async =>
            ForgeExecutionConsentPreview.fromJson(consentPreviewJson()),
    executionConsentGrantSubmitter: grant,
    executionConsentRevocationSubmitter:
        revoke ??
        ({required owner, required grantID, required idempotencyKey}) {
          throw StateError('Revoke is outside this test.');
        },
  ),
);

Future<void> _confirmGrant(WidgetTester tester) async {
  await tester.tap(_key('forge-execution-consent-review-grant'));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(_key('forge-execution-consent-confirm-grant'));
}

Future<void> _retryGrant(WidgetTester tester) async {
  await _waitFor(
    tester,
    () => _key('forge-execution-consent-retry-grant').evaluate().isNotEmpty,
  );
  expect(_key('forge-execution-consent-discard-grant'), findsOneWidget);
  await tester.tap(_key('forge-execution-consent-retry-grant'));
}

void _expectSameGrantRecovery(
  List<ForgeExecutionConsentGrantRequest> requests,
  List<String> keys,
) {
  expect(identical(requests[0], requests[1]), isTrue);
  expect(keys[1], keys[0]);
  expect(_key('forge-execution-consent-retry-grant'), findsOneWidget);
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  await pumpConsentWidgetUntil(tester, condition);
}

Future<void> _waitForStoredToken(
  WidgetTester tester,
  ForgeCredentialStore store,
  String? expected,
) async {
  String? actual;
  for (var count = 0; count < 50; count++) {
    await tester.runAsync(() async => actual = await store.restore());
    if (actual == expected) break;
    await tester.pump(const Duration(milliseconds: 10));
  }
  await tester.pump();
  expect(actual, expected);
}

Finder _key(String value) => find.byKey(ValueKey(value));
