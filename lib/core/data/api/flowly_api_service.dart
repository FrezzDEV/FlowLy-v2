import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Authenticated client for FlowLy API. Audio URLs and bytes never pass here.
class FlowLyApiService {
  FlowLyApiService._();
  static final instance = FlowLyApiService._();

  static const baseUrl = String.fromEnvironment('FLOWLY_API_BASE_URL');
  static const _deviceIdKey = 'flowly.api.device_id.v1';
  static const _deviceSecretKey = 'flowly.api.device_secret.v1';
  static const _accessTokenKey = 'flowly.api.access_token.v1';
  static const _accountModeKey = 'flowly.api.account_mode.v1';
  static const _pendingEventsKey = 'flowly.api.pending_events.v1';

  static const _secureStorage = FlutterSecureStorage();

  final Map<int, Future<Map<String, dynamic>>> _similarRequests = {};
  final Map<String, Future<String>> _streamIdRequests = {};
  final Map<int, DateTime> _similarFetchedAt = {};
  String? _accessToken;
  Future<void>? _authFuture;
  Future<void>? _flushFuture;
  Future<void> _eventQueueWrite = Future<void>.value();

  bool get isConfigured => baseUrl.trim().isNotEmpty;
  bool get isAuthenticated => _accessToken != null && _accessToken!.isNotEmpty;

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$base/api/v1$path').replace(queryParameters: query);
  }

  Map<String, String> get _headers => <String, String>{
    'Accept': 'application/json',
    if (isAuthenticated) 'Authorization': 'Bearer $_accessToken',
  };

  String _randomHex(int length) {
    final random = Random.secure();
    return List<int>.generate(length, (_) => random.nextInt(256))
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  String _newUuid() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Creates or restores a stable anonymous profile for this installation.
  /// The device secret stays local; only its SHA-256 digest is stored by API.
  Future<void> initializeAnonymous() async {
    if (!isConfigured || isAuthenticated) return;
    final accountMode = await _secureStorage.read(key: _accountModeKey);
    if (accountMode == 'account') {
      // An authenticated account uses its persisted JWT. If it expires, the
      // user can sign in again; never silently switch them to a guest profile.
      _accessToken = await _secureStorage.read(key: _accessTokenKey);
      return;
    }
    final pendingAuth = _authFuture;
    if (pendingAuth != null) {
      await pendingAuth;
      return;
    }
    final auth = _initializeAnonymous();
    _authFuture = auth;
    try {
      await auth;
    } finally {
      _authFuture = null;
    }
  }

  Future<void> _initializeAnonymous() async {
    final preferences = await SharedPreferences.getInstance();
    var deviceId = preferences.getString(_deviceIdKey);
    if (deviceId == null) {
      deviceId = _newUuid();
      await preferences.setString(_deviceIdKey, deviceId);
    }
    var deviceSecret = await _secureStorage.read(key: _deviceSecretKey);
    if (deviceSecret == null) {
      deviceSecret = _randomHex(32);
      await _secureStorage.write(key: _deviceSecretKey, value: deviceSecret);
    }

    final response = await http.post(
      _uri('/auth/anonymous'),
      headers: const {'Accept': 'application/json', 'Content-Type': 'application/json'},
      body: jsonEncode({'device_id': deviceId, 'device_secret': deviceSecret}),
    ).timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) {
      throw FlowLyApiException('Anonymous authentication HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['access_token'] is! String) {
      throw const FlowLyApiException('Invalid anonymous authentication response');
    }
    _accessToken = decoded['access_token'] as String;
    await _secureStorage.write(key: _accessTokenKey, value: _accessToken!);
  }

  Future<void> _renewAnonymousToken() async {
    final accountMode = await _secureStorage.read(key: _accountModeKey);
    if (accountMode == 'account') {
      _accessToken = await _secureStorage.read(key: _accessTokenKey);
      return;
    }
    _accessToken = null;
    await _secureStorage.delete(key: _accessTokenKey);
    await initializeAnonymous();
  }

  Future<void> login({
    required String email,
    required String password,
  }) async {
    if (!isConfigured) throw const FlowLyApiException('FlowLy API is not configured');
    // Flush guest events before switching identities so the merge endpoint
    // receives a complete listening history.
    await flushEvents();
    final response = await http.post(
      _uri('/auth/login'),
      headers: const {'Accept': 'application/json'},
      body: {'username': email, 'password': password},
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw FlowLyApiException('FlowLy API login HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['access_token'] is! String) {
      throw const FlowLyApiException('Invalid FlowLy login response');
    }
    _accessToken = decoded['access_token'] as String;
    await _secureStorage.write(key: _accessTokenKey, value: _accessToken!);
    await _secureStorage.write(key: _accountModeKey, value: 'account');
    final preferences = await SharedPreferences.getInstance();
    final deviceId = preferences.getString(_deviceIdKey);
    final deviceSecret = await _secureStorage.read(key: _deviceSecretKey);
    if (deviceId != null && deviceSecret != null) {
      final mergeResponse = await http.post(
        _uri('/auth/merge-anonymous'),
        headers: {..._headers, 'Content-Type': 'application/json'},
        body: jsonEncode({'device_id': deviceId, 'device_secret': deviceSecret}),
      ).timeout(const Duration(seconds: 20));
      if (mergeResponse.statusCode != 200) {
        throw FlowLyApiException('Guest history merge HTTP ${mergeResponse.statusCode}');
      }
    }
    await preferences.remove(_pendingEventsKey);
  }

  Future<void> resetToAnonymous() async {
    if (!isConfigured) return;
    final preferences = await SharedPreferences.getInstance();
    // Pending events must never leak from one signed-in user to another.
    await preferences.remove(_pendingEventsKey);
    await preferences.remove(_deviceIdKey);
    await _secureStorage.delete(key: _deviceSecretKey);
    await _secureStorage.delete(key: _accessTokenKey);
    await _secureStorage.delete(key: _accountModeKey);
    _accessToken = null;
    try {
      await initializeAnonymous().timeout(const Duration(seconds: 5));
    } catch (_) {
      // The next authenticated request retries guest initialization.
    }
  }

  Future<void> upgradeAnonymous({
    required String email,
    required String username,
    required String password,
  }) async {
    await initializeAnonymous();
    if (!isAuthenticated) throw const FlowLyApiException('Not authenticated');
    var response = await http.post(
      _uri('/auth/upgrade'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'username': username, 'password': password}),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _renewAnonymousToken();
      response = await http.post(
        _uri('/auth/upgrade'),
        headers: {..._headers, 'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'username': username, 'password': password}),
      ).timeout(const Duration(seconds: 15));
    }
    if (response.statusCode != 200) {
      throw FlowLyApiException('Account upgrade HTTP ${response.statusCode}: ${response.body}');
    }
    await _secureStorage.write(key: _accountModeKey, value: 'account');
  }

  Future<Map<String, dynamic>> fetchSimilarData(int deezerId) {
    if (!isConfigured) {
      throw StateError('FLOWLY_API_BASE_URL is not configured');
    }
    final fetchedAt = _similarFetchedAt[deezerId];
    if (fetchedAt != null &&
        DateTime.now().difference(fetchedAt) >= const Duration(minutes: 15)) {
      _similarRequests.remove(deezerId);
      _similarFetchedAt.remove(deezerId);
    }

    return _similarRequests.putIfAbsent(deezerId, () async {
      try {
        final response = await http.get(_uri('/track/$deezerId/similar'))
            .timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) {
          throw FlowLyApiException('FlowLy API HTTP ${response.statusCode}');
        }
        final data = jsonDecode(response.body);
        if (data is! Map<String, dynamic> ||
            data['data'] is! List ||
            data['tags'] is! List) {
          throw const FlowLyApiException('Invalid similar-tracks response');
        }
        _similarFetchedAt[deezerId] = DateTime.now();
        return data;
      } catch (_) {
        _similarRequests.remove(deezerId);
        _similarFetchedAt.remove(deezerId);
        rethrow;
      }
    });
  }

  Future<void> recordPlay(int deezerId, {String? source}) =>
      recordEvent(deezerId: deezerId, eventType: 'play', source: source);

  Future<void> recordEvent({
    required int deezerId,
    required String eventType,
    int playedMs = 0,
    int durationMs = 0,
    String? source,
  }) async {
    if (!isConfigured || deezerId <= 0) return;
    final event = <String, dynamic>{
      'event_id': _newUuid(),
      'deezer_id': deezerId,
      'event_type': eventType,
      'source': source ?? 'flowly',
      'played_ms': playedMs.clamp(0, 86400000),
      'duration_ms': durationMs.clamp(0, 86400000),
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
    };
    await _serializeEventQueue(() async {
      final preferences = await SharedPreferences.getInstance();
      final pending = _readPendingEvents(preferences.getString(_pendingEventsKey));
      pending.add(event);
      if (pending.length > 500) {
        pending.removeRange(0, pending.length - 500);
      }
      await preferences.setString(_pendingEventsKey, jsonEncode(pending));
    });
    try {
      await flushEvents();
    } catch (_) {
      // Keep the event persisted; a later startup or playback event retries it.
    }
  }

  Future<void> _serializeEventQueue(Future<void> Function() action) {
    final next = _eventQueueWrite.then((_) => action());
    _eventQueueWrite = next.catchError((Object _) {});
    return next;
  }

  List<Map<String, dynamic>> _readPendingEvents(String? raw) {
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <Map<String, dynamic>>[];
      return decoded.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<void> flushEvents() {
    if (!isConfigured) return Future<void>.value();
    return _flushFuture ??= _flushPendingEvents().whenComplete(() {
      _flushFuture = null;
    });
  }

  Future<void> _flushPendingEvents() async {
    try {
      await initializeAnonymous();
    } catch (_) {
      return; // Playback and local history must not depend on API availability.
    }
    if (!isAuthenticated) return;
    await _eventQueueWrite;
    final preferences = await SharedPreferences.getInstance();
    var pending = _readPendingEvents(preferences.getString(_pendingEventsKey));
    while (pending.isNotEmpty) {
      final batch = pending.take(100).toList(growable: false);
      http.Response response;
      try {
        response = await http.post(
          _uri('/events/batch'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({'events': batch}),
        ).timeout(const Duration(seconds: 30));
      } catch (_) {
        return;
      }
      if (response.statusCode == 401) {
        try {
          await _renewAnonymousToken();
          response = await http.post(
            _uri('/events/batch'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'events': batch}),
          ).timeout(const Duration(seconds: 30));
        } catch (_) {
          return;
        }
      }
      if (response.statusCode != 200) return;
      final result = jsonDecode(response.body);
      if (result is! Map<String, dynamic>) return;
      final processedIds = (result['processed_event_ids'] is List
          ? (result['processed_event_ids'] as List).whereType<String>().toSet()
          : <String>{});
      final unknownIds = (result['unknown_event_ids'] is List
          ? (result['unknown_event_ids'] as List).whereType<String>().toSet()
          : <String>{});
      if (processedIds.isEmpty && unknownIds.isEmpty) return;
      late List<Map<String, dynamic>> updatedPending;
      await _serializeEventQueue(() async {
        final current = _readPendingEvents(preferences.getString(_pendingEventsKey));
        final unresolved = current
            .where((event) => unknownIds.contains(event['event_id']))
            .toList(growable: false);
        final unresolvedIds = unresolved.map((event) => event['event_id']).toSet();
        final remaining = current
            .where((event) =>
                !processedIds.contains(event['event_id']) &&
                !unresolvedIds.contains(event['event_id']))
            .toList();
        final currentIds = remaining.map((event) => event['event_id']).toSet();
        remaining.addAll(unresolved.where(
          (event) => !currentIds.contains(event['event_id']),
        ));
        // Move unresolved catalog IDs behind later events so one unavailable
        // track cannot block the entire offline queue.
        updatedPending = remaining;
        await preferences.setString(_pendingEventsKey, jsonEncode(updatedPending));
      });
      pending = updatedPending;
      if (processedIds.isEmpty && pending.length <= batch.length) return;
    }
  }

  Future<List<Map<String, dynamic>>> fetchRecommendationFeed({
    int limit = 30,
    int offset = 0,
    String language = 'ru',
  }) async {
    await initializeAnonymous();
    if (!isAuthenticated) return const <Map<String, dynamic>>[];
    var response = await http.get(_uri('/recommendations/feed', {
      'limit': '$limit',
      'offset': '$offset',
      'language': language,
    }), headers: _headers).timeout(const Duration(seconds: 60));
    if (response.statusCode == 401) {
      await _renewAnonymousToken();
      response = await http.get(_uri('/recommendations/feed', {
        'limit': '$limit',
        'offset': '$offset',
        'language': language,
      }), headers: _headers).timeout(const Duration(seconds: 45));
    }
    if (response.statusCode != 200) {
      throw FlowLyApiException('Recommendation feed HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['data'] is! List) {
      throw const FlowLyApiException('Invalid recommendation feed response');
    }
    return (decoded['data'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> fetchDiscoverFeed({int limit = 30, String language = 'ru'}) async {
    await initializeAnonymous();
    if (!isAuthenticated) return const <Map<String, dynamic>>[];
    final response = await http.get(_uri('/recommendations/discover', {
      'limit': '$limit',
      'language': language,
    }),
        headers: _headers).timeout(const Duration(seconds: 45));
    if (response.statusCode != 200) {
      throw FlowLyApiException('Discovery feed HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['data'] is! List) {
      throw const FlowLyApiException('Invalid discovery feed response');
    }
    return (decoded['data'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> fetchRadio(
    int deezerId, {
    int limit = 30,
    String language = 'ru',
  }) async {
    await initializeAnonymous();
    if (!isAuthenticated) return const <Map<String, dynamic>>[];
    final response = await http.get(_uri('/tracks/$deezerId/radio', {
      'limit': '$limit',
      'language': language,
    }),
        headers: _headers).timeout(const Duration(seconds: 45));
    if (response.statusCode != 200) {
      throw FlowLyApiException('Track radio HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['data'] is! List) {
      throw const FlowLyApiException('Invalid track radio response');
    }
    return (decoded['data'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  /// Catalog search through YouTube Music. Every result is cached by the API.
  Future<List<Map<String, dynamic>>> searchTracks(
    String query, {
    int limit = 25,
  }) async {
    if (!isConfigured || query.trim().isEmpty) {
      return const <Map<String, dynamic>>[];
    }
    final response = await http.get(_uri('/search', {
      'q': query.trim(),
      'limit': '$limit',
      'provider': 'youtube',
    })).timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw FlowLyApiException('Track search HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['data'] is! List) {
      throw const FlowLyApiException('Invalid track search response');
    }
    return (decoded['data'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> fetchTasteProfile() async {
    await initializeAnonymous();
    final response = await http.get(_uri('/me/taste-profile'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw FlowLyApiException('Taste profile HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FlowLyApiException('Invalid taste profile response');
    }
    return decoded;
  }

  Future<List<Map<String, dynamic>>> fetchPopularTracks({
    int limit = 20,
    int days = 30,
  }) async {
    if (!isConfigured) return const <Map<String, dynamic>>[];
    final response = await http.get(_uri('/chart', {'limit': '$limit'}))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw FlowLyApiException('FlowLy API chart HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['data'] is! List) {
      throw const FlowLyApiException('Invalid chart response');
    }
    return (decoded['data'] as List)
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
  }


  Future<Map<String, dynamic>> fetchDiscoveryPreferences() async {
    await initializeAnonymous();
    final response = await http.get(_uri('/me/discovery-preferences'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw FlowLyApiException('Discovery preferences HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FlowLyApiException('Invalid discovery preferences response');
    }
    return decoded;
  }

  Future<void> saveDiscoveryPreferences({
    required List<String> preferredArtists,
    required List<String> excludedTags,
  }) async {
    await initializeAnonymous();
    final response = await http.put(
      _uri('/me/discovery-preferences'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'preferred_artists': preferredArtists,
        'excluded_tags': excludedTags,
      }),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw FlowLyApiException('Save discovery preferences HTTP ${response.statusCode}');
    }
  }

  Future<List<Map<String, dynamic>>> searchArtists(String query) async {
    await initializeAnonymous();
    final response = await http.get(
      _uri('/artists/search', {'q': query, 'limit': '20'}),
      headers: _headers,
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw FlowLyApiException('Artist search HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['data'] is! List) {
      throw const FlowLyApiException('Invalid artist search response');
    }
    return (decoded['data'] as List).whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  /// A call to the listening rooms. Errors carry the HTTP status.
  Future<Map<String, dynamic>> roomRequest(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    if (!isConfigured) throw const FlowLyApiException('Room HTTP 404');
    await initializeAnonymous();
    final request = http.Request(method, _uri('/rooms$path'));
    request.headers.addAll(_headers);
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final client = http.Client();
    try {
      final response = await http.Response.fromStream(
        await client.send(request).timeout(const Duration(seconds: 20)),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FlowLyApiException('Room HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const FlowLyApiException('Invalid room response');
      }
      return decoded;
    } finally {
      client.close();
    }
  }

  /// Which of these tracks listeners have marked as AI-generated.
  Future<List<int>> fetchAiFlags(List<int> ids) async {
    final response = await http
        .get(_uri('/tracks/ai-flags', {'ids': ids.join(',')}), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw FlowLyApiException('AI flags HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    final found = decoded is Map ? decoded['ids'] : null;
    return [
      if (found is List)
        for (final id in found.whereType<num>()) id.toInt(),
    ];
  }

  Future<void> reportAiTrack(int deezerId, {String reason = 'suspected_ai', String? details}) async {
    await initializeAnonymous();
    final response = await http.post(
      _uri('/tracks/$deezerId/report-ai'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'reason': reason, 'details': details}),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw FlowLyApiException('AI track report HTTP ${response.statusCode}');
    }
  }

  Future<String> resolveYouTubeVideoId(int deezerId, {bool refresh = false}) async {
    if (!isConfigured) {
      throw StateError('FLOWLY_API_BASE_URL is not configured');
    }

    // Playback and prefetch can request the same track at almost the same
    // time. Share one in-flight lookup instead of sending duplicate requests.
    final key = '$deezerId:${refresh ? 'refresh' : 'cached'}';
    final pending = _streamIdRequests[key];
    if (pending != null) return pending;

    final request = _resolveYouTubeVideoIdWithRetry(deezerId, refresh: refresh);
    _streamIdRequests[key] = request;
    try {
      return await request;
    } finally {
      if (identical(_streamIdRequests[key], request)) {
        _streamIdRequests.remove(key);
      }
    }
  }

  Future<String> _resolveYouTubeVideoIdWithRetry(
    int deezerId, {
    required bool refresh,
  }) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final response = await http.get(_uri(
        '/track/$deezerId/stream',
        refresh ? {'refresh': 'true'} : null,
      )).timeout(const Duration(seconds: 70));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is! Map<String, dynamic>) {
          throw const FlowLyApiException('Invalid stream-ID response');
        }
        final videoId = data['yt_video_id']?.toString();
        if (videoId == null ||
            !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) {
          throw const FlowLyApiException('API did not return a valid yt_video_id');
        }
        return videoId;
      }

      final transient = response.statusCode == 502 ||
          response.statusCode == 503 ||
          response.statusCode == 504;
      // 503 here usually means the server cannot reach Deezer: one retry is
      // enough before the player looks for the song by name.
      if (transient && attempt < (response.statusCode == 503 ? 1 : 2)) {
        await Future.delayed(Duration(milliseconds: 400 * (attempt + 1)));
        continue;
      }
      throw FlowLyApiException('FlowLy API HTTP ${response.statusCode}');
    }
    throw const FlowLyApiException('Stream lookup failed after retries');
  }
}

class FlowLyApiException implements Exception {
  const FlowLyApiException(this.message);
  final String message;
  @override
  String toString() => message;
}
