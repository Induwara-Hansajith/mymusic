import 'track.dart';

class YtmAlbum {
  final String id;
  final String title;
  final String artist;
  final String? artistId;
  final String thumb;
  final String year;
  final List<Track> tracks;

  const YtmAlbum({
    required this.id,
    required this.title,
    this.artist = '',
    this.artistId,
    this.thumb = '',
    this.year = '',
    this.tracks = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        if (artistId != null) 'artistId': artistId,
        'thumb': thumb,
        'year': year,
      };

  factory YtmAlbum.fromJson(Map<String, dynamic> json) => YtmAlbum(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? 'Album',
        artist: json['artist'] as String? ?? '',
        artistId: json['artistId'] as String?,
        thumb: json['thumb'] as String? ?? '',
        year: json['year'] as String? ?? '',
      );
}

class YtmArtist {
  final String id;
  final String name;
  final String thumb;
  final List<Track> songs;
  final List<YtmAlbum> albums;
  final List<YtmAlbum> singles;
  final List<Track> videos;
  final List<YtmPlaylistRef> playlists;

  const YtmArtist({
    required this.id,
    required this.name,
    this.thumb = '',
    this.songs = const [],
    this.albums = const [],
    this.singles = const [],
    this.videos = const [],
    this.playlists = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'thumb': thumb,
      };

  factory YtmArtist.fromJson(Map<String, dynamic> json) => YtmArtist(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Artist',
        thumb: json['thumb'] as String? ?? '',
      );
}

class YtmPlaylistRef {
  final String id;
  final String title;
  final String owner;
  final String thumb;
  final List<Track> tracks;

  const YtmPlaylistRef({
    required this.id,
    required this.title,
    this.owner = '',
    this.thumb = '',
    this.tracks = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'owner': owner,
        'thumb': thumb,
      };

  factory YtmPlaylistRef.fromJson(Map<String, dynamic> json) => YtmPlaylistRef(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? 'Playlist',
        owner: json['owner'] as String? ?? '',
        thumb: json['thumb'] as String? ?? '',
      );
}

class YtmMoodTile {
  final String id;
  final String title;
  final String? browseId;
  final String? params;

  const YtmMoodTile({
    required this.id,
    required this.title,
    this.browseId,
    this.params,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (browseId != null) 'browseId': browseId,
        if (params != null) 'params': params,
      };

  factory YtmMoodTile.fromJson(Map<String, dynamic> json) => YtmMoodTile(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        browseId: json['browseId'] as String?,
        params: json['params'] as String?,
      );
}

class YtmHomeChip {
  final String id;
  final String label;
  final String? browseId;
  final String? params;

  const YtmHomeChip({
    required this.id,
    required this.label,
    this.browseId,
    this.params,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        if (browseId != null) 'browseId': browseId,
        if (params != null) 'params': params,
      };

  factory YtmHomeChip.fromJson(Map<String, dynamic> json) => YtmHomeChip(
        id: json['id'] as String? ?? '',
        label: json['label'] as String? ?? '',
        browseId: json['browseId'] as String?,
        params: json['params'] as String?,
      );
}

class SpeedDialItem {
  final String id;
  final String kind; // 'song' | 'video' | 'album' | 'playlist' | 'artist'
  final String title;
  final String subtitle;
  final String artist;
  final String? artistId;
  final String? album;
  final String? albumId;
  final int durationSec;
  final String thumb;

  const SpeedDialItem({
    required this.id,
    this.kind = 'song',
    required this.title,
    this.subtitle = '',
    this.artist = '',
    this.artistId,
    this.album,
    this.albumId,
    this.durationSec = 180,
    this.thumb = '',
  });

  Track toTrack() => Track(
        id: id,
        title: title,
        artist: artist.isNotEmpty ? artist : (subtitle.isNotEmpty ? subtitle : 'Unknown Artist'),
        artistId: artistId,
        album: album,
        albumId: albumId,
        durationSec: durationSec > 0 ? durationSec : 180,
        thumb: thumb,
        type: kind == 'video' ? 'video' : 'song',
      );

  factory SpeedDialItem.fromTrack(Track t) => SpeedDialItem(
        id: t.id,
        kind: t.type == 'video' ? 'video' : 'song',
        title: t.title,
        subtitle: t.artist,
        artist: t.artist,
        artistId: t.artistId,
        album: t.album,
        albumId: t.albumId,
        durationSec: t.durationSec,
        thumb: t.thumb,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'subtitle': subtitle,
        'artist': artist,
        if (artistId != null) 'artistId': artistId,
        if (album != null) 'album': album,
        if (albumId != null) 'albumId': albumId,
        'durationSec': durationSec,
        'thumb': thumb,
      };

