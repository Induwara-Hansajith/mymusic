import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'storage_service.dart';

enum CloudSyncStatus { idle, syncing, synced, offline, error }

class _CachedDnsEntry {
  final List<InternetAddress> addresses;
  final DateTime expiresAt;

  const _CachedDnsEntry({
    required this.addresses,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// Resilient HTTP client for Supabase auth/sync calls:
/// - Retries transient socket/DNS/timeout errors (e.g. when returning from Chrome Custom Tabs)
/// - Falls back to Cloudflare (`1.1.1.1`) and Google (`8.8.8.8`) DNS-over-HTTPS when system DNS fails,
///   while preserving full TLS SNI and hostname certificate verification via `HttpClient.connectionFactory`.
class ResilientDnsHttpClient extends http.BaseClient {
  ResilientDnsHttpClient({
    http.Client Function()? innerClientFactory,
    Future<List<InternetAddress>> Function(String host)? systemLookup,
    Future<List<InternetAddress>> Function(String host)? dohLookup,
    this.maxAttempts = 3,
    this.retryDelay = const Duration(milliseconds: 450),
  })  : _systemLookup = systemLookup ?? InternetAddress.lookup,
        _dohLookup = dohLookup ?? resolveViaDoh {
    _inner = (innerClientFactory ?? _buildDefaultClient)();
  }

  final Future<List<InternetAddress>> Function(String host) _systemLookup;
  final Future<List<InternetAddress>> Function(String host) _dohLookup;
  final int maxAttempts;
  final Duration retryDelay;
  late final http.Client _inner;
  final Map<String, _CachedDnsEntry> _dnsCache = {};
  final Map<String, int> _dnsIndex = {};

  static List<InternetAddress> parseDohIpAddresses(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const [];
    final answers = decoded['Answer'];
    if (answers is! List) return const [];
    final results = <InternetAddress>[];
    for (final entry in answers) {
      if (entry is! Map) continue;
      if (entry['type'] != 1) continue;
      final raw = entry['data']?.toString().trim() ?? '';
      final parsed = InternetAddress.tryParse(raw);
      if (parsed != null && parsed.type == InternetAddressType.IPv4) {
        results.add(parsed);
      }
    }
    return results;
  }

  static Future<List<InternetAddress>> resolveViaDoh(String host) async {
    final encoded = Uri.encodeQueryComponent(host);
    final endpoints = <Uri>[
      Uri.parse('https://1.1.1.1/dns-query?name=$encoded&type=A'),
      Uri.parse('https://8.8.8.8/resolve?name=$encoded&type=A'),
    ];
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      for (final uri in endpoints) {
        try {
          final req = await client.getUrl(uri).timeout(const Duration(seconds: 4));
          req.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
          final resp = await req.close().timeout(const Duration(seconds: 4));
          final body = await utf8.decoder.bind(resp).join();
          if (resp.statusCode >= 200 && resp.statusCode < 300) {
            final ips = parseDohIpAddresses(body);
            if (ips.isNotEmpty) return ips;
          }
        } catch (e) {
          debugPrint('[ResilientDnsHttpClient] DoH lookup failed via ${uri.host}: $e');
        }
      }
    } finally {
      client.close(force: true);
    }
    return const [];
  }

  static bool isNetworkError(Object error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is HandshakeException ||
        error is http.ClientException) {
      return true;
    }
    final msg = error.toString();
    return msg.contains('SocketException') ||
        msg.contains('Failed host lookup') ||
        msg.contains('ClientException') ||
        msg.contains('TimeoutException');
  }

  http.Client _buildDefaultClient() {
    final io = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..connectionFactory = _connectWithDnsFallback;
    return IOClient(io);
  }

  Future<ConnectionTask<Socket>> _startConnect(Uri uri, Object target, int port) async {
    if (uri.scheme == 'https') {
      Socket? raw;
      final future = () async {
        raw = await Socket.connect(
          target,
          port,
          timeout: const Duration(seconds: 6),
        );
        return SecureSocket.secure(raw!, host: uri.host);
      }();
      return ConnectionTask.fromSocket(future, () => raw?.destroy());
    }
    return Socket.startConnect(target, port);
  }

  Future<ConnectionTask<Socket>> _connectWithDnsFallback(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    final port = uri.port;
    if (proxyHost != null && proxyHost.isNotEmpty) {
      return Socket.startConnect(proxyHost, proxyPort ?? port);
    }
    final host = uri.host;
    if (InternetAddress.tryParse(host) != null) {
      return _startConnect(uri, host, port);
    }

    final cached = _dnsCache[host];
    if (cached != null && !cached.isExpired && cached.addresses.isNotEmpty) {
      final idx = (_dnsIndex[host] ?? 0) % cached.addresses.length;
      return _startConnect(uri, cached.addresses[idx], port);
    }

    List<InternetAddress> sysAddrs = const [];
    try {
      sysAddrs = await _systemLookup(host).timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('[ResilientDnsHttpClient] System DNS failed for $host ($e), trying DoH...');
    }
    if (sysAddrs.isNotEmpty) {
      _dnsCache[host] = _CachedDnsEntry(
        addresses: sysAddrs,
        expiresAt: DateTime.now().add(const Duration(minutes: 2)),
      );
      _dnsIndex[host] = 0;
      return _startConnect(uri, sysAddrs.first, port);
    }

    final dohAddrs = await _dohLookup(host);
    if (dohAddrs.isNotEmpty) {
      _dnsCache[host] = _CachedDnsEntry(
        addresses: dohAddrs,
        expiresAt: DateTime.now().add(const Duration(minutes: 5)),
      );
      _dnsIndex[host] = 0;
      debugPrint('[ResilientDnsHttpClient] Resolved $host via DoH -> ${dohAddrs.first.address}');
      return _startConnect(uri, dohAddrs.first, port);
    }

    // Last attempt with standard host resolution so OS error details remain accurate.
    return _startConnect(uri, host, port);
  }

  void _advanceOrInvalidateDns(String host) {
    final cached = _dnsCache[host];
    if (cached == null) return;
    final nextIdx = (_dnsIndex[host] ?? 0) + 1;
    if (nextIdx < cached.addresses.length) {
      _dnsIndex[host] = nextIdx;
    } else {
      _dnsCache.remove(host);
      _dnsIndex.remove(host);
    }
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bodyBytes = await request.finalize().toBytes();
    final attempts = maxAttempts < 1 ? 1 : maxAttempts;

    for (int attempt = 0; attempt < attempts; attempt++) {
      final reqCopy = http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection;
      if (bodyBytes.isNotEmpty) {
        reqCopy.bodyBytes = bodyBytes;
      }

      try {
        final streamedResp = await _inner.send(reqCopy);
        final respBytes = await streamedResp.stream.toBytes();
        return http.StreamedResponse(
          Stream<List<int>>.value(respBytes),
          streamedResp.statusCode,
          contentLength: respBytes.length,
          request: streamedResp.request,
          headers: streamedResp.headers,
          isRedirect: streamedResp.isRedirect,
          persistentConnection: streamedResp.persistentConnection,
          reasonPhrase: streamedResp.reasonPhrase,
        );
      } catch (e) {
        final isLast = attempt >= attempts - 1;
        if (isLast || !isNetworkError(e)) {
          rethrow;
        }
        _advanceOrInvalidateDns(request.url.host);
        debugPrint(
          '[ResilientDnsHttpClient] Attempt ${attempt + 1}/$attempts failed for ${request.url.host}: $e',
        );
        await Future<void>.delayed(retryDelay * (attempt + 1));
      }
    }
    throw StateError('Unreachable');
  }

  @override
  void close() {
    _inner.close();
  }
}

class AuthLoopbackResult {
  final String? code;
  final String? callbackUrl;
  final String? accessToken;
  final String? refreshToken;
  final String? error;

