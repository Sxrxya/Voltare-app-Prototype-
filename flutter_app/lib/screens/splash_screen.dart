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

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const String _splashVideoAsset = 'assets/video/voltare_splash.mp4';

  late final AnimationController _fallbackController;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  VideoPlayerController? _videoController;
  bool _videoReady = false;
  bool _videoFailed = false;
  bool _completed = false;
  Timer? _fallbackTimer;

  @override
  void initState() {
    super.initState();
    _enterImmersiveMode();

    _fallbackController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    );
    _fade = CurvedAnimation(parent: _fallbackController, curve: Curves.easeOut);
    _scale = Tween<double>(begin: 0.9, end: 1.0).animate(
      CurvedAnimation(parent: _fallbackController, curve: Curves.easeOutCubic),
    );
    _fallbackController.forward();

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
      // Fallback for widget tests (MissingPluginException) or unsupported codecs
      if (!mounted || _completed) return;
      setState(() => _videoFailed = true);
      _fallbackTimer = Timer(const Duration(milliseconds: 1050), _finishSplash);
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
    _fallbackController.dispose();
    _restoreSystemUi();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _videoController;
    final showVideo = _videoReady &&
        !_videoFailed &&
        controller != null &&
        controller.value.isInitialized;

    return Scaffold(
      backgroundColor: VoltareColors.maroonDeep,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _finishSplash,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -0.24),
                  radius: 1.05,
                  colors: [
                    VoltareColors.maroonHighlight,
                    VoltareColors.maroon,
                    VoltareColors.maroonDeep,
                  ],
                ),
              ),
            ),
            if (showVideo)
              SizedBox.expand(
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
            else
              SafeArea(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Spacer(),
                    FadeTransition(
                      opacity: _fade,
                      child: ScaleTransition(
                        scale: _scale,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const VoltareWingedLogo(
                              width: 116,
                              height: 106,
                              lightOnMaroon: true,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'VOLTARE',
                              style: VoltareTheme.brandSerif(
                                fontSize: 40,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: 5.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 30),
                      child: Column(
                        children: [
                          const SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                              backgroundColor: Colors.white24,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Tap anywhere to continue',
                            style: VoltareTheme.bodySans(
                              fontSize: 11.5,
                              color: Colors.white.withValues(alpha: 0.72),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
