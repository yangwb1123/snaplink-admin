import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sso_admin/api/forge_client_instance_session_resource_convergence.dart';
import 'package:sso_admin/api/forge_conversations_api.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';
import 'package:sso_admin/api/forge_device_inventory_declaration.dart';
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

  testWidgets('selected instance revocation performs zero grant POST', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('hidden-instance-token');
    var pairReads = 0;
    var hideNextPair = false;
    var grants = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: ForgeSessionsScreen(
          accessToken: 'hidden-instance-token',
          apiOrigin: 'https://forge.example',
          httpClient: client,
          credentialStore: store,
          initialClientInstanceID: 'client-cli-001',
          clientInstanceSessionResourceConvergenceOwner: consentProjectionOwner,
          clientInstanceSessionResourceConvergenceReader: (_) async {
            pairReads++;
            return consentProjectionPair(hidden: hideNextPair);
          },
          executionConsentPreviewOwner: consentProjectionOwner,
          executionConsentPreviewReader:
              ({required owner, required conversationID}) async =>
                  ForgeExecutionConsentPreview.fromJson(consentPreviewJson()),
          executionConsentGrantSubmitter:
              ({
                required owner,
                required conversationID,
                required request,
                required idempotencyKey,
              }) async {
                grants++;
                return consentGrantResult(request, replayed: false);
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
    final pairReadsBeforeGrant = pairReads;
    hideNextPair = true;
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    await pumpConsentWidgetUntil(
      tester,
      () => pairReads > pairReadsBeforeGrant,
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(grants, 0);
    expect(
      find.byKey(const ValueKey('forge-execution-consent-grant-receipt-card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-preview-card')),
      findsNothing,
    );
  });

  testWidgets('projection revocation rejects a late grant success', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('projection-late-token');
    final completion = Completer<ForgeExecutionConsentGrantResult>();
    ForgeExecutionConsentGrantRequest? sentRequest;
    var pairReads = 0;
    Future<ForgeClientInstanceSessionResourceConvergence> visibleReader(
      ForgeDeviceOwner _,
    ) async {
      pairReads++;
      return consentProjectionPair();
    }

    Future<ForgeClientInstanceSessionResourceConvergence> hiddenReader(
      ForgeDeviceOwner _,
    ) async {
      pairReads++;
      return consentProjectionPair(hidden: true);
    }

    Future<ForgeExecutionConsentPreview> previewReader({
      required ForgeDeviceOwner owner,
      required String conversationID,
    }) async => ForgeExecutionConsentPreview.fromJson(consentPreviewJson());

    Future<ForgeExecutionConsentGrantResult> grantSubmitter({
      required ForgeDeviceOwner owner,
      required String conversationID,
      required ForgeExecutionConsentGrantRequest request,
      required String idempotencyKey,
    }) {
      sentRequest = request;
      return completion.future;
    }

    Future<ForgeExecutionConsentRevocationResult> revokeSubmitter({
      required ForgeDeviceOwner owner,
      required String grantID,
      required String idempotencyKey,
    }) {
      throw StateError('Revoke is outside this test.');
    }

    Widget projectionScreen(
      ForgeClientInstanceSessionResourceConvergenceReader reader,
    ) => MaterialApp(
      home: ForgeSessionsScreen(
        accessToken: 'projection-late-token',
        apiOrigin: 'https://forge.example',
        httpClient: client,
        credentialStore: store,
        initialClientInstanceID: 'client-cli-001',
        clientInstanceSessionResourceConvergenceOwner: consentProjectionOwner,
        clientInstanceSessionResourceConvergenceReader: reader,
        executionConsentPreviewOwner: consentProjectionOwner,
        executionConsentPreviewReader: previewReader,
        executionConsentGrantSubmitter: grantSubmitter,
        executionConsentRevocationSubmitter: revokeSubmitter,
      ),
    );
    await tester.pumpWidget(projectionScreen(visibleReader));
    await settleConsentWidget(tester);
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-review-grant')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    await pumpConsentWidgetUntil(tester, () => sentRequest != null);
    await tester.pump(const Duration(milliseconds: 300));
    final pairReadsBeforeRefresh = pairReads;
    await tester.pumpWidget(projectionScreen(hiddenReader));
    await pumpConsentWidgetUntil(
      tester,
      () => pairReads > pairReadsBeforeRefresh,
    );
    completion.complete(consentGrantResult(sentRequest!, replayed: false));
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.byKey(const ValueKey('forge-execution-consent-grant-receipt-card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-preview-card')),
      findsNothing,
    );
  });

  testWidgets('expired first grant stays behind delayed projection preflight', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('projection-expiry-token');
    final delayedProjection =
        Completer<ForgeClientInstanceSessionResourceConvergence>();
    var pairReads = 0;
    var grants = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ForgeSessionsScreen(
          accessToken: 'projection-expiry-token',
          apiOrigin: 'https://forge.example',
          httpClient: client,
          credentialStore: store,
          initialClientInstanceID: 'client-cli-001',
          clientInstanceSessionResourceConvergenceOwner: consentProjectionOwner,
          clientInstanceSessionResourceConvergenceReader: (_) {
            pairReads++;
            if (pairReads == 1) {
              return Future.value(consentProjectionPair());
            }
            return delayedProjection.future;
          },
          executionConsentPreviewOwner: consentProjectionOwner,
          executionConsentPreviewReader:
              ({required owner, required conversationID}) async =>
                  ForgeExecutionConsentPreview.fromJson(consentPreviewJson()),
          executionConsentGrantSubmitter:
              ({
                required owner,
                required conversationID,
                required request,
                required idempotencyKey,
              }) async {
                grants++;
                return consentGrantResult(request, replayed: false);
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
    await tester.enterText(
      find.byKey(const ValueKey('forge-execution-consent-expiry-ms')),
      '${DateTime.now().millisecondsSinceEpoch + 1000}',
    );
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    await pumpConsentWidgetUntil(tester, () => pairReads == 2);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1100)),
    );
    delayedProjection.complete(consentProjectionPair());
    await tester.pump(const Duration(milliseconds: 300));

    expect(grants, 0);
    expect(
      find.text('The confirmed expiry passed. Review a new grant request.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-retry-grant')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-review-grant')),
      findsOneWidget,
    );
  });

  testWidgets('revoke retry recaptures an unchanged refreshed projection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = consentScreenClient();
    addTearDown(client.close);
    final store = await consentCredentialStore('revoke-refresh-token');
    final revokeKeys = <String>[];
    var pairReads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ForgeSessionsScreen(
          accessToken: 'revoke-refresh-token',
          apiOrigin: 'https://forge.example',
          httpClient: client,
          credentialStore: store,
          initialClientInstanceID: 'client-cli-001',
          clientInstanceSessionResourceConvergenceOwner: consentProjectionOwner,
          clientInstanceSessionResourceConvergenceReader: (_) async {
            pairReads++;
            return consentProjectionPair();
          },
          executionConsentPreviewOwner: consentProjectionOwner,
          executionConsentPreviewReader:
              ({required owner, required conversationID}) async =>
                  ForgeExecutionConsentPreview.fromJson(consentPreviewJson()),
          executionConsentGrantSubmitter:
              ({
                required owner,
                required conversationID,
                required request,
                required idempotencyKey,
              }) async => consentGrantResult(request, replayed: false),
          executionConsentRevocationSubmitter:
              ({required owner, required grantID, required idempotencyKey}) {
                revokeKeys.add(idempotencyKey);
                if (revokeKeys.length == 1) {
                  throw const ForgeConversationsApiException(
                    statusCode: 503,
                    code: 'hidden_revoke',
                    message: 'Revoke result hidden.',
                  );
                }
                return Future.value(
                  ForgeExecutionConsentRevocationResult.fromJson({
                    'revocation': {
                      'event_id': 'event-replayed',
                      'grant_id': grantID,
                      'revoked_at_ms': 2,
                    },
                    'replayed': true,
                  }),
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
    await pumpConsentWidgetUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-revoke'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-revoke')),
    );
    await pumpConsentWidgetUntil(tester, () => revokeKeys.length == 1);
    final readsBeforeResume = pairReads;
    await tester.pump(const Duration(seconds: 15));
    await pumpConsentWidgetUntil(tester, () => pairReads > readsBeforeResume);
    await settleConsentWidget(tester);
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
    expect(
      find.byKey(
        const ValueKey('forge-execution-consent-revocation-receipt-card'),
      ),
      findsOneWidget,
    );
  });
}
