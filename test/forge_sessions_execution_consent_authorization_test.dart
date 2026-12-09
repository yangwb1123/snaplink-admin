import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sso_admin/api/forge_conversations_api.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';
import 'package:sso_admin/screens/forge/forge_sessions_gate.dart';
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

  testWidgets('Gate 401 clears the injected credential and private controls', (
    tester,
  ) async {
    _useTallView(tester);
    final store = await consentCredentialStore('gate-auth-token');
    var grantPosts = 0;
    final client = _candidateClient((request) async {
      grantPosts++;
      return consentJson({
        'code': 'unauthorized',
        'message': 'Owner credential rejected.',
      }, status: 401);
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: ForgeSessionsGate(
          credentialStore: store,
          httpClient: client,
          executionConsentPreviewOwner: consentOwner,
          enableExecutionConsentPreviewCandidate: true,
          executionConsentPreviewCandidateApiOrigin:
              'https://candidate.example',
          enableExecutionConsentMutationCandidate: true,
          executionConsentMutationCandidateApiOrigin:
              'https://candidate.example',
        ),
      ),
    );
    await settleConsentWidget(tester);
    await _confirmGrant(tester);
    await pumpConsentWidgetUntil(tester, () => grantPosts == 1);
    await _waitForStoredToken(store, null, tester);

    expect(grantPosts, 1);
    expect(
      find.byKey(const ValueKey('forge-execution-consent-preview-card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-controls-card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-retry-grant')),
      findsNothing,
    );
  });

  testWidgets('late 401 from removed authority cannot clear a new auth state', (
    tester,
  ) async {
    _useTallView(tester);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('replacement-auth-token');
    final completion = Completer<ForgeExecutionConsentGrantResult>();
    var grantCalls = 0;
    late StateSetter setHostState;
    ForgeExecutionConsentGrantSubmitter? grant =
        ({
          required owner,
          required conversationID,
          required request,
          required idempotencyKey,
        }) {
          grantCalls++;
          return completion.future;
        };
    ForgeExecutionConsentRevocationSubmitter? revoke =
        ({required owner, required grantID, required idempotencyKey}) {
          throw StateError('Revoke is outside this test.');
        };
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            return ForgeSessionsScreen(
              accessToken: 'replacement-auth-token',
              apiOrigin: 'https://forge.example',
              httpClient: client,
              credentialStore: store,
              executionConsentPreviewOwner: consentOwner,
              executionConsentPreviewReader:
                  ({required owner, required conversationID}) async =>
                      ForgeExecutionConsentPreview.fromJson(
                        consentPreviewJson(),
                      ),
              executionConsentGrantSubmitter: grant,
              executionConsentRevocationSubmitter: revoke,
            );
          },
        ),
      ),
    );
    await settleConsentWidget(tester);
    await _confirmGrant(tester);
    await pumpConsentWidgetUntil(tester, () => grantCalls == 1);

    setHostState(() {
      grant = null;
      revoke = null;
    });
    await tester.pump();
    completion.completeError(
      const ForgeConversationsApiException(
        statusCode: 401,
        code: 'late_unauthorized',
        message: 'Old request rejected late.',
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await _waitForStoredToken(store, 'replacement-auth-token', tester);
    expect(
      find.byKey(const ValueKey('forge-execution-consent-controls-card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-preview-card')),
      findsOneWidget,
    );
  });
}

http.Client _candidateClient(
  Future<http.Response> Function(http.Request request) grant,
) => MockClient((request) async {
  if (request.method == 'GET' && request.url.path == '/api/v1/conversations') {
    return consentJson({
      'conversations': [consentConversationJson()],
      'has_more': false,
    });
  }
  if (request.method == 'GET' && request.url.path.endsWith('/prompts')) {
    return consentJson({
      'conversation_id': 'conversation-001',
      'prompts': <Object>[],
      'has_more': false,
    });
  }
  if (request.method == 'GET' && request.url.path.endsWith('/runs')) {
    return consentJson({
      'conversation_id': 'conversation-001',
      'runs': <Object>[],
      'has_more': false,
    });
  }
  if (request.method == 'GET' &&
      request.url.path.endsWith('/execution-consents')) {
    return consentJson(consentPreviewJson());
  }
  if (request.method == 'POST' &&
      request.url.path.endsWith('/execution-consents')) {
    return grant(request);
  }
  throw StateError('Unexpected candidate request: $request');
});

Future<void> _confirmGrant(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const ValueKey('forge-execution-consent-review-grant')),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(
    find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
  );
}

Future<void> _waitForStoredToken(
  ForgeCredentialStore store,
  String? expected,
  WidgetTester tester,
) async {
  String? actual;
  for (var attempt = 0; attempt < 50; attempt++) {
    await tester.runAsync(() async => actual = await store.restore());
    if (actual == expected) break;
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(actual, expected);
}

void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
