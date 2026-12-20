import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// A [CacheManager] that sends a browser-like User-Agent when fetching
/// thumbnails from YouTube / Google CDN endpoints, avoiding the 403 responses
/// those servers return for the default Dart `dart:io` user-agent string.
class ThumbCacheManager extends CacheManager with ImageCacheManager {
  static const key = 'thumbCache';

  static final ThumbCacheManager _instance = ThumbCacheManager._();
  factory ThumbCacheManager() => _instance;

  ThumbCacheManager._()
    : super(
        Config(
          key,
          stalePeriod: const Duration(days: 30),
          maxNrOfCacheObjects: 1200,
          fileService: _BrowserHeaderFileService(),
        ),
      );
}

/// [FileService] that adds a browser-like `User-Agent` header to every request
/// so YouTube CDN and Google image servers don't block Dart's default UA.
class _BrowserHeaderFileService extends HttpFileService {
  _BrowserHeaderFileService() {
    // Keep a few visible cards loading at once without letting a long shelf
    // monopolize the connection on mobile data.
    concurrentFetches = 6;
  }

  static const _ua =
      'Mozilla/5.0 (Linux; Android 11; Pixel 5) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Mobile Safari/537.36';

  static const _responseTimeout = Duration(seconds: 10);
  static const _idleChunkTimeout = Duration(seconds: 18);

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final isYtHost =
        url.contains('youtube.com') ||
        url.contains('ytimg.com') ||
        url.contains('googleusercontent.com') ||
        url.contains('ggpht.com');
    final merged = {
      'User-Agent': _ua,
      if (isYtHost) 'Referer': 'https://music.youtube.com/',
      ...?headers,
    };
    final response = await super
        .get(url, headers: merged)
        .timeout(_responseTimeout);
    return _TimedFileServiceResponse(response, _idleChunkTimeout);
  }
}

class _TimedFileServiceResponse implements FileServiceResponse {
  final FileServiceResponse _response;
  final Duration _idleTimeout;

  const _TimedFileServiceResponse(this._response, this._idleTimeout);

  @override
  Stream<List<int>> get content => _response.content.timeout(_idleTimeout);

  @override
  int? get contentLength => _response.contentLength;

  @override
  String? get eTag => _response.eTag;

  @override
  String get fileExtension => _response.fileExtension;

  @override
  int get statusCode => _response.statusCode;

  @override
  DateTime get validTill => _response.validTill;
}