  const AuthLoopbackResult({
    this.code,
    this.callbackUrl,
    this.accessToken,
    this.refreshToken,
    this.error,
  });
}

class AuthLoopbackServer {
  HttpServer? _server4;
  HttpServer? _server6;
  Completer<AuthLoopbackResult?>? _completer;
  int? _boundPort;

  int? get boundPort => _boundPort;

  /// Binds IPv4 (and optionally IPv6) loopback BEFORE launching the browser
  /// so the callback port is guaranteed listening when Google/Supabase redirects.
  Future<int?> bind({int startPort = 54321, int maxPort = 54325}) async {
    await stop();
    _completer = Completer<AuthLoopbackResult?>();

    for (int port = startPort; port <= maxPort; port++) {
      try {
        _server4 = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
        _boundPort = port;
        _attachListener(_server4!, port);

        // Best-effort IPv6 loopback on same port so localhost resolves cleanly
        try {
          _server6 = await HttpServer.bind(InternetAddress.loopbackIPv6, port);
          _attachListener(_server6!, port);
        } catch (_) {
          _server6 = null;
        }

        debugPrint('[AuthLoopbackServer] Bound http://127.0.0.1:$port');
        return port;
      } catch (e) {
        debugPrint('[AuthLoopbackServer] Port $port busy ($e)');
        await stop();
        _completer = Completer<AuthLoopbackResult?>();
      }
    }
    return null;
  }

  void _completeOnce(AuthLoopbackResult? result) {
    if (_completer != null && !_completer!.isCompleted) {
      _completer!.complete(result);
    }
  }

  void _attachListener(HttpServer server, int port) {
    server.listen((HttpRequest request) async {
      try {
        if (request.method == 'OPTIONS') {
          request.response
            ..statusCode = HttpStatus.noContent
            ..headers.set('Access-Control-Allow-Origin', '*')
            ..headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
            ..headers.set('Access-Control-Allow-Headers', 'Content-Type, Authorization');
          await request.response.close();
          return;
        }

        final path = request.uri.path;
        final qp = request.uri.queryParameters;
        debugPrint('[AuthLoopbackServer] ${request.method} $path');

        if (path == '/auth/callback') {
          final directError = qp['error_description'] ?? qp['error'];
          final directCode = qp['code'];
          final directAccess = qp['access_token'];
          final directRefresh = qp['refresh_token'];

          if (directError != null && directError.isNotEmpty) {
            request.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.html
              ..write(_buildStatusHtml(
                success: false,
                title: 'Sign-In Failed',
                message: directError,
              ));
            await request.response.close();
            _completeOnce(AuthLoopbackResult(error: directError));
            return;
          }

          if (directCode != null && directCode.isNotEmpty) {
            request.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.html
              ..write(_buildStatusHtml(
                success: true,
                title: 'Signed In Successfully',
                message: 'Returning you to My Music...',
                autoReturnDeepLink: true,
              ));
            await request.response.close();
            _completeOnce(AuthLoopbackResult(
              code: directCode,
              callbackUrl: 'http://127.0.0.1:$port${request.uri}',
            ));
            return;
          }

          if (directAccess != null && directAccess.isNotEmpty) {
            request.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.html
              ..write(_buildStatusHtml(
                success: true,
                title: 'Signed In Successfully',
                message: 'Returning you to My Music...',
                autoReturnDeepLink: true,
              ));
            await request.response.close();
            _completeOnce(AuthLoopbackResult(
              accessToken: directAccess,
              refreshToken: directRefresh ?? '',
            ));
            return;
          }

          // Implicit flow puts tokens in URL #hash fragment which browsers do not send to server.
          // Serve JS bridge to extract hash/query and relay to /token.
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write(_buildHashBridgeHtml());
          await request.response.close();
        } else if (path == '/token') {
          String access = qp['access_token'] ?? '';
          String refresh = qp['refresh_token'] ?? '';
          String code = qp['code'] ?? '';
          String error = qp['error'] ?? '';

          if (request.method == 'POST') {
            final body = await utf8.decoder.bind(request).join();
            try {
              final data = jsonDecode(body) as Map<String, dynamic>;
              access = data['access_token']?.toString() ?? access;
              refresh = data['refresh_token']?.toString() ?? refresh;
              code = data['code']?.toString() ?? code;
              error = data['error']?.toString() ?? error;
            } catch (_) {}
          }

          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..headers.set('Access-Control-Allow-Origin', '*')
            ..write(jsonEncode({'ok': error.isEmpty}));
          await request.response.close();

          if (error.isNotEmpty) {
            _completeOnce(AuthLoopbackResult(error: error));
          } else if (code.isNotEmpty) {
            _completeOnce(AuthLoopbackResult(
              code: code,
              callbackUrl: 'http://127.0.0.1:$port/auth/callback?code=${Uri.encodeComponent(code)}',
            ));
          } else if (access.isNotEmpty) {
            _completeOnce(AuthLoopbackResult(
              accessToken: access,
              refreshToken: refresh,
            ));
          } else {
            _completeOnce(const AuthLoopbackResult(error: 'No credentials received.'));
          }
        } else {
          request.response
            ..statusCode = HttpStatus.notFound
            ..write('Not Found');
          await request.response.close();
        }
      } catch (e) {
        debugPrint('[AuthLoopbackServer] Request error: $e');
      }
    });
  }

