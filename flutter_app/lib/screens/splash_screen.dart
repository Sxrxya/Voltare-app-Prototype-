import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import '../providers/voltare_providers.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  static const String _splashVideoAsset = 'assets/video/voltare_splash.mp4';

  VideoPlayerController? _videoController;
  bool _videoReady = false;
  bool _completed = false;
  Timer? _fallbackTimer;

  @override
  void initState() {
    super.initState();
    _enterImmersiveMode();
    _initVideo();
  }

  void _enterImmersiveMode() {
    try {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } catch (_) {
      // Ignore in headless test environments
    }
  }

  void _restoreSystemUi() {
    try {
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: SystemUiOverlay.values,
      );
    } catch (_) {
      // Ignore in headless test environments
    }
  }

  Future<void> _initVideo() async {
    final controller = VideoPlayerController.asset(_splashVideoAsset);
    _videoController = controller;
    try {
      await controller.initialize();
      if (!mounted || _completed) return;
      await controller.setLooping(false);
      await controller.setVolume(0.0);
      controller.addListener(_onVideoTick);
      setState(() => _videoReady = true);
      await controller.play();
    } catch (_) {
      if (!mounted || _completed) return;
      _fallbackTimer = Timer(const Duration(milliseconds: 50), _finishSplash);
    }
  }

  void _onVideoTick() {
    final controller = _videoController;
    if (controller == null || _completed || !controller.value.isInitialized) {
      return;
    }
    final duration = controller.value.duration;
    final position = controller.value.position;
    if (duration > Duration.zero &&
        position >= duration - const Duration(milliseconds: 80)) {
      _finishSplash();
    }
  }

  void _finishSplash() {
    if (_completed) return;
    _completed = true;
    _fallbackTimer?.cancel();
    _videoController?.removeListener(_onVideoTick);
    _restoreSystemUi();
    if (mounted) {
      ref.read(authProvider.notifier).completeSplash();
    }
  }

  @override
  void dispose() {
    _fallbackTimer?.cancel();
    _videoController?.removeListener(_onVideoTick);
    _videoController?.dispose();
    _restoreSystemUi();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _videoController;
    final showVideo =
        _videoReady && controller != null && controller.value.isInitialized;

    return Scaffold(
      backgroundColor: const Color(0xFF65111B),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _finishSplash,
        child: showVideo
            ? SizedBox.expand(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: controller.value.size.width > 0
                        ? controller.value.size.width
                        : 1080,
                    height: controller.value.size.height > 0
                        ? controller.value.size.height
                        : 1920,
                    child: VideoPlayer(controller),
                  ),
                ),
              )
            : const SizedBox.expand(),
      ),
    );
  }
}
