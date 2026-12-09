part of 'forge_conversations_models.dart';

const forgeExecutionConsentMaxIdempotencyKeyBytes = 128;

/// The read-only execution-consent preview returned for one owned
/// Conversation. This candidate is metadata only: it does not grant consent,
/// create a Run, select a device, or release execution authority.
///
/// Keep this DTO closed because the preview is also the exact input contract
/// for the later explicit consent confirmation. Unknown fields must not be
/// silently carried into a confirmation flow.
final class ForgeExecutionConsentPreview {
  final String conversationID;
  final String projectID;
  final String profileID;
  final String profileSHA256;
  final int maximumTTLMS;

  const ForgeExecutionConsentPreview({
    required this.conversationID,
    required this.projectID,
    required this.profileID,
    required this.profileSHA256,
    required this.maximumTTLMS,
  });

  factory ForgeExecutionConsentPreview.fromJson(ForgeJson json) {
    _requireExactKeys(json, const {
      'conversation_id',
      'project_id',
      'profile_id',
      'profile_sha256',
      'maximum_ttl_ms',
    });
    final conversationID = _requiredExactText(json, 'conversation_id');
    final projectID = _requiredExactText(json, 'project_id');
    final profileID = _requiredExactText(json, 'profile_id');
    final profileSHA256 = _requiredExactText(json, 'profile_sha256');
    final maximumTTLMS = _requiredPositiveInt(json, 'maximum_ttl_ms');
    if (!_validExecutionConsentID(conversationID) ||
        !_validExecutionConsentID(projectID) ||
        !_validExecutionConsentID(profileID) ||
        !_validExecutionConsentDigest(profileSHA256) ||
        maximumTTLMS > _maxForgeExecutionConsentTTLMS) {
      throw const FormatException('Invalid Forge execution consent preview.');
    }
    return ForgeExecutionConsentPreview(
      conversationID: conversationID,
      projectID: projectID,
      profileID: profileID,
      profileSHA256: profileSHA256,
      maximumTTLMS: maximumTTLMS,
    );
  }

  ForgeJson toJson() => {
    'conversation_id': conversationID,
    'project_id': projectID,
    'profile_id': profileID,
    'profile_sha256': profileSHA256,
    'maximum_ttl_ms': maximumTTLMS,
  };
}

/// Exact confirmation body for one execution-consent grant.
final class ForgeExecutionConsentGrantRequest {
  final String expectedConversationID;
  final String expectedProjectID;
  final String expectedProfileID;
  final String expectedProfileSHA256;
  final int expiresAtMS;
  final int confirmedAtMS;
  final int maximumTTLMS;

  const ForgeExecutionConsentGrantRequest._({
    required this.expectedConversationID,
    required this.expectedProjectID,
    required this.expectedProfileID,
    required this.expectedProfileSHA256,
    required this.expiresAtMS,
    required this.confirmedAtMS,
    required this.maximumTTLMS,
  });

  factory ForgeExecutionConsentGrantRequest.fromPreview({
    required ForgeExecutionConsentPreview preview,
    required int expiresAtMS,
    required int nowMS,
  }) {
    final validatedPreview = ForgeExecutionConsentPreview.fromJson(
      preview.toJson(),
    );
    if (nowMS < 0 ||
        nowMS > _maxSafeForgeCursor ||
        expiresAtMS <= nowMS ||
        expiresAtMS > _maxSafeForgeCursor ||
        expiresAtMS - nowMS > validatedPreview.maximumTTLMS) {
      throw const FormatException(
        'Invalid Forge execution consent grant request.',
      );
    }
    return ForgeExecutionConsentGrantRequest._(
      expectedConversationID: validatedPreview.conversationID,
      expectedProjectID: validatedPreview.projectID,
      expectedProfileID: validatedPreview.profileID,
      expectedProfileSHA256: validatedPreview.profileSHA256,
      expiresAtMS: expiresAtMS,
      confirmedAtMS: nowMS,
      maximumTTLMS: validatedPreview.maximumTTLMS,
    );
  }

  ForgeJson toJson() => {
    'confirm_execution_profile': true,
    'expected_project_id': expectedProjectID,
    'expected_profile_id': expectedProfileID,
    'expected_profile_sha256': expectedProfileSHA256,
    'expires_at_ms': expiresAtMS,
  };
}

final class ForgeExecutionConsentGrant {
  final String grantID;
  final String projectID;
  final String profileID;
  final String profileSHA256;
  final int grantedAtMS;
  final int expiresAtMS;

  const ForgeExecutionConsentGrant._({
    required this.grantID,
    required this.projectID,
    required this.profileID,
    required this.profileSHA256,
    required this.grantedAtMS,
    required this.expiresAtMS,
  });

