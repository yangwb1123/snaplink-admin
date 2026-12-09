import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sso_admin/screens/forge/forge_sessions_gate.dart';
import 'package:sso_admin/services/browser_navigation.dart';
import 'package:sso_admin/session.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:sso_admin/services/forge_credential_store.dart';

import 'support/forge_execution_consent_widget_support.dart';

const _owner = consentOwner;

http.Response _json(Object value, {int status = 200}) =>
    consentJson(value, status: status);
Map<String, dynamic> _conversation() => consentConversationJson();
Map<String, dynamic> _preview() => consentPreviewJson();
Future<ForgeCredentialStore> _credentialStore(String token) =>
    consentCredentialStore(token);
Future<void> _settle(WidgetTester tester) => settleConsentWidget(tester);
Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) =>
    pumpConsentWidgetUntil(tester, condition);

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

  testWidgets('explicit Gate reads one selected Conversation preview', (
    tester,
  ) async {
    final credentialStore = await _credentialStore('consent-token');
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/conversations') {
        return _json({
          'conversations': [_conversation()],
          'has_more': false,
        });
      }
      if (request.method == 'GET' &&
          request.url.path ==
              '/api/v1/conversations/conversation-001/prompts') {
        return _json({
          'conversation_id': 'conversation-001',
          'prompts': <Object>[],
          'has_more': false,
        });
      }
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/conversations/conversation-001/runs') {
        return _json({
          'conversation_id': 'conversation-001',
          'runs': <Object>[],
          'has_more': false,
        });
      }
      if (request.method == 'GET' &&
          request.url.path ==
              '/api/v1/conversations/conversation-001/execution-consents') {
        expect(request.url.origin, 'https://candidate.example');
        expect(request.url.query, isEmpty);
        expect(request.body, isEmpty);
        expect(request.headers['authorization'], 'Bearer consent-token');
        return _json(_preview());
      }
      throw StateError(
        'Unexpected Forge request: ${request.method} ${request.url}',
      );
    });
    addTearDown(client.close);

    await tester.pumpWidget(
      MaterialApp(
        home: ForgeSessionsGate(
          credentialStore: credentialStore,
          httpClient: client,
          executionConsentPreviewOwner: _owner,
          enableExecutionConsentPreviewCandidate: true,
          executionConsentPreviewCandidateApiOrigin:
              'https://candidate.example',
        ),
      ),
    );
    await _settle(tester);

    final previewRequests = requests
        .where((request) => request.url.path.endsWith('/execution-consents'))
        .toList();
    expect(previewRequests, hasLength(1));
    expect(
      find.byKey(const ValueKey('forge-execution-consent-preview-card')),
      findsOneWidget,
    );
    expect(find.text('Execution consent preview'), findsOneWidget);
    expect(find.text('project-001'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('forge-execution-consent-controls-card')),
      findsNothing,
    );
    expect(
      find.text(
        'Preview only · consent has not been granted; no Run or device was selected.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('default Gate keeps execution-consent preview request-free', (
    tester,
  ) async {
    final credentialStore = await _credentialStore('default-consent-token');
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/conversations') {
        return _json({'conversations': <Object>[], 'has_more': false});
      }
      throw StateError('Default Gate contacted a candidate route: $request');
    });
    addTearDown(client.close);

    await tester.pumpWidget(
      MaterialApp(
        home: ForgeSessionsGate(
          credentialStore: credentialStore,
          httpClient: client,
          executionConsentPreviewOwner: _owner,
          executionConsentPreviewCandidateApiOrigin:
              'https://candidate.example',
        ),
      ),
    );
    await _settle(tester);

    expect(
      requests.where(
        (request) => request.url.path.endsWith('/execution-consents'),
      ),
      isEmpty,
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-preview-card')),
      findsNothing,
    );
  });

  testWidgets('Gate retries exact grant and bodyless revoke explicitly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final credentialStore = await _credentialStore('mutation-token');
    final consentRequests = <http.Request>[];
    var grantAttempts = 0;
    var revokeAttempts = 0;
    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/conversations') {
        return _json({
          'conversations': [_conversation()],
          'has_more': false,
        });
      }
      if (request.method == 'GET' && request.url.path.endsWith('/prompts')) {
        return _json({
          'conversation_id': 'conversation-001',
          'prompts': <Object>[],
          'has_more': false,
        });
      }
      if (request.method == 'GET' && request.url.path.endsWith('/runs')) {
        return _json({
          'conversation_id': 'conversation-001',
          'runs': <Object>[],
          'has_more': false,
        });
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('/execution-consents')) {
        consentRequests.add(request);
        return _json(_preview());
      }
      if (request.method == 'POST' &&
          request.url.path.endsWith('/execution-consents')) {
        consentRequests.add(request);
        grantAttempts++;
        if (grantAttempts == 1) {
          return _json({
            'code': 'temporarily_unavailable',
            'message': 'Commit result hidden.',
          }, status: 503);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return _json({
          'grant': {
            'grant_id': 'grant-001',
            'project_id': body['expected_project_id'],
            'profile_id': body['expected_profile_id'],
            'profile_sha256': body['expected_profile_sha256'],
            'granted_at_ms': 1,
            'expires_at_ms': body['expires_at_ms'],
          },
          'replayed': true,
        });
      }
      if (request.method == 'DELETE' &&
          request.url.path == '/api/v1/execution-consents/grant-001') {
        consentRequests.add(request);
        revokeAttempts++;
        if (revokeAttempts == 1) {
          return _json({
            'code': 'temporarily_unavailable',
            'message': 'Revoke result hidden.',
          }, status: 503);
        }
        return _json({
          'revocation': {
            'event_id': 'event-001',
            'grant_id': 'grant-001',
            'revoked_at_ms': 2,
          },
          'replayed': true,
        });
      }
      throw StateError('Unexpected Forge request: $request');
    });
    addTearDown(client.close);

    await tester.pumpWidget(
      MaterialApp(
        home: ForgeSessionsGate(
          credentialStore: credentialStore,
          httpClient: client,
          executionConsentPreviewOwner: _owner,
          enableExecutionConsentPreviewCandidate: true,
          executionConsentPreviewCandidateApiOrigin:
              'https://candidate.example',
          enableExecutionConsentMutationCandidate: true,
          executionConsentMutationCandidateApiOrigin:
              'https://candidate.example',
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-review-grant')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final previewReadsBeforeGrant = consentRequests
        .where((request) => request.method == 'GET')
        .length;
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    await _pumpUntil(tester, () => grantAttempts == 1);
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const ValueKey('forge-execution-consent-confirmation-dialog')),
      findsNothing,
    );
    expect(
      find.text('Expiry must be future and within maximum TTL.'),
      findsNothing,
    );
    expect(grantAttempts, 1);
    expect(
      find.byKey(const ValueKey('forge-execution-consent-retry-grant')),
      findsOneWidget,
    );
    final firstGrant = consentRequests.where((r) => r.method == 'POST').single;
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-retry-grant')),
    );
    await _pumpUntil(tester, () => grantAttempts == 2);
    await _pumpUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-grant-receipt-card'))
          .evaluate()
          .isNotEmpty,
    );
    final grants = consentRequests.where((r) => r.method == 'POST').toList();
    expect(grants, hasLength(2));
    expect(grants[1].body, firstGrant.body);
    expect(
      grants[1].headers['idempotency-key'],
      firstGrant.headers['idempotency-key'],
    );
    expect(
      consentRequests.where((r) => r.method == 'GET'),
      hasLength(previewReadsBeforeGrant),
    );
    expect(
      find.byKey(const ValueKey('forge-execution-consent-grant-receipt-card')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-revoke')),
    );
    await _pumpUntil(tester, () => revokeAttempts == 1);
    await _pumpUntil(
      tester,
      () => find
          .byKey(const ValueKey('forge-execution-consent-retry-revoke'))
          .evaluate()
          .isNotEmpty,
    );
    expect(revokeAttempts, 1);
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-retry-revoke')),
    );
    await _pumpUntil(tester, () => revokeAttempts == 2);
    await _pumpUntil(
      tester,
      () => find
          .byKey(
            const ValueKey('forge-execution-consent-revocation-receipt-card'),
          )
          .evaluate()
          .isNotEmpty,
    );
    final revokes = consentRequests.where((r) => r.method == 'DELETE').toList();
    expect(revokes, hasLength(2));
    expect(revokes.every((r) => r.body.isEmpty), isTrue);
    expect(
      revokes[1].headers['idempotency-key'],
      revokes[0].headers['idempotency-key'],
    );
    expect(
      find.byKey(
        const ValueKey('forge-execution-consent-revocation-receipt-card'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Gate rebuild revokes mutation authority and closes review', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final credentialStore = await _credentialStore('rebuild-token');
    var mutationEnabled = true;
    var grantPosts = 0;
    late StateSetter setHostState;
    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/conversations') {
        return _json({
          'conversations': [_conversation()],
          'has_more': false,
        });
      }
      if (request.method == 'GET' && request.url.path.endsWith('/prompts')) {
        return _json({
          'conversation_id': 'conversation-001',
          'prompts': <Object>[],
          'has_more': false,
        });
      }
      if (request.method == 'GET' && request.url.path.endsWith('/runs')) {
        return _json({
          'conversation_id': 'conversation-001',
          'runs': <Object>[],
          'has_more': false,
        });
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('/execution-consents')) {
        return _json(_preview());
      }
      if (request.method == 'POST' &&
          request.url.path.endsWith('/execution-consents')) {
        grantPosts++;
        throw StateError('Simulated late grant transport.');
      }
      throw StateError('Unexpected Forge request: $request');
    });
    addTearDown(client.close);

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            return ForgeSessionsGate(
              credentialStore: credentialStore,
              httpClient: client,
              executionConsentPreviewOwner: _owner,
              enableExecutionConsentPreviewCandidate: true,
              executionConsentPreviewCandidateApiOrigin:
                  'https://candidate.example',
              enableExecutionConsentMutationCandidate: mutationEnabled,
              executionConsentMutationCandidateApiOrigin:
                  'https://candidate.example',
            );
          },
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-review-grant')),
    );
    setHostState(() => mutationEnabled = false);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('forge-execution-consent-confirmation-dialog')),
      findsNothing,
    );
    expect(grantPosts, 0);

    setHostState(() => mutationEnabled = true);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-review-grant')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.byKey(const ValueKey('forge-execution-consent-confirm-grant')),
    );
    setHostState(() => mutationEnabled = false);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('forge-execution-consent-confirmation-dialog')),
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
