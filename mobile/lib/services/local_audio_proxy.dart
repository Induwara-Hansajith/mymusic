import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'network_quality_service.dart';

/// Localhost IPv4 HTTP proxy for Android/Flutter ExoPlayer playback.
/// Solves two stream failure modes on real devices and emulators:
/// 1. IPv4-bound googlevideo URLs (`ip=<v4>`) failing with HTTP 403 when Java/ExoPlayer resolves via IPv6.
/// 2. Adaptive `mp4Audio` (`itag=140`) streams that reject open un-ranged GETs and require 512KB byte-range slices.
class LocalAudioProxy {
  static final LocalAudioProxy _instance = LocalAudioProxy._internal();
  factory LocalAudioProxy() => _instance;
  LocalAudioProxy._internal() {
    _client.connectionTimeout = const Duration(seconds: 6);
    _client.connectionFactory = _connectPreferringIpv4;
  }

  static const int _chunkSize = 512 * 1024;
  static const String _androidYtUa =
      'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip';
  static const String _safariYtUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  HttpServer? _server;
  int _port = 0;
  final HttpClient _client = HttpClient();
  final Map<String, _ProxyTarget> _targets = {};
  final Random _rng = Random();

  static Future<ConnectionTask<Socket>> _connectPreferringIpv4(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    final port = uri.port;
    final targetHost = (proxyHost != null && proxyHost.isNotEmpty) ? proxyHost : uri.host;
    final targetPort = (proxyHost != null && proxyHost.isNotEmpty) ? (proxyPort ?? port) : port;

    InternetAddress? ipv4;
    if (InternetAddress.tryParse(targetHost) == null && targetHost != 'localhost') {
      try {
        final addrs = await InternetAddress.lookup(
          targetHost,
          type: InternetAddressType.IPv4,
        ).timeout(const Duration(seconds: 3));
        if (addrs.isNotEmpty) ipv4 = addrs.first;
      } catch (_) {}
    }

    if (uri.scheme == 'https' && (proxyHost == null || proxyHost.isEmpty)) {
      Socket? raw;
      final future = () async {
        raw = await Socket.connect(
          ipv4 ?? targetHost,
          targetPort,
          timeout: const Duration(seconds: 5),
        );
        return SecureSocket.secure(raw!, host: uri.host);
      }();
      return ConnectionTask.fromSocket(future, () => raw?.destroy());
    }

    return Socket.startConnect(ipv4 ?? targetHost, targetPort);
  }

  static String _userAgentForUrl(String rawUrl) {
    if (RegExp(r'[?&]c=(?:VISIONOS|WEB|IOS|TVHTML5)', caseSensitive: false)
        .hasMatch(rawUrl)) {
      return _safariYtUa;
    }
    return _androidYtUa;
  }

  Future<int> _ensureStarted() async {
    if (_server != null && _port > 0) return _port;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    _port = server.port;
    server.listen(_handleRequest, onError: (_) {});
    return _port;
  }

  String _nextToken() {
    final n1 = _rng.nextInt(1 << 30).toRadixString(16);
    final n2 = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
    return '$n2$n1';
  }

  void _prune() {
    while (_targets.length > 48) {
      _targets.remove(_targets.keys.first);
    }
  }

  Future<String> registerDirect(String url, {String? contentType}) async {
    final port = await _ensureStarted();
    final token = _nextToken();
    _targets[token] = _ProxyTarget(
      url: url,
      boundedTotalBytes: 0,
      contentType: contentType ?? 'audio/mp4',
    );
    _prune();
    return 'http://127.0.0.1:$port/stream/$token';
  }

  Future<String> registerBounded({
    required String url,
    required int totalBytes,
    String contentType = 'audio/mp4',
  }) async {
    final port = await _ensureStarted();
    final token = _nextToken();
    _targets[token] = _ProxyTarget(
      url: url,
      boundedTotalBytes: totalBytes,
      contentType: contentType,
    );
    _prune();
    return 'http://127.0.0.1:$port/stream/$token';
  }