  factory ForgeExecutionConsentGrant.fromJson(ForgeJson json) {
    _requireExactKeys(json, const {
      'grant_id',
      'project_id',
      'profile_id',
      'profile_sha256',
      'granted_at_ms',
      'expires_at_ms',
    });
    final grantID = _requiredExactText(json, 'grant_id');
    final projectID = _requiredExactText(json, 'project_id');
    final profileID = _requiredExactText(json, 'profile_id');
    final digest = _requiredExactText(json, 'profile_sha256');
    final grantedAtMS = _requiredPositiveInt(json, 'granted_at_ms');
    final expiresAtMS = _requiredPositiveInt(json, 'expires_at_ms');
    if (!_validExecutionConsentID(grantID) ||
        !_validExecutionConsentID(projectID) ||
        !_validExecutionConsentID(profileID) ||
        !_validExecutionConsentDigest(digest) ||
        grantedAtMS >= expiresAtMS) {
      throw const FormatException(
        'Invalid Forge execution consent grant receipt.',
      );
    }
    return ForgeExecutionConsentGrant._(
      grantID: grantID,
      projectID: projectID,
      profileID: profileID,
      profileSHA256: digest,
      grantedAtMS: grantedAtMS,
      expiresAtMS: expiresAtMS,
    );
  }

  ForgeJson toJson() => {
    'grant_id': grantID,
    'project_id': projectID,
    'profile_id': profileID,
    'profile_sha256': profileSHA256,
    'granted_at_ms': grantedAtMS,
    'expires_at_ms': expiresAtMS,
  };
}

final class ForgeExecutionConsentGrantResult {
  final ForgeExecutionConsentGrant grant;
  final bool replayed;

  const ForgeExecutionConsentGrantResult._({
    required this.grant,
    required this.replayed,
  });

  factory ForgeExecutionConsentGrantResult.fromJson(ForgeJson json) {
    _requireExactKeys(json, const {'grant', 'replayed'});
    final replayed = json['replayed'];
    if (replayed is! bool) {
      throw const FormatException(
        'Invalid Forge execution consent grant result.',
      );
    }
    return ForgeExecutionConsentGrantResult._(
      grant: ForgeExecutionConsentGrant.fromJson(
        _requiredObject(json, 'grant'),
      ),
      replayed: replayed,
    );
  }

  ForgeJson toJson() => {'grant': grant.toJson(), 'replayed': replayed};
}

final class ForgeExecutionConsentRevocation {
  final String eventID;
  final String grantID;
  final int revokedAtMS;

  const ForgeExecutionConsentRevocation._({
    required this.eventID,
    required this.grantID,
    required this.revokedAtMS,
  });

  factory ForgeExecutionConsentRevocation.fromJson(ForgeJson json) {
    _requireExactKeys(json, const {'event_id', 'grant_id', 'revoked_at_ms'});
    final eventID = _requiredExactText(json, 'event_id');
    final grantID = _requiredExactText(json, 'grant_id');
    final revokedAtMS = _requiredPositiveInt(json, 'revoked_at_ms');
    if (!_validExecutionConsentID(eventID) ||
        !_validExecutionConsentID(grantID)) {
      throw const FormatException(
        'Invalid Forge execution consent revocation receipt.',
      );
    }
    return ForgeExecutionConsentRevocation._(
      eventID: eventID,
      grantID: grantID,
      revokedAtMS: revokedAtMS,
    );
  }

  ForgeJson toJson() => {
    'event_id': eventID,
    'grant_id': grantID,
    'revoked_at_ms': revokedAtMS,
  };
}

final class ForgeExecutionConsentRevocationResult {
  final ForgeExecutionConsentRevocation revocation;
  final bool replayed;

  const ForgeExecutionConsentRevocationResult._({
    required this.revocation,
    required this.replayed,
  });

  factory ForgeExecutionConsentRevocationResult.fromJson(ForgeJson json) {
    _requireExactKeys(json, const {'revocation', 'replayed'});
    final replayed = json['replayed'];
    if (replayed is! bool) {
      throw const FormatException(
        'Invalid Forge execution consent revocation result.',
      );
    }
    return ForgeExecutionConsentRevocationResult._(
      revocation: ForgeExecutionConsentRevocation.fromJson(
        _requiredObject(json, 'revocation'),
      ),
      replayed: replayed,
    );
  }

  ForgeJson toJson() => {
    'revocation': revocation.toJson(),
    'replayed': replayed,
  };
}

bool _validExecutionConsentID(String value) => _validConversationID(value);

bool _validExecutionConsentDigest(String value) =>
    RegExp(r'^[0-9a-f]{64}$').hasMatch(value);
