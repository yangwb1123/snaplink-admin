import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sso_admin/api/forge_conversations_api.dart';
import 'package:sso_admin/api/forge_conversations_models.dart';

const _digest =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _foreignDigest =
    'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff';
const _nowMS = 1700000000000;
const _expiresAtMS = _nowMS + 60000;

Map<String, dynamic> _preview({int maximumTTLMS = 2592000000}) => {
  'conversation_id': 'conversation-1',
  'project_id': 'project-1',
  'profile_id': 'profile-1',
  'profile_sha256': _digest,
  'maximum_ttl_ms': maximumTTLMS,
};

ForgeExecutionConsentGrantRequest _request({
  int expiresAtMS = _expiresAtMS,
  int nowMS = _nowMS,
  ForgeExecutionConsentPreview? preview,
}) => ForgeExecutionConsentGrantRequest.fromPreview(
  preview: preview ?? ForgeExecutionConsentPreview.fromJson(_preview()),
  expiresAtMS: expiresAtMS,
  nowMS: nowMS,
);

Map<String, dynamic> _grant({
  bool replayed = false,
  String grantID = 'grant-1',
  String projectID = 'project-1',
  String profileID = 'profile-1',
  String digest = _digest,
  int grantedAtMS = _nowMS + 1000,
  int expiresAtMS = _expiresAtMS,
}) => {
  'grant': {
    'grant_id': grantID,
    'project_id': projectID,
    'profile_id': profileID,
    'profile_sha256': digest,
    'granted_at_ms': grantedAtMS,
    'expires_at_ms': expiresAtMS,
  },
  'replayed': replayed,
};

Map<String, dynamic> _revocation({
  bool replayed = false,
  String eventID = 'event-1',
  String grantID = 'grant-1',
  int revokedAtMS = _nowMS + 2000,
}) => {
  'revocation': {
    'event_id': eventID,
    'grant_id': grantID,
    'revoked_at_ms': revokedAtMS,
  },
  'replayed': replayed,
};

http.Response _json(Object value, {int status = 200}) => http.Response(
  jsonEncode(value),
  status,
  headers: const {'content-type': 'application/json'},
);

void main() {
  test('grant request retains exact preview and clock proof', _requestProof);
  test('grant request enforces TTL and safe-time bounds', _requestTimeBounds);
  test('grant POST has exact wire shape and fresh receipt', _grantFresh);
  test('grant explicit retry preserves request and key', _grantExplicitRetry);
  test('grant rejects status, fields, anchors, and time drift', _grantDrift);
  test('grant never retries or rotates a bearer', _grantSingleShot);
  test('grant binds preview Conversation before transport', _grantConversation);
  test('revoke DELETE is exact and body-free', _revokeExact);
  test('revoke explicit retry preserves target and key', _revokeExplicitRetry);
  test('revoke rejects drift and never retries', _revokeDrift);
  test('revoke rejects a non-200 success status', _revokeSuccessStatus);
  test('mutations reject unsafe IDs and keys before IO', _inputPreflight);
}

void _requestProof() {
  final request = _request();
  expect(request.expectedConversationID, 'conversation-1');
  expect(request.confirmedAtMS, _nowMS);
  expect(request.maximumTTLMS, 2592000000);
  expect(request.toJson(), {
    'confirm_execution_profile': true,
    'expected_project_id': 'project-1',
    'expected_profile_id': 'profile-1',
    'expected_profile_sha256': _digest,
    'expires_at_ms': _expiresAtMS,
  });
}

void _requestTimeBounds() {
  final preview = ForgeExecutionConsentPreview.fromJson(
    _preview(maximumTTLMS: 1000),
  );
  for (final expiry in [_nowMS - 1, _nowMS, _nowMS + 1001]) {
    expect(
      () => _request(preview: preview, expiresAtMS: expiry),
      throwsA(isA<FormatException>()),
    );
  }
  expect(
    _request(preview: preview, expiresAtMS: _nowMS + 1000).expiresAtMS,
    _nowMS + 1000,
  );
  for (final values in [
    (9007199254740992, _nowMS),
    (9007199254740991, 9007199254740992),
    (1, -1),
  ]) {
    expect(
      () => _request(expiresAtMS: values.$1, nowMS: values.$2),
      throwsA(isA<FormatException>()),
    );
  }
}

Future<void> _grantFresh() async {
  late http.Request sent;
  final api = ForgeConversationsApi(
    baseUrl: 'https://forge.example',
    accessToken: 'forge-bearer',
    httpClient: MockClient((request) async {
      sent = request;
      return _json(_grant(), status: 201);
    }),
  );
  addTearDown(api.close);
  final result = await api.grantExecutionConsent(
    conversationID: 'conversation-1',
    request: _request(),
    idempotencyKey: 'grant-key-1',
  );
  expect(result.replayed, isFalse);
  expect(result.grant.grantID, 'grant-1');
  expect(sent.method, 'POST');
  expect(
    sent.url.path,
    '/api/v1/conversations/conversation-1/execution-consents',
  );
  expect(sent.url.query, isEmpty);
  expect(sent.headers['authorization'], 'Bearer forge-bearer');
  expect(sent.headers['idempotency-key'], 'grant-key-1');
  expect(sent.headers['content-type'], 'application/json');
  expect(jsonDecode(sent.body), _request().toJson());
}

