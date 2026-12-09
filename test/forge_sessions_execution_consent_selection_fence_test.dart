import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sso_admin/api/forge_conversations_api.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';
import 'package:sso_admin/screens/forge/forge_sessions_screen.dart';
import 'package:sso_admin/services/browser_navigation.dart';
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

  testWidgets('unknown grant fences selection until explicit discard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = _twoConversationClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('selection-fence-token');
    final previewIDs = <String>[];
    var grants = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ForgeSessionsScreen(
          accessToken: 'selection-fence-token',
          apiOrigin: 'https://forge.example',
          initialConversationID: 'conversation-001',
          httpClient: client,
          credentialStore: store,
          executionConsentPreviewOwner: consentOwner,
          executionConsentPreviewReader:
              ({required owner, required conversationID}) async {
                previewIDs.add(conversationID);
                return ForgeExecutionConsentPreview.fromJson({
                  ...consentPreviewJson(),
                  'conversation_id': conversationID,
                  'project_id': 'project-$conversationID',
                });
              },
          executionConsentGrantSubmitter:
              ({
                required owner,
                required conversationID,
                required request,
                required idempotencyKey,
              }) async {
                grants++;
                throw const ForgeConversationsApiException(
                  statusCode: 503,
                  code: 'hidden_commit',
                  message: 'Grant result hidden.',
                );
              },
          executionConsentRevocationSubmitter:
              ({required owner, required grantID, required idempotencyKey}) {
                throw StateError('Revoke is outside this test.');
              },
        ),
      ),
    );
    await settleConsentWidget(tester);
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-review-grant')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    await pumpConsentWidgetUntil(tester, () => grants == 1);
    await pumpConsentWidgetUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-retry-grant'))
          .evaluate()
          .isNotEmpty,
    );

    await tester.tap(find.text('Other session'));
    await tester.pump();
    expect(previewIDs, ['conversation-001']);
    expect(grants, 1);
    expect(
      find.byKey(const ValueKey('forge-execution-consent-retry-grant')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-discard-grant')),
    );
    await tester.pump();
    await tester.tap(find.text('Other session'));
    await settleConsentWidget(tester);
    expect(previewIDs.last, 'conversation-002');
    expect(find.text('project-conversation-002'), findsWidgets);
  });
}

http.Client _twoConversationClient() => MockClient((request) async {
  if (request.method == 'GET' && request.url.path == '/api/v1/conversations') {
    final first = consentConversationJson();
    final second = {
      'conversation': {
        'id': 'conversation-002',
        'scope': {'kind': 'global'},
        'title': 'Other session',
        'created_at_ms': 3,
        'updated_at_ms': 4,
      },
      'aggregate_version': 1,
    };
    return consentJson({
      'conversations': [first, second],
      'has_more': false,
    });
  }
  if (request.method == 'GET' &&
      (request.url.path.endsWith('/prompts') ||
          request.url.path.endsWith('/runs'))) {
    final conversationID = request.url.pathSegments[3];
    final isPrompts = request.url.path.endsWith('/prompts');
    return consentJson({
      'conversation_id': conversationID,
      isPrompts ? 'prompts' : 'runs': <Object>[],
      'has_more': false,
    });
  }
  if (request.method == 'GET' &&
      request.url.path == '/api/v1/conversation-changes') {
    return consentJson({
      'after_cursor': 0,
      'scanned_through_cursor': 0,
      'has_more': false,
      'changes': <Object>[],
    });
  }
  throw StateError('Unexpected two-conversation request: $request');
});
