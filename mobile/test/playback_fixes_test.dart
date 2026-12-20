import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mymusic_mobile/main.dart';
import 'package:mymusic_mobile/models/track.dart';
import 'package:mymusic_mobile/services/audio_player_service.dart';
import 'package:mymusic_mobile/services/storage_service.dart';
import 'package:mymusic_mobile/ui/widgets/mini_player.dart';
import 'package:mymusic_mobile/ui/widgets/now_playing_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().init();
  });

  testWidgets('NowPlayingSheet in default Liquid Glass mode visibly shows Up Next song and opens Up Next queue in 1 tap',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const cur = Track(
      id: 'yt:cur_1',
      title: 'Current Track Alpha',
      artist: 'Artist One',
      durationSec: 200,
      thumb: '',
    );
    const nextT = Track(
      id: 'yt:next_2',
      title: 'Upcoming Song Beta',
      artist: 'Artist Two',
      durationSec: 190,
      thumb: '',
    );
    await tester.pumpWidget(const MyMusicApp());
    await tester.pump();
    AudioPlayerService().setInitialTrack(cur, [cur, nextT], context: 'Test Playlist');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Open NowPlayingSheet
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NowPlayingSheet), findsOneWidget);

    // Stage must show the upcoming song directly and offer a 1-tap Queue button
    expect(find.byKey(const Key('np_up_next_card')), findsOneWidget);
    expect(find.textContaining('Upcoming Song Beta'), findsOneWidget);
    expect(find.byKey(const Key('np_queue_button')), findsOneWidget);

    // Tapping the Up Next preview card opens the structured UP NEXT QUEUE view
    await tester.tap(find.byKey(const Key('np_up_next_card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('UP NEXT QUEUE'), findsOneWidget);
    expect(find.text('NOW PLAYING'), findsOneWidget);
    expect(find.text('UP NEXT (1)'), findsOneWidget);
    expect(find.text('Upcoming Song Beta'), findsOneWidget);

    // Close sheet and verify MiniPlayer 1-tap Queue button opens UP NEXT QUEUE directly
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    await tester.tap(find.byKey(const Key('mini_queue_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('UP NEXT QUEUE'), findsOneWidget);
    expect(find.text('Upcoming Song Beta'), findsOneWidget);
  });

  testWidgets('Queue UI updates when order changes without queue length changing',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const t1 = Track(id: 'yt:q1', title: 'Track One', artist: 'A', durationSec: 180, thumb: '');
    const t2 = Track(id: 'yt:q2', title: 'Track Two', artist: 'B', durationSec: 180, thumb: '');
    const t3 = Track(id: 'yt:q3', title: 'Track Three', artist: 'C', durationSec: 180, thumb: '');
    final svc = AudioPlayerService();

    await tester.pumpWidget(const MyMusicApp());
    await tester.pump();
    svc.setInitialTrack(t1, [t1, t2, t3], context: 'Order Test');
    await tester.pump();

    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Track Two'), findsOneWidget);

    // Reorder t3 ahead of t2 (same queue length: 3!)
    svc.reorderQueue(2, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Track Three'), findsOneWidget);
  });

  test('AutoMix helper never aborts a healthy playing song when standby fails to preload or mix', () {
    expect(
      AudioPlayerService.shouldStartAutoMixFadeFallback(
        standbyReady: false,
        outDeckEnded: false,
      ),
      isFalse,
    );
    expect(
      AudioPlayerService.shouldAbortMixToCurrentTrack(
        inDeckFailed: true,
        inDeckIdle: false,
        inDeckReady: false,
        progress: 0.25,
        outDeckActive: true,
        outDuration: const Duration(seconds: 200),
        outPosition: const Duration(seconds: 193),
      ),
      isTrue,
    );
    expect(
      AudioPlayerService.shouldAbortMixToCurrentTrack(
        inDeckFailed: false,
        inDeckIdle: false,
        inDeckReady: false,
        progress: 0.52,
        outDeckActive: true,
        outDuration: const Duration(seconds: 200),
        outPosition: const Duration(seconds: 195),
      ),
      isTrue,
    );
    expect(
      AudioPlayerService.shouldAbortMixToCurrentTrack(
        inDeckFailed: true,
        inDeckIdle: true,
        inDeckReady: false,
        progress: 0.52,
        outDeckActive: true,
        outDuration: const Duration(seconds: 200),
        outPosition: const Duration(seconds: 199, milliseconds: 500),
      ),
      isFalse,
    );
  });

  test('Failed mid-song recovery never auto-skips the current queue item', () {
    expect(
      AudioPlayerService.shouldAutoSkipFailedPlayback(
        isAutoAdvance: true,
        isRecovery: true,
      ),
      isFalse,
    );
    expect(
      AudioPlayerService.shouldAutoSkipFailedPlayback(
        isAutoAdvance: true,
        isRecovery: false,
      ),
      isTrue,
    );
    expect(
      AudioPlayerService.shouldAutoSkipFailedPlayback(
        isAutoAdvance: true,
        isRecovery: false,
        isManuallyQueued: true,
      ),
      isFalse,
    );
    expect(
      AudioPlayerService.shouldAutoSkipFailedPlayback(
        isAutoAdvance: true,
        isRecovery: false,
        fromMixFallback: true,
      ),
      isFalse,
    );
  });

  test('AutoMix aborts back to playing track even when inDeck is unready before midpoint', () {
    expect(
      AudioPlayerService.shouldAbortMixToCurrentTrack(
        inDeckFailed: false,
        inDeckIdle: false,
        inDeckReady: false,
        progress: 0.0,
        outDeckActive: true,
        outDuration: const Duration(seconds: 200),
        outPosition: const Duration(seconds: 194),
      ),
      isTrue,
    );
    expect(
      AudioPlayerService.shouldAbortMixToCurrentTrack(
        inDeckFailed: false,
        inDeckIdle: false,
        inDeckReady: true,
        progress: 0.25,
        outDeckActive: true,
        outDuration: const Duration(seconds: 200),
        outPosition: const Duration(seconds: 194),
      ),
      isFalse,
    );
  });

  test('playNextInQueue preserves order, avoids duplicate immediate copies, and respects active mix slot', () {
    expect(
      AudioPlayerService.computePlayNextInsertIndex(
        currentIndex: 0,
        queueLength: 3,
        isMixing: false,
      ),
      1,
    );
    expect(
      AudioPlayerService.computePlayNextInsertIndex(
        currentIndex: 0,
        queueLength: 3,
        isMixing: true,
      ),
      2,
    );

    const t1 = Track(id: 'yt:pn1', title: 'One', artist: 'A', durationSec: 180, thumb: '');
    const t2 = Track(id: 'yt:pn2', title: 'Two', artist: 'B', durationSec: 180, thumb: '');
    const t3 = Track(id: 'yt:pn3', title: 'Three', artist: 'C', durationSec: 180, thumb: '');
    const t4 = Track(id: 'yt:pn4', title: 'Four', artist: 'D', durationSec: 180, thumb: '');
    final svc = AudioPlayerService();
    svc.setInitialTrack(t1, [t1, t2], context: 'Play Next Test');

    // Empty ID must be ignored.
    svc.playNextInQueue(const Track(id: '  ', title: 'Bad', artist: 'X', durationSec: 60, thumb: ''));
    expect(svc.queue.map((t) => t.id).toList(), ['yt:pn1', 'yt:pn2']);

    svc.playNextInQueue(t3);
    svc.playNextInQueue(t3); // duplicate right after current is ignored
    expect(svc.queue.map((t) => t.id).toList(), ['yt:pn1', 'yt:pn3', 'yt:pn2']);

    // Queueing a collection of tracks preserves their order right after current.
    svc.playNextTracksInQueue([t4, const Track(id: 'yt:pn5', title: 'Five', artist: 'E', durationSec: 180, thumb: '')]);
    expect(
      svc.queue.map((t) => t.id).toList(),
      ['yt:pn1', 'yt:pn4', 'yt:pn5', 'yt:pn3', 'yt:pn2'],
    );
  });
}