Future<void> _grantExplicitRetry() async {
  final sent = <http.Request>[];
  final api = ForgeConversationsApi(
    baseUrl: 'https://forge.example',
    accessToken: 'forge-bearer',
    httpClient: MockClient((request) async {
      sent.add(request);
      if (sent.length == 1) {
        return _json({'code': 'temporary', 'message': 'retry'}, status: 503);
      }
      return _json(_grant(replayed: true));
    }),
  );
  addTearDown(api.close);
  final request = _request();
  Future<ForgeExecutionConsentGrantResult> submit() =>
      api.grantExecutionConsent(
        conversationID: 'conversation-1',
        request: request,
        idempotencyKey: 'grant-key-1',
      );
  await expectLater(submit(), throwsA(isA<ForgeConversationsApiException>()));
  final replay = await submit();
  expect(replay.replayed, isTrue);
  expect(sent, hasLength(2));
  expect(sent[1].body, sent[0].body);
  expect(
    sent[1].headers['idempotency-key'],
    sent[0].headers['idempotency-key'],
  );
}

Future<void> _grantDrift() async {
  final cases = <(int, Map<String, dynamic>)>[
    (201, _grant(replayed: true)),
    (200, _grant()),
    (201, {..._grant(), 'extra': true}),
    (
      201,
      {
        'grant': {
          ...Map<String, dynamic>.from(_grant()['grant'] as Map),
          'extra': true,
        },
        'replayed': false,
      },
    ),
    (201, _grant(projectID: 'project-foreign')),
    (201, _grant(profileID: 'profile-foreign')),
    (201, _grant(digest: _foreignDigest)),
    (201, _grant(expiresAtMS: _expiresAtMS + 1)),
    (201, _grant(grantedAtMS: _expiresAtMS)),
  ];
  for (final (status, body) in cases) {
    final api = ForgeConversationsApi(
      baseUrl: 'https://forge.example',
      accessToken: 'forge-bearer',
      httpClient: MockClient((_) async => _json(body, status: status)),
    );
    addTearDown(api.close);
    await expectLater(
      api.grantExecutionConsent(
        conversationID: 'conversation-1',
        request: _request(),
        idempotencyKey: 'grant-key-1',
      ),
      throwsA(isA<FormatException>()),
    );
  }
}

Future<void> _grantSingleShot() async {
  var requests = 0;
  var refreshes = 0;
  final responses = <http.Response>[
    _json({'code': 'temporary'}, status: 503),
    _json({'code': 'unauthorized'}, status: 401),
  ];
  final api = ForgeConversationsApi(
    baseUrl: 'https://forge.example',
    accessToken: 'forge-bearer',
    refreshAccessToken: (_) async {
      refreshes++;
      return 'rotated-bearer';
    },
    httpClient: MockClient((_) async => responses[requests++]),
  );
  addTearDown(api.close);
  for (var explicitAttempt = 1; explicitAttempt <= 2; explicitAttempt++) {
    await expectLater(
      api.grantExecutionConsent(
        conversationID: 'conversation-1',
        request: _request(),
        idempotencyKey: 'grant-key-1',
      ),
      throwsA(isA<ForgeConversationsApiException>()),
    );
    expect(requests, explicitAttempt);
  }
  expect(refreshes, 0);
}

Future<void> _grantConversation() async {
  var requests = 0;
  final api = ForgeConversationsApi(
    baseUrl: 'https://forge.example',
    accessToken: 'forge-bearer',
    httpClient: MockClient((_) async {
      requests++;
      return _json(_grant(), status: 201);
    }),
  );
  addTearDown(api.close);
  await expectLater(
    api.grantExecutionConsent(
      conversationID: 'conversation-2',
      request: _request(),
      idempotencyKey: 'grant-key-1',
    ),
    throwsA(isA<FormatException>()),
  );
  expect(requests, 0);
}

Future<void> _revokeExact() async {
  late http.Request sent;
  final api = ForgeConversationsApi(
    baseUrl: 'https://forge.example',
    accessToken: 'forge-bearer',
    httpClient: MockClient((request) async {
      sent = request;
      return _json(_revocation(replayed: true));
    }),
  );
  addTearDown(api.close);
  final result = await api.revokeExecutionConsent(
    grantID: 'grant-1',
    idempotencyKey: 'revoke-key-1',
  );
  expect(result.replayed, isTrue);
  expect(result.revocation.grantID, 'grant-1');
  expect(sent.method, 'DELETE');
  expect(sent.url.path, '/api/v1/execution-consents/grant-1');
  expect(sent.url.query, isEmpty);
  expect(sent.body, isEmpty);
  expect(sent.headers['authorization'], 'Bearer forge-bearer');
  expect(sent.headers['idempotency-key'], 'revoke-key-1');
  expect(sent.headers.containsKey('content-type'), isFalse);
}

