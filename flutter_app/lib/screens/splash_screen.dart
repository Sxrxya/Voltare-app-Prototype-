import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import '../core/theme/voltare_theme.dart';
import '../providers/voltare_providers.dart';
import '../widgets/voltare_logo.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  static const String _splashVideoAsset = 'assets/video/voltare_splash.mp4';

  /// Longest wait for the video to start, and for it to end once it is due.
  static const _startLimit = Duration(seconds: 5);
  static const _overrunLimit = Duration(seconds: 3);

  VideoPlayerController? _videoController;
  bool _videoReady = false;
  bool _completed = false;
  Timer? _fallbackTimer;

  @override
  void initState() {
    super.initState();
    _enterImmersiveMode();
    _finishAfter(_startLimit);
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

  void _finishAfter(Duration delay) {
    _fallbackTimer?.cancel();
    _fallbackTimer = Timer(delay, _finishSplash);
  }

  Future<void> _initVideo() async {
    final controller = VideoPlayerController.asset(_splashVideoAsset);
    _videoController = controller;
    try {
      await controller.initialize();
      if (!mounted || _completed) return;
      await controller.setLooping(false);
      await controller.setVolume(0.0);
      if (!mounted || _completed) return;
      controller.addListener(_onVideoTick);
      setState(() => _videoReady = true);
      _finishAfter(controller.value.duration + _overrunLimit);
      await controller.play();
    } catch (_) {
      if (!mounted || _completed) return;
      _finishAfter(const Duration(milliseconds: 50));
    }
  }

  void _onVideoTick() {
    final controller = _videoController;
    if (controller == null || _completed) return;
    if (controller.value.hasError) {
      _finishSplash();
      return;
    }
    if (!controller.value.isInitialized) return;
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
            : const _SplashBrand(),
      ),
    );
  }
}

/// Shown until the first video frame is ready.
class _SplashBrand extends StatelessWidget {
  const _SplashBrand();

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: Padding(
        padding: const EdgeInsets.all(24),
        // Shrinks to fit at large system text sizes.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ExcludeSemantics(
                child: VoltareSymbol(height: 116, color: Colors.white),
              ),
              const SizedBox(height: 14),
              Text(
                'VOLTARE',
                style: VoltareTheme.brandSerif(
                  fontSize: 40,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: 5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