  Future<AuthLoopbackResult?> waitForResult({
    Duration timeout = const Duration(minutes: 3),
  }) async {
    if (_completer == null) return null;
    try {
      return await _completer!.future.timeout(timeout, onTimeout: () {
        return const AuthLoopbackResult(error: 'Google sign-in timed out. Please try again.');
      });
    } finally {
      await stop();
    }
  }

  void cancel() {
    _completeOnce(const AuthLoopbackResult(error: 'Sign-in cancelled.'));
  }

  Future<void> stop() async {
    try {
      await _server4?.close(force: true);
    } catch (_) {}
    try {
      await _server6?.close(force: true);
    } catch (_) {}
    _server4 = null;
    _server6 = null;
    _boundPort = null;
  }

  String _buildStatusHtml({
    required bool success,
    required String title,
    required String message,
    bool autoReturnDeepLink = false,
  }) {
    final safeTitle = const HtmlEscape().convert(title);
    final safeMsg = const HtmlEscape().convert(message);
    return '''<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>My Music - Sign In</title>
  <style>
    body {
      background: #07090e; color: #eef2f8;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      display: flex; align-items: center; justify-content: center;
      min-height: 100vh; margin: 0; padding: 20px; text-align: center;
    }
    .card {
      background: #101420; border: 1px solid rgba(255,255,255,0.12);
      border-radius: 20px; padding: 32px 24px; max-width: 340px; width: 90%;
      box-shadow: 0 20px 50px rgba(0,0,0,0.6);
    }
    h2 { margin: 0 0 10px; font-size: 20px; font-weight: 700; color: ${success ? '#34d399' : '#f87171'}; }
    p { margin: 0; color: #95a0b5; font-size: 13.5px; line-height: 1.5; }
    .btn {
      display: inline-block; margin-top: 20px; padding: 12px 24px;
      background: #8b5cf6; color: #fff; font-weight: 700;
      border-radius: 999px; text-decoration: none; font-size: 14px;
    }
  </style>
</head>
<body>
  <div class="card">
    <h2>${success ? '✓ ' : '⚠ '}$safeTitle</h2>
    <p>$safeMsg</p>
    ${success ? '<a class="btn" href="mymusic://auth-callback?done=1">Return to My Music</a>' : ''}
  </div>
  ${autoReturnDeepLink ? '<script>setTimeout(function(){ window.location.href = "mymusic://auth-callback?done=1"; }, 180);</script>' : ''}
</body>
</html>''';
  }

  String _buildHashBridgeHtml() {
    return '''<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Signing in to My Music</title>
  <style>
    body {
      background: #07090e; color: #eef2f8;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      display: flex; align-items: center; justify-content: center;
      min-height: 100vh; margin: 0; padding: 20px; text-align: center;
    }
    .card {
      background: #101420; border: 1px solid rgba(255,255,255,0.12);
      border-radius: 20px; padding: 32px 24px; max-width: 340px; width: 90%;
      box-shadow: 0 20px 50px rgba(0,0,0,0.6);
    }
    .spinner {
      width: 38px; height: 38px; border: 3px solid rgba(255,255,255,0.12);
      border-top: 3px solid #8b5cf6; border-radius: 50%;
      animation: spin 0.8s linear infinite; margin: 0 auto 18px;
    }
    @keyframes spin { 0% { transform: rotate(0deg); } 100% { transform: rotate(360deg); } }
    h2 { margin: 0 0 8px; font-size: 19px; font-weight: 700; }
    p { margin: 0; color: #95a0b5; font-size: 13px; line-height: 1.5; }
    .btn {
      display: inline-block; margin-top: 20px; padding: 12px 24px;
      background: #8b5cf6; color: #fff; font-weight: 700;
      border-radius: 999px; text-decoration: none; font-size: 14px;
    }
  </style>
</head>
<body>
  <div class="card" id="content">
    <div class="spinner"></div>
    <h2>Completing Sign-In...</h2>
    <p>Connecting your Google account to My Music.</p>
  </div>
  <script>
    (async function() {
      try {
        const params = new URLSearchParams(window.location.search);
        if (window.location.hash && window.location.hash.length > 1) {
          const hp = new URLSearchParams(window.location.hash.substring(1));
          for (const [k, v] of hp.entries()) params.set(k, v);
        }
        const err = params.get('error_description') || params.get('error');
        const code = params.get('code');
        const access = params.get('access_token');
        const refresh = params.get('refresh_token') || '';
        if (err) {
          await fetch('/token', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ error: err })
          });
          document.getElementById('content').innerHTML = '<h2 style="color:#f87171">Sign-In Failed</h2><p>' + err + '</p>';
          return;
        }
        if (code || access) {
          await fetch('/token', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ code: code, access_token: access, refresh_token: refresh })
          });
          document.getElementById('content').innerHTML =
            '<h2 style="color:#34d399">✓ Signed In Successfully</h2><p>Returning you to My Music...</p><a class="btn" href="mymusic://auth-callback?done=1">Open My Music</a>';
          setTimeout(function() { window.location.href = 'mymusic://auth-callback?done=1'; }, 180);
          return;
        }
        await fetch('/token', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ error: 'No access token or authorization code returned.' })
        });
        document.getElementById('content').innerHTML = '<h2 style="color:#f87171">Sign-In Incomplete</h2><p>No token was returned from Google.</p>';
      } catch (e) {
        document.getElementById('content').innerHTML = '<h2 style="color:#f87171">Connection Error</h2><p>' + (e && e.message || e) + '</p>';
      }
    })();
  </script>
</body>
</html>''';
  }
}

class AuthSyncService extends ChangeNotifier {
  static final AuthSyncService _instance = AuthSyncService._internal();
  factory AuthSyncService() => _instance;
  AuthSyncService._internal();

