// Where the Strava Client ID, secret and tokens live: Android Keystore via
// flutter_secure_storage, never the database, never a backup.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Tokens from Strava. [expiresAt] is when [accessToken] stops working.
class StravaTokens {
  const StravaTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
}

/// Storage for the user's Strava API app credentials and tokens.
abstract class StravaStore {
  Future<String?> clientId();
  Future<String?> clientSecret();
  Future<void> saveClient(String clientId, String clientSecret);

  Future<StravaTokens?> tokens();
  Future<void> saveTokens(StravaTokens tokens);
  Future<void> clearTokens();

  /// Removes the client and the tokens.
  Future<void> clearAll();
}

/// Keystore-backed store for the real app.
class SecureStravaStore implements StravaStore {
  SecureStravaStore([FlutterSecureStorage? storage])
    : _s = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _s;

  static const _kId = 'strava.clientId';
  static const _kSecret = 'strava.clientSecret';
  static const _kAccess = 'strava.accessToken';
  static const _kRefresh = 'strava.refreshToken';
  static const _kExpires = 'strava.expiresAt';

  @override
  Future<String?> clientId() => _s.read(key: _kId);

  @override
  Future<String?> clientSecret() => _s.read(key: _kSecret);

  @override
  Future<void> saveClient(String clientId, String clientSecret) async {
    await _s.write(key: _kId, value: clientId);
    await _s.write(key: _kSecret, value: clientSecret);
  }

  @override
  Future<StravaTokens?> tokens() async {
    final access = await _s.read(key: _kAccess);
    final refresh = await _s.read(key: _kRefresh);
    final expires = int.tryParse(await _s.read(key: _kExpires) ?? '');
    if (access == null || refresh == null || expires == null) return null;
    return StravaTokens(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expires * 1000),
    );
  }

  @override
  Future<void> saveTokens(StravaTokens t) async {
    await _s.write(key: _kAccess, value: t.accessToken);
    await _s.write(key: _kRefresh, value: t.refreshToken);
    await _s.write(
      key: _kExpires,
      value: (t.expiresAt.millisecondsSinceEpoch ~/ 1000).toString(),
    );
  }

  @override
  Future<void> clearTokens() async {
    await _s.delete(key: _kAccess);
    await _s.delete(key: _kRefresh);
    await _s.delete(key: _kExpires);
  }

  @override
  Future<void> clearAll() async {
    await clearTokens();
    await _s.delete(key: _kId);
    await _s.delete(key: _kSecret);
  }
}

/// In-memory store for tests.
class MemoryStravaStore implements StravaStore {
  String? _id;
  String? _secret;
  StravaTokens? _tokens;

  @override
  Future<String?> clientId() async => _id;
  @override
  Future<String?> clientSecret() async => _secret;
  @override
  Future<void> saveClient(String clientId, String clientSecret) async {
    _id = clientId;
    _secret = clientSecret;
  }

  @override
  Future<StravaTokens?> tokens() async => _tokens;
  @override
  Future<void> saveTokens(StravaTokens tokens) async => _tokens = tokens;
  @override
  Future<void> clearTokens() async => _tokens = null;
  @override
  Future<void> clearAll() async {
    _id = _secret = null;
    _tokens = null;
  }
}
