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
    _client.connectionFactory = connectMatchingUrlFamily;
  }

  static const int _chunkSize = 512 * 1024;
  static const int _directBoundedSlice = 1024 * 1024;
  static const String _androidYtUa =
      'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip';
  static const String _iosYtUa =
      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';
  static const String _safariYtUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  HttpServer? _server;
  int _port = 0;
  final HttpClient _client = HttpClient();
  final Map<String, _ProxyTarget> _targets = {};
  final Random _rng = Random();

  /// Returns the IP address family embedded in a signed `googlevideo.com` URL's
  /// `ip=` query parameter (`IPv4`, `IPv6`, or `null` if absent).
  static InternetAddressType? addressFamilyForSignedUrl(String url) {
    final rawIp = Uri.tryParse(url)?.queryParameters['ip']?.trim() ?? '';
    if (rawIp.isEmpty) return null;
    if (rawIp.contains(':')) return InternetAddressType.IPv6;
    if (RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$').hasMatch(rawIp)) {
      return InternetAddressType.IPv4;
    }
    return null;
  }

  /// Connects using [preferredFamily] first (falling back to the alternate
  /// family when [fallbackToOtherFamily] is true).
  static Future<ConnectionTask<Socket>> connectWithFamily(
    Uri uri,
    String? proxyHost,
    int? proxyPort, {
    InternetAddressType? preferredFamily,
    bool fallbackToOtherFamily = true,
  }) async {
    final port = uri.port;
    final targetHost =
        (proxyHost != null && proxyHost.isNotEmpty) ? proxyHost : uri.host;
    final targetPort =
        (proxyHost != null && proxyHost.isNotEmpty) ? (proxyPort ?? port) : port;
    final isHttpsDirect =
        uri.scheme == 'https' && (proxyHost == null || proxyHost.isEmpty);
    final isLiteralOrLocal =
        InternetAddress.tryParse(targetHost) != null || targetHost == 'localhost';

    if (preferredFamily == null || isLiteralOrLocal) {
      if (isHttpsDirect) {
        Socket? raw;
        final future = () async {
          raw = await Socket.connect(
            targetHost,
            targetPort,
            timeout: const Duration(seconds: 5),
          );
          return SecureSocket.secure(raw!, host: uri.host);
        }();
        return ConnectionTask.fromSocket(future, () => raw?.destroy());
      }
      return Socket.startConnect(targetHost, targetPort);
    }

    final families = <InternetAddressType>[
      preferredFamily,
      if (fallbackToOtherFamily)
        preferredFamily == InternetAddressType.IPv6
            ? InternetAddressType.IPv4
            : InternetAddressType.IPv6,
    ];

    Future<InternetAddress?> lookupFamily(InternetAddressType fam) async {
      try {
        final addrs = await InternetAddress.lookup(targetHost, type: fam)
            .timeout(const Duration(seconds: 2));
        if (addrs.isNotEmpty) return addrs.first;
      } catch (_) {}
      return null;
    }

    if (isHttpsDirect || fallbackToOtherFamily) {
      Socket? raw;
      final future = () async {
        Object? lastErr;
        for (final fam in families) {
          final addr = await lookupFamily(fam);
          if (addr == null) continue;
          try {
            raw = await Socket.connect(
              addr,
              targetPort,
              timeout: const Duration(seconds: 5),
            );
            return isHttpsDirect
                ? await SecureSocket.secure(raw!, host: uri.host)
                : raw!;
          } catch (e) {
            raw?.destroy();
            raw = null;
            lastErr = e;
          }
        }
        if (fallbackToOtherFamily) {
          raw = await Socket.connect(
            targetHost,
            targetPort,
            timeout: const Duration(seconds: 5),
          );
          return isHttpsDirect
              ? await SecureSocket.secure(raw!, host: uri.host)
              : raw!;
        }
        throw lastErr ??
            SocketException(
              'No reachable ${preferredFamily.name} address for $targetHost',
            );
      }();
      return ConnectionTask.fromSocket(future, () => raw?.destroy());
    }

    final addr = await lookupFamily(preferredFamily);
    if (addr == null) {
      throw SocketException(
        'No reachable ${preferredFamily.name} address for $targetHost',
      );
    }
    return Socket.startConnect(addr, targetPort);
  }

  /// Matches the address family of a signed stream URL (`ip=`), falling back
  /// to the other family if DNS or socket connect fails.
  static Future<ConnectionTask<Socket>> connectMatchingUrlFamily(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) {
    return connectWithFamily(
      uri,
      proxyHost,
      proxyPort,
      preferredFamily: addressFamilyForSignedUrl(uri.toString()),
      fallbackToOtherFamily: true,
    );
  }

  /// Backwards-compatible entry point used by pre-cache downloads; honors
  /// signed IPv6 stream URLs instead of forcing IPv4 on them.
  static Future<ConnectionTask<Socket>> connectPreferringIpv4(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) {
    return connectWithFamily(
      uri,
      proxyHost,
      proxyPort,
      preferredFamily:
          addressFamilyForSignedUrl(uri.toString()) ?? InternetAddressType.IPv4,
      fallbackToOtherFamily: true,
    );
  }

  static String _userAgentForUrl(String rawUrl) {
    if (RegExp(r'[?&]c=IOS(?:&|$)', caseSensitive: false).hasMatch(rawUrl)) {
      return _iosYtUa;
    }
    if (RegExp(r'[?&]c=(?:VISIONOS|WEB|TVHTML5)(?:&|$)', caseSensitive: false)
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
    int startOffset = 0;
    if (range != null) {
      final m = RegExp(r'bytes=(\d+)-').firstMatch(range);
      if (m != null) startOffset = int.tryParse(m.group(1) ?? '0') ?? 0;
    }

    var boundedRetry = false;
    var up = await _openUpstream(
      target.url,
      method: req.method == 'HEAD' ? 'HEAD' : 'GET',
      rangeHeader: range,
    );

    if (up.statusCode == 403 &&
        (range == null || RegExp(r'^bytes=\d+-$').hasMatch(range))) {
      await up.drain<void>().catchError((_) {});
      boundedRetry = true;
      up = await _openUpstream(
        target.url,
        method: req.method == 'HEAD' ? 'HEAD' : 'GET',
        rangeHeader: 'bytes=$startOffset-${startOffset + _directBoundedSlice - 1}',
      );
    }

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

    int expectedBytes = int.tryParse(cl ?? '0') ?? 0;
    if (expectedBytes <= 0 && up.contentLength > 0) {
      expectedBytes = up.contentLength;
    }
    if (cr != null) {
      final crm = RegExp(r'bytes\s+(\d+)-(\d+)/(\d+)').firstMatch(cr);
      if (crm != null) {
        startOffset = int.tryParse(crm.group(1) ?? '') ?? startOffset;
        final endPos = int.tryParse(crm.group(2) ?? '') ?? 0;
        if (expectedBytes <= 0 && endPos >= startOffset) {
          expectedBytes = endPos - startOffset + 1;
        }
      }
    }

    final sw = Stopwatch()..start();
    int totalBytes = 0;
    bool streamEndedCleanly = false;
    try {
      await for (final chunk in up.timeout(const Duration(seconds: 15))) {
        req.response.add(chunk);
        totalBytes += chunk.length;
      }
      streamEndedCleanly = true;
    } catch (_) {}

    // Seamlessly resume upstream Range if TCP dropped before full Content-Length
    int resumeAttempts = 0;
    while (((expectedBytes > 0 && totalBytes < expectedBytes) ||
            (!streamEndedCleanly && totalBytes > 0)) &&
        resumeAttempts < 8 &&
        up.statusCode >= 200 &&
        up.statusCode < 300) {
      resumeAttempts++;
      final resumeOffset = startOffset + totalBytes;
      final endOffset = expectedBytes > 0
          ? (startOffset + expectedBytes - 1)
          : (resumeOffset + _directBoundedSlice - 1);
      final sliceEnd = boundedRetry
          ? (resumeOffset + _directBoundedSlice - 1).clamp(resumeOffset, endOffset)
          : endOffset;
      final nextRange = (expectedBytes > 0 || boundedRetry)
          ? 'bytes=$resumeOffset-$sliceEnd'
          : 'bytes=$resumeOffset-';
      try {
        final nextUp = await _openUpstream(
          target.url,
          rangeHeader: nextRange,
        );
        if (nextUp.statusCode == 403 && !boundedRetry) {
          await nextUp.drain<void>().catchError((_) {});
          boundedRetry = true;
          continue;
        }
        if (nextUp.statusCode != 206 && nextUp.statusCode != 200) {
          await nextUp.drain<void>().catchError((_) {});
          break;
        }
        if (nextUp.statusCode == 200 && totalBytes > 0) {
          await nextUp.drain<void>().catchError((_) {});
          break;
        }
        final before = totalBytes;
        bool stepClean = false;
        try {
          await for (final chunk in nextUp.timeout(const Duration(seconds: 15))) {
            req.response.add(chunk);
            totalBytes += chunk.length;
          }
          stepClean = true;
        } catch (_) {}
        await req.response.flush();
        if (totalBytes <= before) break;
        if (expectedBytes <= 0 && stepClean && !boundedRetry) {
          streamEndedCleanly = true;
          break;
        }
      } catch (_) {
        await Future<void>.delayed(Duration(milliseconds: 250 * resumeAttempts));
      }
    }

    sw.stop();
    if (totalBytes >= 32 * 1024) {
      NetworkQualityService.instance.recordTransferSample(
        bytes: totalBytes,
        elapsed: sw.elapsed,
      );
    }
    if (expectedBytes > 0 &&
        totalBytes < expectedBytes &&
        up.statusCode >= 200 &&
        up.statusCode < 300) {
      // Destroy socket on unrecoverable truncation so ExoPlayer recovers instead of treating it as EOF.
      try {
        final sock = await req.response.detachSocket(writeHeaders: false);
        sock.destroy();
      } catch (_) {
        try {
          await req.response.close();
        } catch (_) {}
      }
      return;
    }
    await req.response.close();
  }

  Future<HttpClientResponse?> _openSliceWithRetry(
    String url,
    int sliceStart,
    int sliceEnd,
  ) async {
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        final up = await _openUpstream(
          url,
          rangeHeader: 'bytes=$sliceStart-$sliceEnd',
        );
        if (up.statusCode == 200 || up.statusCode == 206) {
          return up;
        }
        await up.drain<void>().catchError((_) {});
      } catch (_) {}
      if (attempt < 2) {
        await Future<void>.delayed(Duration(milliseconds: 250 * (attempt + 1)));
      }
    }
    return null;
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
    final firstUp = await _openSliceWithRetry(target.url, start, firstSliceEnd);
    if (firstUp == null) {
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
    int cursor = start;
    bool clientDisconnected = false;

    Future<bool> writeChunk(List<int> chunk) async {
      try {
        req.response.add(chunk);
        servedBytes += chunk.length;
        cursor += chunk.length;
        return true;
      } catch (_) {
        clientDisconnected = true;
        return false;
      }
    }

    Future<void> abortTruncated() async {
      try {
        final sock = await req.response.detachSocket(writeHeaders: false);
        sock.destroy();
      } catch (_) {
        try {
          await req.response.close();
        } catch (_) {}
      }
    }

    try {
      await for (final chunk in firstUp.timeout(const Duration(seconds: 15))) {
        if (!await writeChunk(chunk)) break;
      }
      if (!clientDisconnected) {
        await req.response.flush();
      }
    } catch (_) {
      // Resume from exact [cursor] below instead of skipping unread bytes.
    }
    if (clientDisconnected) return;

    int stalledSlices = 0;
    while (cursor <= end) {
      final sliceEnd = (cursor + _chunkSize - 1).clamp(cursor, end);
      final up = await _openSliceWithRetry(target.url, cursor, sliceEnd);
      if (up == null) {
        // Destroy socket on unrecoverable mid-stream failure so client detects truncation instead of clean EOF.
        await abortTruncated();
        return;
      }
      final sliceSw = Stopwatch()..start();
      int sliceBytes = 0;
      try {
        await for (final chunk in up.timeout(const Duration(seconds: 15))) {
          sliceBytes += chunk.length;
          if (!await writeChunk(chunk)) break;
        }
      } catch (_) {
        if (clientDisconnected) return;
      }
      if (clientDisconnected) return;
      sliceSw.stop();
      if (sliceBytes >= 32 * 1024) {
        NetworkQualityService.instance.recordTransferSample(
          bytes: sliceBytes,
          elapsed: sliceSw.elapsed,
        );
      }
      try {
        await req.response.flush();
      } catch (_) {
        return;
      }
      if (sliceBytes == 0) {
        stalledSlices++;
        if (stalledSlices >= 3) {
          await abortTruncated();
          return;
        }
        await Future<void>.delayed(Duration(milliseconds: 250 * stalledSlices));
        continue;
      }
      stalledSlices = 0;
    }
    sw.stop();
    if (servedBytes >= 32 * 1024) {
      NetworkQualityService.instance.recordTransferSample(
        bytes: servedBytes,
        elapsed: sw.elapsed,
      );
    }
    try {
      await req.response.close();
    } catch (_) {}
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
