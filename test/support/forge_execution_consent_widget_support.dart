import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sso_admin/api/forge_client_instance_session_resource_convergence.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';
import 'package:sso_admin/api/forge_device_inventory_declaration.dart';
import 'package:sso_admin/services/forge_credential_store.dart';

import 'memory_forge_credential_backend.dart';

const consentOwner = ForgeDeviceOwner(
  issuer: 'https://id.example',
  subject: 'execution-consent-user',
  tenantID: 'tenant-1',
);

const consentProjectionOwner = ForgeDeviceOwner(
  issuer: 'https://id.example',
  subject: 'user-1',
  tenantID: 'tenant-1',
);

const consentProfileDigest =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

http.Response consentJson(Object value, {int status = 200}) => http.Response(
  jsonEncode(value),
  status,
  headers: const {'content-type': 'application/json'},
);

Map<String, dynamic> consentConversationJson() => {
  'conversation': {
    'id': 'conversation-001',
    'scope': {'kind': 'global'},
    'title': 'Consent preview session',
    'created_at_ms': 1,
    'updated_at_ms': 2,
  },
  'aggregate_version': 1,
};

Map<String, dynamic> consentPreviewJson() => {
  'conversation_id': 'conversation-001',
  'project_id': 'project-001',
  'profile_id': 'profile-001',
  'profile_sha256': consentProfileDigest,
  'maximum_ttl_ms': 2592000000,
};

http.Client consentScreenClient() => MockClient((request) async {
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
      request.url.path == '/api/v1/conversation-changes') {
    return consentJson({
      'after_cursor': 0,
      'scanned_through_cursor': 0,
      'has_more': false,
      'changes': <Object>[],
    });
  }
  throw StateError('Unexpected Forge screen request: $request');
});

ForgeClientInstanceSessionResourceConvergence consentProjectionPair({
  bool hidden = false,
}) {
  final source = File(
    'docs/contracts/fixtures/forge-client-instance-session-resource-convergence-v1.json',
  ).readAsStringSync();
  final decoded = jsonDecode(source);
  if (!hidden) {
    return ForgeClientInstanceSessionResourceConvergence.fromJson(decoded);
  }
  final mutable = jsonDecode(jsonEncode(decoded)) as Map<String, dynamic>;
  for (final viewKey in const ['session_view', 'resource_view']) {
    final view = mutable[viewKey] as Map<String, dynamic>;
    final instances = (view['instances'] as List)
        .map((value) => Map<String, dynamic>.from(value as Map))
        .toList(growable: false);
    final selected = instances.singleWhere(
      (value) => value['instance_id'] == 'client-cli-001',
    );
    selected['session_ids'] = ['conversation-002'];
    view['instances'] = instances;
  }
  return ForgeClientInstanceSessionResourceConvergence.fromJson(mutable);
}

ForgeExecutionConsentGrantResult consentGrantResult(
  ForgeExecutionConsentGrantRequest request, {
  bool replayed = true,
}) => ForgeExecutionConsentGrantResult.fromJson({
  'grant': {
    'grant_id': 'grant-001',
    'project_id': request.expectedProjectID,
    'profile_id': request.expectedProfileID,
    'profile_sha256': request.expectedProfileSHA256,
    'granted_at_ms': 1,
    'expires_at_ms': request.expiresAtMS,
  },
  'replayed': replayed,
});

Future<ForgeCredentialStore> consentCredentialStore(String token) async {
  final store = ForgeCredentialStore(
    backend: MemoryForgeCredentialBackend(),
    forcePersistentStorage: true,
  );
  expect(await store.store(accessToken: token), isTrue);
  return store;
}

Future<void> settleConsentWidget(WidgetTester tester) async {
  for (var index = 0; index < 10; index++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> pumpConsentWidgetUntil(
  WidgetTester tester,
  bool Function() condition,
) async {
  for (var index = 0; index < 100 && !condition(); index++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  expect(condition(), isTrue);
}