  Future<HttpClientResponse> _openUpstream(
    String rawUrl, {
    String method = 'GET',
    String? rangeHeader,
    int redirectsLeft = 4,
  }) async {
    final uri = Uri.parse(rawUrl);
    final isYt = uri.host.contains('googlevideo.com');

    final req = await _client.openUrl(method, uri).timeout(
          const Duration(seconds: 6),
        );
    if (isYt) req.headers.set(HttpHeaders.userAgentHeader, _userAgentForUrl(rawUrl));
    if (rangeHeader != null && rangeHeader.isNotEmpty) {
      req.headers.set(HttpHeaders.rangeHeader, rangeHeader);
    }
    req.followRedirects = false;

    final resp = await req.close().timeout(const Duration(seconds: 6));
    if ((resp.statusCode == 301 ||
            resp.statusCode == 302 ||
            resp.statusCode == 303 ||
            resp.statusCode == 307 ||
            resp.statusCode == 308) &&
        redirectsLeft > 0) {
      final loc = resp.headers.value(HttpHeaders.locationHeader);
      await resp.drain<void>().catchError((_) {});
      if (loc != null && loc.isNotEmpty) {
        final resolved = uri.resolve(loc).toString();
        return _openUpstream(
          resolved,
          method: method,
          rangeHeader: rangeHeader,
          redirectsLeft: redirectsLeft - 1,
        );
      }
    }
    return resp;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final segments = req.uri.pathSegments;
      if (segments.length != 2 || segments[0] != 'stream') {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      final target = _targets[segments[1]];
      if (target == null) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      if (target.boundedTotalBytes > 0) {
        await _serveBounded(req, target);
      } else {
        await _serveDirect(req, target);
      }
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _serveDirect(HttpRequest req, _ProxyTarget target) async {
    final range = req.headers.value(HttpHeaders.rangeHeader);
    final up = await _openUpstream(
      target.url,
      method: req.method == 'HEAD' ? 'HEAD' : 'GET',
      rangeHeader: range,
    );

    req.response.statusCode = up.statusCode;
    req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    final ct = up.headers.value(HttpHeaders.contentTypeHeader) ?? target.contentType;
    req.response.headers.set(HttpHeaders.contentTypeHeader, ct);
    final cl = up.headers.value(HttpHeaders.contentLengthHeader);
    if (cl != null) req.response.headers.set(HttpHeaders.contentLengthHeader, cl);
    final cr = up.headers.value(HttpHeaders.contentRangeHeader);
    if (cr != null) req.response.headers.set(HttpHeaders.contentRangeHeader, cr);

    if (req.method == 'HEAD') {
      await up.drain<void>().catchError((_) {});
      await req.response.close();
      return;
    }

    final sw = Stopwatch()..start();
    int totalBytes = 0;
    await for (final chunk in up) {
      req.response.add(chunk);
      totalBytes += chunk.length;
    }
    sw.stop();
    if (totalBytes >= 32 * 1024) {
      NetworkQualityService.instance.recordTransferSample(
        bytes: totalBytes,
        elapsed: sw.elapsed,
      );
    }
    await req.response.close();
  }

  Future<void> _serveBounded(HttpRequest req, _ProxyTarget target) async {
    final total = target.boundedTotalBytes;
    int start = 0;
    int end = total - 1;
    bool hasRange = false;

    final rawRange = req.headers.value(HttpHeaders.rangeHeader);
    if (rawRange != null) {
      final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(rawRange);
      if (m != null) {
        hasRange = true;
        start = int.tryParse(m.group(1) ?? '0') ?? 0;
        final endStr = m.group(2) ?? '';
        if (endStr.isNotEmpty) {
          end = (int.tryParse(endStr) ?? (total - 1)).clamp(start, total - 1);
        }
      }
    }
    if (start >= total) {
      req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      await req.response.close();
      return;
    }

    if (req.method == 'HEAD') {
      final length = end - start + 1;
      req.response.statusCode = hasRange ? HttpStatus.partialContent : HttpStatus.ok;
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      req.response.headers.set(HttpHeaders.contentTypeHeader, target.contentType);
      req.response.headers.set(HttpHeaders.contentLengthHeader, '$length');
      if (hasRange) {
        req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      }
      await req.response.close();
      return;
    }

    // Open and validate the first slice BEFORE committing response status/Content-Length headers.
    final firstSliceEnd = (start + _chunkSize - 1).clamp(start, end);
    final firstUp = await _openUpstream(
      target.url,
      rangeHeader: 'bytes=$start-$firstSliceEnd',
    );
    if (firstUp.statusCode != 200 && firstUp.statusCode != 206) {
      await firstUp.drain<void>().catchError((_) {});
      req.response.statusCode = HttpStatus.badGateway;
      await req.response.close();
      return;
    }

    final length = end - start + 1;
    req.response.statusCode = hasRange ? HttpStatus.partialContent : HttpStatus.ok;
    req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    req.response.headers.set(HttpHeaders.contentTypeHeader, target.contentType);
    req.response.headers.set(HttpHeaders.contentLengthHeader, '$length');
    if (hasRange) {
      req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
    }

    final sw = Stopwatch()..start();
    int servedBytes = 0;

    await for (final chunk in firstUp) {
      req.response.add(chunk);
      servedBytes += chunk.length;
    }
    await req.response.flush();
    int cursor = firstSliceEnd + 1;

    while (cursor <= end) {
      final sliceEnd = (cursor + _chunkSize - 1).clamp(cursor, end);
      final up = await _openUpstream(
        target.url,
        rangeHeader: 'bytes=$cursor-$sliceEnd',
      );
      if (up.statusCode != 200 && up.statusCode != 206) {
        await up.drain<void>().catchError((_) {});
        break;
      }
      final sliceSw = Stopwatch()..start();
      int sliceBytes = 0;
      await for (final chunk in up) {
        req.response.add(chunk);
        sliceBytes += chunk.length;
        servedBytes += chunk.length;
      }
      sliceSw.stop();
      if (sliceBytes >= 32 * 1024) {
        NetworkQualityService.instance.recordTransferSample(
          bytes: sliceBytes,
          elapsed: sliceSw.elapsed,
        );
      }
      await req.response.flush();
      cursor = sliceEnd + 1;
    }
    sw.stop();
    if (servedBytes >= 32 * 1024) {
      NetworkQualityService.instance.recordTransferSample(
        bytes: servedBytes,
        elapsed: sw.elapsed,
      );
    }
    await req.response.close();
  }
}

class _ProxyTarget {
  final String url;
  final int boundedTotalBytes;
  final String contentType;

  const _ProxyTarget({
    required this.url,
    required this.boundedTotalBytes,
    required this.contentType,
  });
}
