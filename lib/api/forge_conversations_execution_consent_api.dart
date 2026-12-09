part of 'forge_conversations_api.dart';

extension ForgeConversationsApiExecutionConsent on ForgeConversationsApi {
  /// Reads the owner-scoped execution profile preview for one Conversation.
  ///
  /// This candidate is intentionally read-only. A successful response only
  /// describes the server-selected project/profile and the maximum consent
  /// lifetime; it does not grant consent or enable Run/device execution.
  /// Production Forge keeps this route behind the execution governance gate.
  Future<ForgeExecutionConsentPreview> getExecutionConsentPreview({
    required String conversationID,
    bool retryUnauthorized = true,
  }) async {
    if (!_validConversationRequestID(conversationID)) {
      throw ArgumentError.value(conversationID, 'conversationID');
    }
    final path =
        '/conversations/${Uri.encodeComponent(conversationID)}'
        '/execution-consents';
    final root = await _requestJson(
      'GET',
      path,
      retryUnauthorized: retryUnauthorized,
    );
    final preview = ForgeExecutionConsentPreview.fromJson(root);
    if (preview.conversationID != conversationID) {
      throw const FormatException(
        'Forge returned an execution consent preview for another conversation.',
      );
    }
    return preview;
  }

  /// Grants consent for the exact project/profile anchors confirmed by the
  /// caller. The POST is single-shot, including on 401; an uncertain caller
  /// retry must reuse the same request and idempotency key explicitly.
  Future<ForgeExecutionConsentGrantResult> grantExecutionConsent({
    required String conversationID,
    required ForgeExecutionConsentGrantRequest request,
    required String idempotencyKey,
  }) async {
    if (!_validConversationRequestID(conversationID)) {
      throw ArgumentError.value(conversationID, 'conversationID');
    }
    if (!_validExecutionConsentIdempotencyKey(idempotencyKey)) {
      throw ArgumentError.value(idempotencyKey, 'idempotencyKey');
    }
    if (request.expectedConversationID != conversationID) {
      throw const FormatException(
        'Forge execution consent confirmation changed conversations.',
      );
    }
    final path =
        '/conversations/${Uri.encodeComponent(conversationID)}'
        '/execution-consents';
    final response = await _requestJsonResponse(
      'POST',
      path,
      body: request.toJson(),
      idempotencyKey: idempotencyKey,
      expectedStatuses: const {200, 201},
      retryUnauthorized: false,
    );
    final result = ForgeExecutionConsentGrantResult.fromJson(response.body);
    final expectedStatus = result.replayed ? 200 : 201;
    final grant = result.grant;
    if (response.statusCode != expectedStatus ||
        grant.projectID != request.expectedProjectID ||
        grant.profileID != request.expectedProfileID ||
        grant.profileSHA256 != request.expectedProfileSHA256 ||
        grant.expiresAtMS != request.expiresAtMS) {
      throw const FormatException(
        'Forge returned an execution consent grant with invalid binding.',
      );
    }
    return result;
  }

  /// Revokes one exact grant. DELETE is body-free and single-shot; callers
  /// retain the supplied key for an explicit retry after an uncertain result.
  Future<ForgeExecutionConsentRevocationResult> revokeExecutionConsent({
    required String grantID,
    required String idempotencyKey,
  }) async {
    if (!_validConversationRequestID(grantID)) {
      throw ArgumentError.value(grantID, 'grantID');
    }
    if (!_validExecutionConsentIdempotencyKey(idempotencyKey)) {
      throw ArgumentError.value(idempotencyKey, 'idempotencyKey');
    }
    final path = '/execution-consents/${Uri.encodeComponent(grantID)}';
    final response = await _requestJsonResponse(
      'DELETE',
      path,
      idempotencyKey: idempotencyKey,
      retryUnauthorized: false,
    );
    final result = ForgeExecutionConsentRevocationResult.fromJson(
      response.body,
    );
    if (result.revocation.grantID != grantID) {
      throw const FormatException(
        'Forge returned an execution consent revocation for another grant.',
      );
    }
    return result;
  }

  bool _validExecutionConsentIdempotencyKey(String value) =>
      _validIdempotencyKey(value) &&
      utf8.encode(value).length <= forgeExecutionConsentMaxIdempotencyKeyBytes;
}
