import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('Screen retry preserves the identical typed grant request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('direct-screen-token');
    final requests = <ForgeExecutionConsentGrantRequest>[];
    final keys = <String>[];
    var previewReads = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: ForgeSessionsScreen(
          accessToken: 'direct-screen-token',
          apiOrigin: 'https://forge.example',
          httpClient: client,
          credentialStore: store,
          executionConsentPreviewOwner: consentOwner,
          executionConsentPreviewReader:
              ({required owner, required conversationID}) async {
                previewReads++;
                return ForgeExecutionConsentPreview.fromJson(
                  consentPreviewJson(),
                );
              },
          executionConsentGrantSubmitter:
              ({
                required owner,
                required conversationID,
                required request,
                required idempotencyKey,
              }) async {
                requests.add(request);
                keys.add(idempotencyKey);
                if (requests.length == 1) {
                  throw const ForgeConversationsApiException(
                    statusCode: 503,
                    code: 'hidden_commit',
                    message: 'Commit result hidden.',
                  );
                }
                return consentGrantResult(request);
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
    final previewReadsBeforeGrant = previewReads;
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    await pumpConsentWidgetUntil(tester, () => requests.length == 1);
    await tester.pump(const Duration(milliseconds: 300));
    await pumpConsentWidgetUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-retry-grant'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-retry-grant')),
    );
    await pumpConsentWidgetUntil(tester, () => requests.length == 2);
    await pumpConsentWidgetUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-grant-receipt-card'))
          .evaluate()
          .isNotEmpty,
    );

    expect(identical(requests[0], requests[1]), isTrue);
    expect(keys[1], keys[0]);
    expect(previewReads, previewReadsBeforeGrant);
  });

  testWidgets('409 clears preview and requires a fresh confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('conflict-screen-token');
    var previewReads = 0;
    var grants = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: ForgeSessionsScreen(
          accessToken: 'conflict-screen-token',
          apiOrigin: 'https://forge.example',
          httpClient: client,
          credentialStore: store,
          executionConsentPreviewOwner: consentOwner,
          executionConsentPreviewReader:
              ({required owner, required conversationID}) async {
                previewReads++;
                return ForgeExecutionConsentPreview.fromJson(
                  consentPreviewJson(),
                );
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
                  statusCode: 409,
                  code: 'conflict',
                  message: 'Anchors changed.',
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
    final previewReadsBeforeGrant = previewReads;
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    await pumpConsentWidgetUntil(tester, () => grants == 1);
    await tester.pump(const Duration(milliseconds: 300));
    await pumpConsentWidgetUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-mutation-status-card'))
          .evaluate()
          .isNotEmpty,
    );

    expect(previewReads, previewReadsBeforeGrant);
    expect(
      find.byKey(const ValueKey('forge-execution-consent-preview-card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-retry-grant')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-review-grant')),
      findsNothing,
    );
  });

  testWidgets('removing mutation authority isolates a late grant result', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('late-screen-token');
    final completion = Completer<ForgeExecutionConsentGrantResult>();
    ForgeExecutionConsentGrantRequest? sentRequest;
    late StateSetter setHostState;
    ForgeExecutionConsentGrantSubmitter? grantSubmitter =
        ({
          required owner,
          required conversationID,
          required request,
          required idempotencyKey,
        }) {
          sentRequest = request;
          return completion.future;
        };
    ForgeExecutionConsentRevocationSubmitter? revocationSubmitter =
        ({required owner, required grantID, required idempotencyKey}) {
          throw StateError('Revoke is outside this test.');
        };

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            return ForgeSessionsScreen(
              accessToken: 'late-screen-token',
              apiOrigin: 'https://forge.example',
              httpClient: client,
              credentialStore: store,
              executionConsentPreviewOwner: consentOwner,
              executionConsentPreviewReader:
                  ({required owner, required conversationID}) async =>
                      ForgeExecutionConsentPreview.fromJson(
                        consentPreviewJson(),
                      ),
              executionConsentGrantSubmitter: grantSubmitter,
              executionConsentRevocationSubmitter: revocationSubmitter,
            );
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
    await pumpConsentWidgetUntil(tester, () => sentRequest != null);

    setHostState(() {
      grantSubmitter = null;
      revocationSubmitter = null;
    });
    await tester.pump();
    completion.complete(consentGrantResult(sentRequest!));
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.byKey(const ValueKey('forge-execution-consent-grant-receipt-card')),
      findsNothing,
    );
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