  factory SpeedDialItem.fromJson(Map<String, dynamic> json) => SpeedDialItem(
        id: (json['id'] ?? '').toString(),
        kind: (json['kind'] ?? json['type'] ?? 'song').toString(),
        title: (json['title'] ?? json['name'] ?? 'Untitled').toString(),
        subtitle: (json['subtitle'] ?? json['artist'] ?? '').toString(),
        artist: (json['artist'] ?? '').toString(),
        artistId: json['artistId'] as String?,
        album: json['album'] as String?,
        albumId: json['albumId'] as String?,
        durationSec: ((json['durationSec'] ?? json['duration']) as num?)?.round() ?? 180,
        thumb: (json['thumb'] ?? '').toString(),
      );
}

class YtmHomeShelf {
  final String id;
  final String title;
  final String strapline;
  final String shelfKind; // 'quick_picks' | 'carousel' | 'list'
  final String? moreBrowseId;
  final String? moreParams;
  final List<Track> songs;
  final List<Track> videos;
  final List<YtmAlbum> albums;
  final List<YtmArtist> artists;
  final List<YtmPlaylistRef> playlists;

  const YtmHomeShelf({
    this.id = '',
    required this.title,
    this.strapline = '',
    this.shelfKind = 'carousel',
    this.moreBrowseId,
    this.moreParams,
    this.songs = const [],
    this.videos = const [],
    this.albums = const [],
    this.artists = const [],
    this.playlists = const [],
  });

  bool get isEmpty =>
      songs.isEmpty &&
      videos.isEmpty &&
      albums.isEmpty &&
      artists.isEmpty &&
      playlists.isEmpty;

  String get effectiveId =>
      id.isNotEmpty
          ? id
          : 'shelf:${title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}';

  Map<String, dynamic> toJson() => {
        'id': effectiveId,
        'title': title,
        if (strapline.isNotEmpty) 'strapline': strapline,
        'shelfKind': shelfKind,
        if (moreBrowseId != null) 'moreBrowseId': moreBrowseId,
        if (moreParams != null) 'moreParams': moreParams,
        'songs': songs.map((t) => t.toJson()).toList(),
        'videos': videos.map((t) => t.toJson()).toList(),
        'albums': albums.map((a) => a.toJson()).toList(),
        'artists': artists.map((a) => a.toJson()).toList(),
        'playlists': playlists.map((p) => p.toJson()).toList(),
      };

  factory YtmHomeShelf.fromJson(Map<String, dynamic> json) => YtmHomeShelf(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? 'For you',
        strapline: json['strapline'] as String? ?? '',
        shelfKind: json['shelfKind'] as String? ?? 'carousel',
        moreBrowseId: json['moreBrowseId'] as String?,
        moreParams: json['moreParams'] as String?,
        songs: (json['songs'] as List? ?? [])
            .whereType<Map>()
            .map((m) => Track.fromJson(Map<String, dynamic>.from(m)))
            .where((t) => t.id.isNotEmpty)
            .toList(),
        videos: (json['videos'] as List? ?? [])
            .whereType<Map>()
            .map((m) => Track.fromJson(Map<String, dynamic>.from(m)))
            .where((t) => t.id.isNotEmpty)
            .toList(),
        albums: (json['albums'] as List? ?? [])
            .whereType<Map>()
            .map((m) => YtmAlbum.fromJson(Map<String, dynamic>.from(m)))
            .where((a) => a.id.isNotEmpty)
            .toList(),
        artists: (json['artists'] as List? ?? [])
            .whereType<Map>()
            .map((m) => YtmArtist.fromJson(Map<String, dynamic>.from(m)))
            .where((a) => a.id.isNotEmpty)
            .toList(),
        playlists: (json['playlists'] as List? ?? [])
            .whereType<Map>()
            .map((m) => YtmPlaylistRef.fromJson(Map<String, dynamic>.from(m)))
            .where((p) => p.id.isNotEmpty)
            .toList(),
      );
}

class YtmSearchResult {
  final List<Track> songs;
  final List<Track> videos;
  final List<YtmAlbum> albums;
  final List<YtmArtist> artists;
  final List<YtmPlaylistRef> playlists;
  final String? continuation;

  const YtmSearchResult({
    this.songs = const [],
    this.videos = const [],
    this.albums = const [],
    this.artists = const [],
    this.playlists = const [],
    this.continuation,
  });
}


class YtmHomePage {
  final List<YtmHomeChip> chips;
  final List<YtmHomeShelf> shelves;
  final List<YtmMoodTile> moodTiles;
  final String? continuation;

  const YtmHomePage({
    this.chips = const [],
    this.shelves = const [],
    this.moodTiles = const [],
    this.continuation,
  });

  Map<String, dynamic> toJson() => {
        'chips': chips.map((c) => c.toJson()).toList(),
        'shelves': shelves.map((s) => s.toJson()).toList(),
        'moodTiles': moodTiles.map((m) => m.toJson()).toList(),
      };

  factory YtmHomePage.fromJson(Map<String, dynamic> json) => YtmHomePage(
        chips: (json['chips'] as List? ?? [])
            .whereType<Map>()
            .map((m) => YtmHomeChip.fromJson(Map<String, dynamic>.from(m)))
            .where((c) => c.label.isNotEmpty)
            .toList(),
        shelves: (json['shelves'] as List? ?? [])
            .whereType<Map>()
            .map((m) => YtmHomeShelf.fromJson(Map<String, dynamic>.from(m)))
            .where((s) => !s.isEmpty)
            .toList(),
        moodTiles: (json['moodTiles'] as List? ?? [])
            .whereType<Map>()
            .map((m) => YtmMoodTile.fromJson(Map<String, dynamic>.from(m)))
            .where((m) => m.title.isNotEmpty)
            .toList(),
      );
}
