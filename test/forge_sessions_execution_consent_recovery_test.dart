import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sso_admin/api/forge_conversations_api.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';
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

  testWidgets('rapid confirmation remains a single grant flight', (
    tester,
  ) async {
    _useTallView(tester);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('single-flight-token');
    final completion = Completer<ForgeExecutionConsentGrantResult>();
    ForgeExecutionConsentGrantRequest? sentRequest;
    var grants = 0;
    await tester.pumpWidget(
      _screen(
        client: client,
        store: store,
        grant:
            ({
              required owner,
              required conversationID,
              required request,
              required idempotencyKey,
            }) {
              grants++;
              sentRequest = request;
              return completion.future;
            },
      ),
    );
    await settleConsentWidget(tester);
    await _openReview(tester);

    final confirm = find.byKey(
      const ValueKey('forge-execution-consent-confirm-grant'),
    );
    await tester.tap(confirm);
    await tester.tap(confirm, warnIfMissed: false);
    await pumpConsentWidgetUntil(tester, () => grants == 1);
    expect(grants, 1);

    completion.complete(consentGrantResult(sentRequest!, replayed: false));
    await pumpConsentWidgetUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-grant-receipt-card'))
          .evaluate()
          .isNotEmpty,
    );
    expect(grants, 1);
  });

  testWidgets('first transport waits for a current retained preview', (
    tester,
  ) async {
    _useTallView(tester);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('stale-preview-token');
    final refresh = Completer<ForgeExecutionConsentPreview>();
    var previewReads = 0;
    var grants = 0;
    await tester.pumpWidget(
      _screen(
        client: client,
        store: store,
        preview: ({required owner, required conversationID}) {
          previewReads++;
          if (previewReads == 1) {
            return Future.value(
              ForgeExecutionConsentPreview.fromJson(consentPreviewJson()),
            );
          }
          return refresh.future;
        },
        grant:
            ({
              required owner,
              required conversationID,
              required request,
              required idempotencyKey,
            }) async {
              grants++;
              return consentGrantResult(request, replayed: false);
            },
      ),
    );
    await settleConsentWidget(tester);
    await _openReview(tester);
    await tester.pump(const Duration(seconds: 15));
    await pumpConsentWidgetUntil(tester, () => previewReads == 2);

    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(grants, 0);
    expect(
      find.byKey(const ValueKey('forge-execution-consent-retry-grant')),
      findsNothing,
    );

    refresh.complete(
      ForgeExecutionConsentPreview.fromJson(consentPreviewJson()),
    );
    await tester.pump();
    await pumpConsentWidgetUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-review-grant'))
          .evaluate()
          .isNotEmpty,
    );
    await _openReview(tester);
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    await pumpConsentWidgetUntil(tester, () => grants == 1);
    expect(grants, 1);
  });

  testWidgets('unknown grant recovery stays visible during preview refresh', (
    tester,
  ) async {
    _useTallView(tester);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('unknown-refresh-token');
    final refresh = Completer<ForgeExecutionConsentPreview>();
    var previewReads = 0;
    var grants = 0;
    await tester.pumpWidget(
      _screen(
        client: client,
        store: store,
        preview: ({required owner, required conversationID}) {
          previewReads++;
          if (previewReads == 1) {
            return Future.value(
              ForgeExecutionConsentPreview.fromJson(consentPreviewJson()),
            );
          }
          return refresh.future;
        },
        grant:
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
      ),
    );
    await settleConsentWidget(tester);
    await _openReview(tester);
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
    await tester.pump(const Duration(seconds: 15));
    await pumpConsentWidgetUntil(tester, () => previewReads == 2);

    expect(
      find.byKey(const ValueKey('forge-execution-consent-retry-grant')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-discard-grant')),
      findsOneWidget,
    );
    expect(
      find.text(
        'The result is unknown. Retry reuses the exact request and key.',
      ),
      findsOneWidget,
    );
    refresh.complete(
      ForgeExecutionConsentPreview.fromJson(consentPreviewJson()),
    );
    await tester.pump();
  });

  testWidgets('foreign revoke receipt stays pending with the same key', (
    tester,
  ) async {
    _useTallView(tester);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('revoke-binding-token');
    final revokeKeys = <String>[];
    await tester.pumpWidget(
      _screen(
        client: client,
        store: store,
        grant:
            ({
              required owner,
              required conversationID,
              required request,
              required idempotencyKey,
            }) async => consentGrantResult(request, replayed: false),
        revoke:
            ({
              required owner,
              required grantID,
              required idempotencyKey,
            }) async {
              revokeKeys.add(idempotencyKey);
              return ForgeExecutionConsentRevocationResult.fromJson({
                'revocation': {
                  'event_id': 'event-${revokeKeys.length}',
                  'grant_id': revokeKeys.length == 1
                      ? 'grant-foreign'
                      : grantID,
                  'revoked_at_ms': 2,
                },
                'replayed': revokeKeys.length > 1,
              });
            },
      ),
    );
    await settleConsentWidget(tester);
    await _openReview(tester);
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    await pumpConsentWidgetUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-grant-receipt-card'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-revoke')),
    );
    await pumpConsentWidgetUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-retry-revoke'))
          .evaluate()
          .isNotEmpty,
    );
    expect(revokeKeys, hasLength(1));
    expect(
      find.byKey(const ValueKey('forge-execution-consent-grant-receipt-card')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-retry-revoke')),
    );
    await pumpConsentWidgetUntil(tester, () => revokeKeys.length == 2);
    await pumpConsentWidgetUntil(
      tester,
      () => find
          .byKey(
            const ValueKey('forge-execution-consent-revocation-receipt-card'),
          )
          .evaluate()
          .isNotEmpty,
    );
    expect(revokeKeys[1], revokeKeys[0]);
  });
}

Widget _screen({
  required http.Client client,
  required ForgeCredentialStore store,
  required ForgeExecutionConsentGrantSubmitter grant,
  ForgeExecutionConsentPreviewReader? preview,
  ForgeExecutionConsentRevocationSubmitter? revoke,
}) => MaterialApp(
  home: ForgeSessionsScreen(
    accessToken: 'screen-token',
    apiOrigin: 'https://forge.example',
    httpClient: client,
    credentialStore: store,
    executionConsentPreviewOwner: consentOwner,
    executionConsentPreviewReader:
        preview ??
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

Future<void> _openReview(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const ValueKey('forge-execution-consent-review-grant')),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
