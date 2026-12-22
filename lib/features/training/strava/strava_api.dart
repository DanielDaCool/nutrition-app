// Thin Strava v3 client. Talks HTTP through an injected client so tests use
// MockClient; no real network in tests. Holds no credentials itself.

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'strava_store.dart';

/// Where Strava sends the browser back after login. The scheme is declared in
/// the Android manifest (CallbackActivity); Strava's "Authorization Callback
/// Domain" must be `localhost`.
const stravaCallbackScheme = 'healthapp';
const stravaRedirectUri = '$stravaCallbackScheme://localhost';

/// Why a Strava call failed. [message] is safe to show to the user.
class StravaException implements Exception {
  const StravaException(this.message, {this.statusCode, this.needsReconnect});

  final String message;
  final int? statusCode;

  /// The refresh token was rejected: the user has to connect again.
  final bool? needsReconnect;

  bool get rateLimited => statusCode == 429;

  @override
  String toString() => 'StravaException: $message';
}

class StravaApi {
  StravaApi({
    required this.client,
    required this.store,
    required this.now,
    Uri? base,
  }) : _base = base ?? Uri.parse('https://www.strava.com');

  final http.Client client;
  final StravaStore store;
  final DateTime Function() now;
  final Uri _base;

  /// Counts HTTP requests made, for logging and tests.
  int requestCount = 0;

  /// The login page to open in the browser.
  Uri authorizeUri(String clientId, {String? state}) => _base.replace(
    path: '/oauth/authorize',
    queryParameters: {
      'client_id': clientId,
      'redirect_uri': stravaRedirectUri,
      'response_type': 'code',
      'approval_prompt': 'auto',
      'scope': 'read,activity:read_all',
      'state': ?state,
    },
  );

  /// Swaps the `code` Strava put in the callback URL for tokens and keeps them.
  Future<void> exchangeCode(String code) async {
    final id = await store.clientId();
    final secret = await store.clientSecret();
    if (id == null || secret == null) {
      throw const StravaException('Enter your Strava Client ID and secret.');
    }
    final json = await _postToken({
      'client_id': id,
      'client_secret': secret,
      'code': code,
      'grant_type': 'authorization_code',
    });
    await store.saveTokens(_tokensFrom(json));
  }

  /// A token that is good for at least another minute, refreshing if needed.
  Future<String> validAccessToken() async {
    final t = await store.tokens();
    if (t == null) {
      throw const StravaException(
        'Not connected to Strava.',
        needsReconnect: true,
      );
    }
    if (t.expiresAt.isAfter(now().add(const Duration(minutes: 1)))) {
      return t.accessToken;
    }
    final id = await store.clientId();
    final secret = await store.clientSecret();
    if (id == null || secret == null) {
      throw const StravaException(
        'Strava Client ID and secret are missing.',
        needsReconnect: true,
      );
    }
    try {
      final json = await _postToken({
        'client_id': id,
        'client_secret': secret,
        'grant_type': 'refresh_token',
        'refresh_token': t.refreshToken,
      });
      final fresh = _tokensFrom(json);
      await store.saveTokens(fresh);
      return fresh.accessToken;
    } on StravaException catch (e) {
      if (e.statusCode == 400 || e.statusCode == 401) {
        // Another isolate (the background sync) may have refreshed and saved
        // new tokens while ours was in flight: the old refresh token is then
        // spent. Use theirs; only clear if nothing changed.
        final latest = await store.tokens();
        if (latest != null && latest.refreshToken != t.refreshToken) {
          if (latest.expiresAt.isAfter(now().add(const Duration(minutes: 1)))) {
            return latest.accessToken;
          }
          throw const StravaException(
            "Strava login was just refreshed elsewhere. Try again.",
          );
        }
        if (latest == null) {
          throw const StravaException(
            'Not connected to Strava.',
            needsReconnect: true,
          );
        }
        await store.clearTokens();
        throw const StravaException(
          'Strava login expired. Connect again.',
          needsReconnect: true,
        );
      }
      rethrow;
    }
  }

  /// Activities that started after [after] (one 1-based [page] of up to
  /// [perPage]).
  Future<List<Map<String, dynamic>>> listActivities({
    required DateTime after,
    int perPage = 100,
    int page = 1,
  }) async {
    final json = await _get('/api/v3/athlete/activities', {
      'after': (after.millisecondsSinceEpoch ~/ 1000).toString(),
      'per_page': '$perPage',
      'page': '$page',
    });
    if (json is! List) throw const StravaException('Unexpected Strava reply.');
    return [
      for (final a in json)
        if (a is Map<String, dynamic>) a,
    ];
  }

  /// Full activity, including the description the list leaves out.
  Future<Map<String, dynamic>> getActivity(int id) async {
    final json = await _get('/api/v3/activities/$id', const {});
    if (json is! Map<String, dynamic>) {
      throw const StravaException('Unexpected Strava reply.');
    }
    return json;
  }

  /// Time and heart-rate streams of an activity, or null if it has no
  /// heart-rate data (Strava answers 404 for missing streams).
  Future<({List<num> time, List<num> heartRate})?> getHeartRateStream(
    int id,
  ) async {
    final Object? json;
    try {
      json = await _get('/api/v3/activities/$id/streams', {
        'keys': 'time,heartrate',
        'key_by_type': 'true',
      });
    } on StravaException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
    if (json is! Map) return null;
    final t = (json['time'] as Map?)?['data'];
    final h = (json['heartrate'] as Map?)?['data'];
    if (t is! List || h is! List) return null;
    return (time: t.cast<num>(), heartRate: h.cast<num>());
  }

  /// `/athlete/zones` response as decoded JSON.
  Future<Object?> getZones() => _get('/api/v3/athlete/zones', const {});

  Future<Object?> _get(String path, Map<String, String> query) async {
    final token = await validAccessToken();
    final uri = _base.replace(
      path: path,
      queryParameters: query.isEmpty ? null : query,
    );
    requestCount++;
    final http.Response res;
    try {
      res = await client.get(uri, headers: {'Authorization': 'Bearer $token'});
    } catch (_) {
      throw const StravaException("Couldn't reach Strava.");
    }
    return _decode(res);
  }

  Future<Map<String, dynamic>> _postToken(Map<String, String> body) async {
    requestCount++;
    final http.Response res;
    try {
      res = await client.post(_base.replace(path: '/oauth/token'), body: body);
    } catch (_) {
      throw const StravaException("Couldn't reach Strava.");
    }
    final json = _decode(res);
    if (json is! Map<String, dynamic>) {
      throw const StravaException('Unexpected Strava reply.');
    }
    return json;
  }

  Object? _decode(http.Response res) {
    if (res.statusCode == 429) {
      throw StravaException(
        'Strava limit reached. Try again later.',
        statusCode: 429,
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StravaException(
        res.statusCode == 401
            ? 'Strava refused the login.'
            : 'Strava error ${res.statusCode}.',
        statusCode: res.statusCode,
      );
    }
    try {
      return jsonDecode(res.body);
    } on FormatException {
      throw const StravaException('Unexpected Strava reply.');
    }
  }

  StravaTokens _tokensFrom(Map<String, dynamic> j) {
    final access = j['access_token'];
    final refresh = j['refresh_token'];
    final expires = j['expires_at'];
    if (access is! String || refresh is! String || expires is! num) {
      throw const StravaException('Unexpected Strava reply.');
    }
    return StravaTokens(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expires.toInt() * 1000),
    );
  }
}