  static const String supabaseUrl = 'https://sjvnqqacnbnqdljuhpsh.supabase.co';
  static const String supabaseAnonKey =
      'sb_publishable_Xt2LF3sA6V-kn6Rmx9Criw_iCkkkdhK';

  bool _initialized = false;
  Future<void>? _initFuture;
  bool get isInitialized => _initialized;

  CloudSyncStatus _syncStatus = CloudSyncStatus.idle;
  DateTime? _lastSyncedAt;
  String? _syncError;
  bool _isSyncing = false;
  bool _googleInProgress = false;
  Timer? _pushTimer;
  Timer? _periodicSyncTimer;
  VoidCallback? onLibrarySynced;

  CloudSyncStatus get syncStatus => _syncStatus;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get syncError => _syncError;
  bool get googleInProgress => _googleInProgress;

  final AuthLoopbackServer _loopback = AuthLoopbackServer();
  final ResilientDnsHttpClient _httpClient = ResilientDnsHttpClient();
  StreamSubscription<AuthState>? _authSub;

  /// Converts low-level network/auth exceptions into actionable messages for the UI.
  static String formatAuthError(Object error) {
    if (error is AuthException) {
      return error.message;
    }
    final raw = error.toString();
    final lower = raw.toLowerCase();
    if (lower.contains('failed host lookup') ||
        lower.contains('no address associated with hostname') ||
        lower.contains('errno = 7')) {
      return 'Unable to reach the cloud server (DNS lookup failed). Check your internet connection or pause your VPN / Private DNS, then try again.';
    }
    if (error is TimeoutException || lower.contains('timed out')) {
      return 'Cloud server timed out. Check your internet connection and try again.';
    }
    if (ResilientDnsHttpClient.isNetworkError(error)) {
      return 'Unable to connect to the cloud server. Check your internet connection and try again.';
    }
    return raw
        .replaceFirst(RegExp(r'^Exception:\s*'), '')
        .replaceFirst(RegExp(r'^AuthException\(message:\s*'), '')
        .replaceFirst(RegExp(r',\s*statusCode:.*\)$'), '');
  }

  Future<void> init() {
    if (_initialized) return Future.value();
    return _initFuture ??= _doInit();
  }

  Future<void> _doInit() async {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        anonKey: supabaseAnonKey,
        httpClient: _httpClient,
      );
      _initialized = true;
      notifyListeners();