Future<void> _revokeExplicitRetry() async {
  final sent = <http.Request>[];
  final api = ForgeConversationsApi(
    baseUrl: 'https://forge.example',
    accessToken: 'forge-bearer',
    httpClient: MockClient((request) async {
      sent.add(request);
      if (sent.length == 1) {
        return _json({'code': 'temporary'}, status: 503);
      }
      return _json(_revocation(replayed: true));
    }),
  );
  addTearDown(api.close);
  Future<ForgeExecutionConsentRevocationResult> revoke() =>
      api.revokeExecutionConsent(
        grantID: 'grant-1',
        idempotencyKey: 'revoke-key-1',
      );
  await expectLater(revoke(), throwsA(isA<ForgeConversationsApiException>()));
  final replay = await revoke();
  expect(replay.replayed, isTrue);
  expect(sent, hasLength(2));
  expect(sent.every((request) => request.body.isEmpty), isTrue);
  expect(sent[1].url, sent[0].url);
  expect(
    sent[1].headers['idempotency-key'],
    sent[0].headers['idempotency-key'],
  );
}

Future<void> _revokeDrift() async {
  var requests = 0;
  final transientApi = ForgeConversationsApi(
    baseUrl: 'https://forge.example',
    accessToken: 'forge-bearer',
    httpClient: MockClient((_) async {
      requests++;
      return _json({'code': 'temporary'}, status: 503);
    }),
  );
  addTearDown(transientApi.close);
  await expectLater(
    transientApi.revokeExecutionConsent(
      grantID: 'grant-1',
      idempotencyKey: 'revoke-key-1',
    ),
    throwsA(isA<ForgeConversationsApiException>()),
  );
  expect(requests, 1);
  for (final body in _invalidRevocations()) {
    await _expectInvalidRevocation(body);
  }
}

List<Map<String, dynamic>> _invalidRevocations() => [
  _revocation(grantID: 'grant-foreign'),
  {..._revocation(), 'extra': true},
  {
    'revocation': {
      ...Map<String, dynamic>.from(_revocation()['revocation'] as Map),
      'extra': true,
    },
    'replayed': false,
  },
  _revocation(eventID: 'event/foreign'),
  _revocation(revokedAtMS: 0),
];

Future<void> _expectInvalidRevocation(Map<String, dynamic> body) async {
  final api = ForgeConversationsApi(
    baseUrl: 'https://forge.example',
    accessToken: 'forge-bearer',
    httpClient: MockClient((_) async => _json(body)),
  );
  addTearDown(api.close);
  await expectLater(
    api.revokeExecutionConsent(
      grantID: 'grant-1',
      idempotencyKey: 'revoke-key-1',
    ),
    throwsA(isA<FormatException>()),
  );
}

Future<void> _revokeSuccessStatus() async {
  final api = ForgeConversationsApi(
    baseUrl: 'https://forge.example',
    accessToken: 'forge-bearer',
    httpClient: MockClient((_) async => _json(_revocation(), status: 201)),
  );
  addTearDown(api.close);
  await expectLater(
    api.revokeExecutionConsent(
      grantID: 'grant-1',
      idempotencyKey: 'revoke-key-1',
    ),
    throwsA(
      isA<ForgeConversationsApiException>().having(
        (error) => error.code,
        'code',
        'unexpected_status',
      ),
    ),
  );
}

Future<void> _inputPreflight() async {
  var requests = 0;
  final api = ForgeConversationsApi(
    baseUrl: 'https://forge.example',
    accessToken: 'forge-bearer',
    httpClient: MockClient((_) async {
      requests++;
      return _json(_grant(), status: 201);
    }),
  );
  addTearDown(api.close);
  await expectLater(
    api.grantExecutionConsent(
      conversationID: 'conversation/foreign',
      request: _request(),
      idempotencyKey: 'grant-key-1',
    ),
    throwsArgumentError,
  );
  for (final key in [
    'bad\nkey',
    List.filled(129, 'x').join(),
    List.filled(65, 'é').join(),
  ]) {
    await expectLater(
      api.grantExecutionConsent(
        conversationID: 'conversation-1',
        request: _request(),
        idempotencyKey: key,
      ),
      throwsArgumentError,
    );
  }
  await expectLater(
    api.revokeExecutionConsent(
      grantID: 'grant/foreign',
      idempotencyKey: 'revoke-key-1',
    ),
    throwsArgumentError,
  );
  expect(requests, 0);
}
