import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/voltare_theme.dart';
import '../providers/voltare_providers.dart';
import 'voltare_ui.dart';

/// Sweeps one soft highlight, left to right, across every [SkeletonBox] and
/// [SkeletonText] below it. Static when the system asks for reduced motion.
class VoltareShimmer extends StatefulWidget {
  const VoltareShimmer({
    super.key,
    required this.semanticLabel,
    required this.child,
  });

  final String semanticLabel;
  final Widget child;

  @override
  State<VoltareShimmer> createState() => _VoltareShimmerState();
}

class _VoltareShimmerState extends State<VoltareShimmer>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep.value = 0;
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.semanticLabel,
      liveRegion: true,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: _ShimmerScope(
            sweep: _sweep,
            area: context,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _ShimmerScope extends InheritedWidget {
  const _ShimmerScope({
    required this.sweep,
    required this.area,
    required super.child,
  });

  final Animation<double> sweep;
  final BuildContext area;

  static _ShimmerScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ShimmerScope>();
    assert(scope != null, 'Skeletons must be placed inside a VoltareShimmer.');
    return scope!;
  }

  @override
  bool updateShouldNotify(_ShimmerScope oldWidget) => sweep != oldWidget.sweep;
}

/// A rounded placeholder shape.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height, this.radius = 8});

  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _SkeletonPainter(_ShimmerScope.of(context), context, radius),
      child: SizedBox(width: width, height: height),
    );
  }
}

/// A placeholder for one line of text. It occupies exactly the height a line in
/// [style] would, at any system text size, so real text does not shift layout.
class SkeletonText extends StatelessWidget {
  const SkeletonText({super.key, required this.style, this.widthFactor = 1});

  final TextStyle style;
  final double widthFactor;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: widthFactor,
      child: Builder(
        builder: (context) => CustomPaint(
          painter: _SkeletonPainter(
            _ShimmerScope.of(context),
            context,
            6,
            verticalInset: 0.2,
          ),
          child: Text(' ', maxLines: 1, style: style),
        ),
      ),
    );
  }
}

class _SkeletonPainter extends CustomPainter {
  _SkeletonPainter(
    this.scope,
    this.bone,
    this.radius, {
    this.verticalInset = 0,
  }) : super(repaint: scope.sweep);

  // Both darker than the cream page, so shapes stay visible mid-sweep.
  static const _base = VoltareColors.border;
  static const _highlight = VoltareColors.disabledFill;

  final _ShimmerScope scope;
  final BuildContext bone;
  final double radius;
  final double verticalInset;

  @override
  void paint(Canvas canvas, Size size) {
    // Positioned against the whole shimmer, so all shapes share one highlight.
    final area = scope.area.findRenderObject()! as RenderBox;
    final origin = (bone.findRenderObject()! as RenderBox)
        .localToGlobal(Offset.zero, ancestor: area);
    final width = area.size.width;
    final left = width * (2 * scope.sweep.value - 1) - origin.dx;
    final inset = size.height * verticalInset;
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        inset,
        size.width,
        size.height - inset,
        Radius.circular(radius),
      ),
      Paint()
        ..shader = const LinearGradient(
          colors: [_base, _highlight, _base],
          stops: [0.2, 0.5, 0.8],
        ).createShader(Rect.fromLTWH(left, 0, width, 1)),
    );
  }

  @override
  bool shouldRepaint(_SkeletonPainter oldDelegate) =>
      radius != oldDelegate.radius ||
      verticalInset != oldDelegate.verticalInset ||
      scope.sweep != oldDelegate.scope.sweep;
}

/// Continuously moving burgundy bar for work whose duration is unknown.
class VoltareProgressBar extends StatelessWidget {
  const VoltareProgressBar({super.key});

  static const _height = 5.0;

  @override
  Widget build(BuildContext context) {
    final track = VoltareColors.burgundy.withValues(alpha: 0.12);
    final radius = BorderRadius.circular(_height);
    // Without motion, a partly filled bar would read as a real percentage.
    if (MediaQuery.disableAnimationsOf(context)) {
      return Container(
        height: _height,
        decoration: BoxDecoration(color: track, borderRadius: radius),
      );
    }
    return LinearProgressIndicator(
      minHeight: _height,
      color: VoltareColors.burgundy,
      backgroundColor: track,
      borderRadius: radius,
    );
  }
}

/// Shown while an application is waiting for the backend's answer.
class ApplicationSubmissionProgress extends StatelessWidget {
  const ApplicationSubmissionProgress({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: VoltareColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              'Submitting your application...',
              textAlign: TextAlign.center,
              style: VoltareTheme.bodySans(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: VoltareColors.burgundy,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const VoltareProgressBar(),
        ],
      ),
    );
  }
}

/// Confirms an accepted application, then calls [onShown] once the message has
/// been up long enough to read.
class ApplicationSubmissionSuccess extends StatefulWidget {
  const ApplicationSubmissionSuccess({super.key, required this.onShown});

  final VoidCallback onShown;

  @override
  State<ApplicationSubmissionSuccess> createState() =>
      _ApplicationSubmissionSuccessState();
}

class _ApplicationSubmissionSuccessState
    extends State<ApplicationSubmissionSuccess>
    with SingleTickerProviderStateMixin {
  // Also times the message, so it must not be cut short by reduced motion.
  late final _shown = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _scale = Tween<double>(begin: 0.6, end: 1).animate(
    CurvedAnimation(
      parent: _shown,
      curve: const Interval(0, 0.2, curve: Curves.easeOutBack),
    ),
  );

  @override
  void initState() {
    super.initState();
    _shown
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) widget.onShown();
      })
      ..forward();
  }

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const icon = Icon(
      Icons.check_circle_rounded,
      size: 32,
      color: VoltareColors.burgundy,
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: VoltareColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (MediaQuery.disableAnimationsOf(context))
            icon
          else
            ScaleTransition(scale: _scale, child: icon),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              'Application submitted. Good luck!',
              textAlign: TextAlign.center,
              style: VoltareTheme.bodySans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: VoltareColors.burgundy,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Replaces the job list when it could not be loaded and nothing is cached.
class JobsLoadErrorCard extends ConsumerWidget {
  const JobsLoadErrorCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return EmptyStateCard(
      icon: Icons.cloud_off_rounded,
      title: 'Unable to load jobs',
      subtitle: 'Check your connection and try again.',
      actionLabel: 'Retry',
      onAction: () => ref.read(voltareDataProvider.notifier).refreshAll(),
    );
  }
}