      _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        debugPrint('[AuthSyncService] Auth state changed: ${data.event}');
        notifyListeners();
        if (data.event == AuthChangeEvent.signedIn) {
          syncNow();
        }
      });

      if (isSignedIn) {
        Future.delayed(const Duration(milliseconds: 800), () {
          syncNow();
        });
      }
    } catch (e) {
      debugPrint('[AuthSyncService] Supabase init warning: $e');
      _initFuture = null;
    }
  }

  SupabaseClient get client => Supabase.instance.client;

  User? get currentUser {
    if (!_initialized) return null;
    try {
      return client.auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  Session? get currentSession {
    if (!_initialized) return null;
    try {
      return client.auth.currentSession;
    } catch (_) {
      return null;
    }
  }

  bool get isSignedIn => currentUser != null;

  String? get userEmail => currentUser?.email;

  String get avatarUrl {
    final meta = currentUser?.userMetadata;
    final url = meta?['avatar_url'] ?? meta?['picture'];
    return url is String ? url : '';
  }

  String get displayName {
    final meta = currentUser?.userMetadata;
    if (meta != null && meta['full_name'] is String && (meta['full_name'] as String).isNotEmpty) {
      return meta['full_name'] as String;
    }
    if (meta != null && meta['name'] is String && (meta['name'] as String).isNotEmpty) {
      return meta['name'] as String;
    }
    if (userEmail != null && userEmail!.contains('@')) {
      return userEmail!.split('@')[0];
    }
    return 'Guest';
  }

  void cancelGoogleSignIn() {
    _loopback.cancel();
    _googleInProgress = false;
    notifyListeners();
  }

  static ({String verifier, String challenge}) generatePkcePair() {
    final rng = math.Random.secure();
    final raw = List<int>.generate(48, (_) => rng.nextInt(256));
    final verifier = base64UrlEncode(raw).replaceAll('=', '');
    return (
      verifier: verifier,
      challenge: pkceChallengeForVerifier(verifier),
    );
  }

  /// Computes RFC 7636 S256 challenge (`BASE64URL-ENCODE(SHA256(ASCII(verifier)))` without `=`).
  @visibleForTesting
  static String pkceChallengeForVerifier(String verifier) {
    final digest = _sha256Bytes(ascii.encode(verifier));
    return base64UrlEncode(digest).replaceAll('=', '');
  }

  static List<int> _sha256Bytes(List<int> input) {
    const k = <int>[
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
      0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
      0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
      0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
      0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
      0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ];
    final h = <int>[
      0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
      0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ];
    int rotr(int x, int n) => ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);

    final bitLen = input.length * 8;
    final padded = List<int>.from(input)..add(0x80);
    while ((padded.length % 64) != 56) {
      padded.add(0);
    }
    for (int s = 56; s >= 0; s -= 8) {
      padded.add((bitLen >> s) & 0xff);
    }

    final w = List<int>.filled(64, 0);
    for (int offset = 0; offset < padded.length; offset += 64) {
      for (int i = 0; i < 16; i++) {
        final j = offset + i * 4;
        w[i] = ((padded[j] & 0xff) << 24) |
            ((padded[j + 1] & 0xff) << 16) |
            ((padded[j + 2] & 0xff) << 8) |
            (padded[j + 3] & 0xff);
      }
      for (int i = 16; i < 64; i++) {
        final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      int a = h[0], b = h[1], c = h[2], d = h[3];
      int e = h[4], f = h[5], g = h[6], hh = h[7];
      for (int i = 0; i < 64; i++) {
        final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        final ch = (e & f) ^ ((~e) & g);
        final temp1 = (hh + s1 + ch + k[i] + w[i]) & 0xffffffff;
        final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;
        hh = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }
      h[0] = (h[0] + a) & 0xffffffff;
      h[1] = (h[1] + b) & 0xffffffff;
      h[2] = (h[2] + c) & 0xffffffff;
      h[3] = (h[3] + d) & 0xffffffff;
      h[4] = (h[4] + e) & 0xffffffff;
      h[5] = (h[5] + f) & 0xffffffff;
      h[6] = (h[6] + g) & 0xffffffff;
      h[7] = (h[7] + hh) & 0xffffffff;
    }

    final out = <int>[];
    for (final word in h) {
      out.add((word >> 24) & 0xff);
      out.add((word >> 16) & 0xff);
      out.add((word >> 8) & 0xff);
      out.add(word & 0xff);
    }
    return out;
  }

  /// Signs in with Google via loopback server + Chrome Custom Tabs (with external browser fallback).
  /// Returns null on success, or an error message on failure/cancellation.
  Future<String?> signInWithGoogle() async {
    if (!_initialized) {
      await init();
      if (!_initialized) return 'Cloud auth could not initialize.';
    }

    _googleInProgress = true;
    notifyListeners();

    StreamSubscription<AuthState>? liveAuthSub;
    try {
      final port = await _loopback.bind(startPort: 54321, maxPort: 54325);
      if (port == null) {
        return 'Could not start local sign-in listener (ports 54321–54325 busy).';
      }

      final redirectUrl = 'http://127.0.0.1:$port/auth/callback';

      // Use an explicit in-memory PKCE verifier/challenge pair so SharedPreferences
      // initialization races, deep-link redirects, or rapid retries can never lose
      // code_verifier and trigger HTTP 400 on /auth/v1/token?grant_type=pkce.
      final pkce = generatePkcePair();
      final authUri = Uri.parse('$supabaseUrl/auth/v1/authorize').replace(
        queryParameters: {
          'provider': 'google',
          'redirect_to': redirectUrl,
          'flow_type': 'pkce',
          'code_challenge': pkce.challenge,
          'code_challenge_method': 's256',
        },
      );

      // Also listen in case deep link signs the user in directly
      final authSignal = Completer<bool>();
      liveAuthSub = client.auth.onAuthStateChange.listen((data) {
        if (data.event == AuthChangeEvent.signedIn &&
            data.session != null &&
            !authSignal.isCompleted) {
          authSignal.complete(true);
        }
      });

      bool launched = false;
      try {
        launched = await launchUrl(authUri, mode: LaunchMode.inAppBrowserView);
      } catch (e) {
        debugPrint('[AuthSyncService] Custom Tabs launch failed ($e), trying external browser...');
      }
      if (!launched) {
        try {
          launched = await launchUrl(authUri, mode: LaunchMode.externalApplication);
        } catch (e) {
          debugPrint('[AuthSyncService] External browser launch failed: $e');
        }
      }
      if (!launched) {
        await _loopback.stop();
        return 'Could not open browser for Google sign-in.';
      }

      final result = await Future.any<AuthLoopbackResult?>([
        _loopback.waitForResult(),
        authSignal.future.then((_) => null),
      ]);

      try {
        await closeInAppWebView();
      } catch (_) {}

      // If signed in via deep link listener directly
      if (isSignedIn) {
        await syncNow();
        notifyListeners();
        return null;
      }

      if (result == null) {
        return 'Sign-in did not complete.';
      }
      if (result.error != null && result.error!.isNotEmpty) {
        return result.error;
      }

      // Path A: PKCE authorization code exchange with matched code_verifier
      if (result.code != null && result.code!.isNotEmpty) {
        final tokenResp = await _httpClient.post(
          Uri.parse('$supabaseUrl/auth/v1/token?grant_type=pkce'),
          headers: {
            'apikey': supabaseAnonKey,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'auth_code': result.code,
            'code_verifier': pkce.verifier,
          }),
        );
        if (tokenResp.statusCode >= 200 && tokenResp.statusCode < 300) {
          final data = jsonDecode(tokenResp.body) as Map<String, dynamic>;
          final refresh = data['refresh_token']?.toString() ?? '';
          final access = data['access_token']?.toString() ?? '';
          if (refresh.isNotEmpty) {
            await client.auth.setSession(
              refresh,
              accessToken: access.isNotEmpty ? access : null,
            );
          } else {
            return 'Google sign-in returned an incomplete session. Please try again.';
          }
        } else {
          String detail = '';
          try {
            final errBody = jsonDecode(tokenResp.body);
            if (errBody is Map) {
              detail = (errBody['error_description'] ??
                      errBody['msg'] ??
                      errBody['message'] ??
                      '')
                  .toString()
                  .trim();
            }
          } catch (_) {}
          return detail.isNotEmpty
              ? 'Google sign-in failed (${tokenResp.statusCode}): $detail'
              : 'Google code exchange failed (${tokenResp.statusCode}).';
        }
      } else if (result.accessToken != null && result.accessToken!.isNotEmpty) {
        // Path B: Implicit tokens — note gotrue.setSession expects refreshToken FIRST!
        final refresh = result.refreshToken ?? '';
        final access = result.accessToken!;
        if (refresh.isNotEmpty) {
          await client.auth.setSession(refresh, accessToken: access);
        } else {
          return 'Google sign-in returned no refresh token. Please try again.';
        }
      }

      if (!isSignedIn) {
        return 'Could not establish session after Google sign-in.';
      }

      await syncNow();
      notifyListeners();
      return null;
    } catch (e) {
      debugPrint('[AuthSyncService] Google sign-in error: $e');
      return formatAuthError(e);
    } finally {
      await liveAuthSub?.cancel();
      await _loopback.stop();
      _googleInProgress = false;
      notifyListeners();
    }
  }

  Future<String?> signInWithPassword(String email, String password) async {
    try {
      final res = await client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      notifyListeners();
      if (res.user != null) {
        await syncNow();
        return null;
      }
      return 'Sign in failed';
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return formatAuthError(e);
    }
  }

  Future<String?> signUpWithPassword(
    String email,
    String password, {
    String? name,
  }) async {
    try {
      final cleanName = (name ?? '').trim();
      final res = await client.auth.signUp(
        email: email.trim(),
        password: password,
        data: cleanName.isNotEmpty ? {'name': cleanName, 'full_name': cleanName} : null,
      );
      notifyListeners();
      if (res.session != null && res.user != null) {
        await syncNow();
        return null;
      }
      if (res.user != null) {
        return 'CONFIRM_EMAIL';
      }
      return 'Sign up failed';
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return formatAuthError(e);
    }
  }

  Future<String?> resetPassword(String email) async {
    try {
      await client.auth.resetPasswordForEmail(email.trim());
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return formatAuthError(e);
    }
  }

  Future<String?> updateProfile({required String name}) async {
    if (!isSignedIn) return 'Not signed in.';
    try {
      final clean = name.trim();
      await client.auth.updateUser(
        UserAttributes(data: {'name': clean, 'full_name': clean}),
      );
      notifyListeners();
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return formatAuthError(e);
    }
  }

  Future<String?> updatePassword(String newPassword) async {
    if (!isSignedIn) return 'Not signed in.';
    if (newPassword.trim().length < 6) {
      return 'Password must be at least 6 characters.';
    }
    try {
      await client.auth.updateUser(UserAttributes(password: newPassword.trim()));
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return formatAuthError(e);
    }
  }

  Future<void> signOut() async {
    try {
      await client.auth.signOut();
    } catch (e) {
      debugPrint('[AuthSyncService] Sign out error: $e');
    }
    _syncStatus = CloudSyncStatus.idle;
    _syncError = null;
    notifyListeners();
  }

  Future<String?> _getFreshAccessToken() async {
    if (!isSignedIn) return null;
    try {
      var session = client.auth.currentSession;
      if (session == null) return null;
      if (session.isExpired) {
        final refreshed = await client.auth.refreshSession();
        session = refreshed.session;
      }
      return session?.accessToken;
    } catch (e) {
      debugPrint('[AuthSyncService] token refresh error: $e');
      return client.auth.currentSession?.accessToken;
    }
  }

  void startPeriodicSync({Duration interval = const Duration(seconds: 45)}) {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = Timer.periodic(interval, (_) {
      if (isSignedIn && !_isSyncing) {
        unawaited(syncNowIfDue(minInterval: const Duration(seconds: 25)));
      }
    });
  }

  void stopPeriodicSync() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = null;
  }

  Future<bool> syncNowIfDue({Duration minInterval = const Duration(seconds: 4)}) async {
    if (!isSignedIn || _isSyncing) return false;
    if (_lastSyncedAt != null && DateTime.now().difference(_lastSyncedAt!) < minInterval) {
      return false;
    }
    return syncNow();
  }

  void scheduleAutoPush() {
    if (!isSignedIn) return;
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(milliseconds: 900), () {
      forcePush();
    });
  }

  /// Bi-directional library merge & sync with Supabase `user_libraries` table (matches desktop auth-sync.js).
  Future<bool> syncNow() async {
    if (!isSignedIn || _isSyncing) return false;
    final userId = currentUser?.id;
    if (userId == null) return false;

    _isSyncing = true;
    _syncStatus = CloudSyncStatus.syncing;
    _syncError = null;
    notifyListeners();

    try {
      final token = await _getFreshAccessToken();
      if (token == null) throw Exception('Session expired. Please sign in again.');

      final pullResp = await _httpClient
          .get(
            Uri.parse(
              '$supabaseUrl/rest/v1/user_libraries?user_id=eq.${Uri.encodeComponent(userId)}&select=*',
            ),
            headers: {
              'apikey': supabaseAnonKey,
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (pullResp.statusCode < 200 || pullResp.statusCode >= 300) {
        throw Exception('Cloud read failed: HTTP ${pullResp.statusCode}');
      }

      final rows = jsonDecode(pullResp.body);
      final remote = (rows is List && rows.isNotEmpty && rows.first is Map)
          ? Map<String, dynamic>.from(rows.first as Map)
          : <String, dynamic>{};

      final storage = StorageService();
      final local = storage.exportAllForSync();
      final merged = _mergeLibraries(local, remote);

      await storage.applySyncedData(merged);
      onLibrarySynced?.call();

      final pushResp = await _httpClient
          .post(
            Uri.parse('$supabaseUrl/rest/v1/user_libraries'),
            headers: {
              'apikey': supabaseAnonKey,
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Prefer': 'resolution=merge-duplicates',
            },
            body: jsonEncode({
              'user_id': userId,
              'favorites': merged['favorites'],
              'playlists': merged['playlists'],
              'settings': merged['settings'],
              'play_stats': merged['playStats'],
              'lyrics_offsets': merged['lyricsOffsets'],
              'client_version': '1.5.0-beta.1-android',
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 12));

      if (pushResp.statusCode < 200 || pushResp.statusCode >= 300) {
        throw Exception('Cloud write failed: HTTP ${pushResp.statusCode}');
      }

      _syncStatus = CloudSyncStatus.synced;
      _lastSyncedAt = DateTime.now();
      _isSyncing = false;
      notifyListeners();
      return true;
    } catch (e) {
      final offline = ResilientDnsHttpClient.isNetworkError(e);
      _syncStatus = offline ? CloudSyncStatus.offline : CloudSyncStatus.error;
      _syncError = formatAuthError(e);
      _isSyncing = false;
      notifyListeners();
      debugPrint('[AuthSyncService] syncNow error: $e');
      return false;
    }
  }

  Future<String?> forcePush() async {
    if (!isSignedIn) return 'Not signed in.';
    final userId = currentUser?.id;
    if (userId == null) return 'Not signed in.';

    _syncStatus = CloudSyncStatus.syncing;
    notifyListeners();
    try {
      final token = await _getFreshAccessToken();
      if (token == null) return 'Session expired. Please sign in again.';
      final local = StorageService().exportAllForSync();
      final res = await _httpClient
          .post(
            Uri.parse('$supabaseUrl/rest/v1/user_libraries'),
            headers: {
              'apikey': supabaseAnonKey,
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Prefer': 'resolution=merge-duplicates',
            },
            body: jsonEncode({
              'user_id': userId,
              'favorites': local['favorites'],
              'playlists': local['playlists'],
              'settings': local['settings'],
              'play_stats': local['playStats'],
              'lyrics_offsets': local['lyricsOffsets'],
              'client_version': '1.5.0-beta.1-android',
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _syncStatus = CloudSyncStatus.error;
        _syncError = 'HTTP ${res.statusCode}';
        notifyListeners();
        return 'Cloud push failed (HTTP ${res.statusCode})';
      }
      _syncStatus = CloudSyncStatus.synced;
      _lastSyncedAt = DateTime.now();
      notifyListeners();
      return null;
    } catch (e) {
      _syncStatus = ResilientDnsHttpClient.isNetworkError(e)
          ? CloudSyncStatus.offline
          : CloudSyncStatus.error;
      _syncError = formatAuthError(e);
      notifyListeners();
      return _syncError;
    }
  }

  Future<String?> forcePull() async {
    if (!isSignedIn) return 'Not signed in.';
    final userId = currentUser?.id;
    if (userId == null) return 'Not signed in.';

    _syncStatus = CloudSyncStatus.syncing;
    notifyListeners();
    try {
      final token = await _getFreshAccessToken();
      if (token == null) return 'Session expired. Please sign in again.';
      final res = await _httpClient
          .get(
            Uri.parse(
              '$supabaseUrl/rest/v1/user_libraries?user_id=eq.${Uri.encodeComponent(userId)}&select=*',
            ),
            headers: {
              'apikey': supabaseAnonKey,
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _syncStatus = CloudSyncStatus.error;
        notifyListeners();
        return 'Cloud pull failed (HTTP ${res.statusCode})';
      }
      final rows = jsonDecode(res.body);
      if (rows is List && rows.isNotEmpty && rows.first is Map) {
        final remote = Map<String, dynamic>.from(rows.first as Map);
        await StorageService().applySyncedData({
          'favorites': remote['favorites'] ?? [],
          'playlists': remote['playlists'] ?? [],
          'settings': remote['settings'] ?? {},
          'playStats': remote['play_stats'] ?? remote['playStats'] ?? {},
          'lyricsOffsets': remote['lyrics_offsets'] ?? remote['lyricsOffsets'] ?? {},
        });
        onLibrarySynced?.call();
      }
      _syncStatus = CloudSyncStatus.synced;
      _lastSyncedAt = DateTime.now();
      notifyListeners();
      return null;
    } catch (e) {
      _syncStatus = ResilientDnsHttpClient.isNetworkError(e)
          ? CloudSyncStatus.offline
          : CloudSyncStatus.error;
      _syncError = formatAuthError(e);
      notifyListeners();
      return _syncError;
    }
  }

  Future<String?> deleteCloudData() async {
    if (!isSignedIn) return 'Not signed in.';
    final userId = currentUser?.id;
    if (userId == null) return 'Not signed in.';
    try {
      final token = await _getFreshAccessToken();
      if (token == null) return 'Session expired.';
      final res = await _httpClient
          .delete(
            Uri.parse(
              '$supabaseUrl/rest/v1/user_libraries?user_id=eq.${Uri.encodeComponent(userId)}',
            ),
            headers: {
              'apikey': supabaseAnonKey,
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return 'Failed to clear cloud data (HTTP ${res.statusCode})';
      }
      _syncStatus = CloudSyncStatus.idle;
      notifyListeners();
      return null;
    } catch (e) {
      return formatAuthError(e);
    }
  }

  Future<String?> deleteAccount() async {
    final err = await deleteCloudData();
    await signOut();
    return err;
  }

  Map<String, dynamic> _mergeLibraries(
    Map<String, dynamic> local,
    Map<String, dynamic> remote,
  ) {
    // 1. Favorites union
    final seenFavs = <String>{};
    final mergedFavs = <dynamic>[];
    for (final item in [...(local['favorites'] as List? ?? []), ...(remote['favorites'] as List? ?? [])]) {
      if (item is Map && item['id'] is String && (item['id'] as String).isNotEmpty) {
        if (seenFavs.add(item['id'] as String)) {
          mergedFavs.add(item);
        }
      }
    }

    // 2. Playlists merge by id
    final plMap = <String, Map<String, dynamic>>{};
    for (final pl in (local['playlists'] as List? ?? [])) {
      if (pl is Map && pl['id'] is String) {
        plMap[pl['id'] as String] = Map<String, dynamic>.from(pl)
          ..['tracks'] = List<dynamic>.from(pl['tracks'] as List? ?? []);
      }
    }
    for (final rPl in (remote['playlists'] as List? ?? [])) {
      if (rPl is! Map || rPl['id'] is! String) continue;
      final id = rPl['id'] as String;
      if (!plMap.containsKey(id)) {
        plMap[id] = Map<String, dynamic>.from(rPl)
          ..['tracks'] = List<dynamic>.from(rPl['tracks'] as List? ?? []);
      } else {
        final existing = plMap[id]!;
        final tracks = existing['tracks'] as List<dynamic>;
        final seenIds = tracks
            .whereType<Map>()
            .map((t) => t['id']?.toString() ?? '')
            .toSet();
        for (final rt in (rPl['tracks'] as List? ?? [])) {
          if (rt is Map && rt['id'] is String && seenIds.add(rt['id'] as String)) {
            tracks.add(rt);
          }
        }
      }
    }

    // 3. Settings merge
    final localSettings = Map<String, dynamic>.from(local['settings'] as Map? ?? {});
    final remoteSettings = Map<String, dynamic>.from(remote['settings'] as Map? ?? {});
    final mergedSettings = Map<String, dynamic>.from(localSettings);
    for (final k in const [
      'eq',
      'eqPreset',
      'accentHue',
      'wallpaper',
      'wallpaperDim',
      'automix',
      'automixMode',
      'automixDuration',
      'crossfadeDuration',
      'viz',
      'fsViz',
      'lyricsStyle',
      'dynamicLyricsConfig',
      'discordPresence',
      'discordShowTimestamps',
      'discordShowWhenPaused',
      'discordShowButtons',
    ]) {
      if (remoteSettings.containsKey(k) && remoteSettings[k] != null) {
        mergedSettings[k] = remoteSettings[k];
      }
    }
    final localDiscordId = (localSettings['discordAppId'] ?? '').toString().trim();
    final remoteDiscordId = (remoteSettings['discordAppId'] ?? '').toString().trim();
    mergedSettings['discordAppId'] = localDiscordId.isNotEmpty ? localDiscordId : remoteDiscordId;

    // Union cloud-saved / downloaded tracks across Desktop & Mobile (most recent remote-first order, capped at 250)
    final seenSaved = <String>{};
    final mergedSaved = <dynamic>[];
    for (final item in [
      ...(remoteSettings['cloudSavedTracks'] as List? ?? []),
      ...(localSettings['cloudSavedTracks'] as List? ?? []),
    ]) {
      if (item is Map && item['id'] is String && (item['id'] as String).isNotEmpty) {
        if (seenSaved.add(item['id'] as String)) {
          mergedSaved.add(item);
          if (mergedSaved.length >= 250) break;
        }
      }
    }
    mergedSettings['cloudSavedTracks'] = mergedSaved;

    // 4. PlayStats merge
    final localStats = Map<String, dynamic>.from(local['playStats'] as Map? ?? {});
    final remoteStats = Map<String, dynamic>.from(
      (remote['play_stats'] ?? remote['playStats']) as Map? ?? {},
    );
    final mergedStats = {
      'totalPlays': ((localStats['totalPlays'] as num?)?.toInt() ?? 0) >
              ((remoteStats['totalPlays'] as num?)?.toInt() ?? 0)
          ? (localStats['totalPlays'] as num?)?.toInt() ?? 0
          : (remoteStats['totalPlays'] as num?)?.toInt() ?? 0,
      'totalSeconds': ((localStats['totalSeconds'] as num?)?.toInt() ?? 0) >
              ((remoteStats['totalSeconds'] as num?)?.toInt() ?? 0)
          ? (localStats['totalSeconds'] as num?)?.toInt() ?? 0
          : (remoteStats['totalSeconds'] as num?)?.toInt() ?? 0,
      'tracks': {
        ...Map<String, dynamic>.from(remoteStats['tracks'] as Map? ?? {}),
        ...Map<String, dynamic>.from(localStats['tracks'] as Map? ?? {}),
      },
      'artists': {
        ...Map<String, dynamic>.from(remoteStats['artists'] as Map? ?? {}),
        ...Map<String, dynamic>.from(localStats['artists'] as Map? ?? {}),
      },
    };

    // 5. LyricsOffsets merge
    final mergedOffsets = {
      ...Map<String, dynamic>.from(
        (remote['lyrics_offsets'] ?? remote['lyricsOffsets']) as Map? ?? {},
      ),
      ...Map<String, dynamic>.from(local['lyricsOffsets'] as Map? ?? {}),
    };

    return {
      'favorites': mergedFavs,
      'playlists': plMap.values.toList(),
      'settings': mergedSettings,
      'playStats': mergedStats,
      'lyricsOffsets': mergedOffsets,
    };
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    _authSub?.cancel();
    _loopback.stop();
    _httpClient.close();
    super.dispose();
  }
}
