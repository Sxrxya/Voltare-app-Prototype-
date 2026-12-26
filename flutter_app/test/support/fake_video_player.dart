import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Replaces the native video player, so no test depends on real playback.
class FakeVideoPlayer extends VideoPlayerPlatform {
  /// Installs a player that never loads until told to.
  factory FakeVideoPlayer.install() {
    final fake = FakeVideoPlayer._();
    VideoPlayerPlatform.instance = fake;
    return fake;
  }

  /// Installs a player whose every load fails.
  factory FakeVideoPlayer.installFailing() =>
      FakeVideoPlayer.install().._failing = true;

  FakeVideoPlayer._();

  static const length = Duration(seconds: 10);

  final _events = StreamController<VideoEvent>();
  bool _failing = false;
  Duration position = Duration.zero;
  bool playing = false;
  bool disposed = false;

  void load() => _events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: length,
          size: const Size(1080, 1920),
        ),
      );

  void fail() => _events.addError(
        PlatformException(code: 'VideoError', message: 'unsupported'),
      );

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    if (_failing) throw PlatformException(code: 'VideoError', message: 'none');
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events.stream;

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> play(int playerId) async => playing = true;

  @override
  Future<void> pause(int playerId) async => playing = false;

  @override
  Future<void> seekTo(int playerId, Duration to) async => position = to;

  @override
  Future<Duration> getPosition(int playerId) async => position;

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox.expand();

  @override
  Future<void> dispose(int playerId) async => disposed = true;
}
