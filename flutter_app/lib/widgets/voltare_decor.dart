import 'package:material_ui/material_ui.dart';
import '../core/theme/voltare_theme.dart';

/// Decorative organic top-right rose blob & bottom subtle wave matching `.bg-decor`
/// in the VOLTARE mobile prototype.
class VoltareAuthDecor extends StatelessWidget {
  const VoltareAuthDecor({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: -60,
          right: -55,
          child: IgnorePointer(
            child: Container(
              width: 210,
              height: 210,
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(120),
                  topRight: Radius.circular(88),
                  bottomLeft: Radius.circular(130),
                  bottomRight: Radius.circular(80),
                ),
                gradient: RadialGradient(
                  center: const Alignment(-0.2, -0.2),
                  colors: [
                    const Color(0xFFD4A3AD).withValues(alpha: 0.32),
                    VoltareColors.maroonSoft.withValues(alpha: 0.08),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -85,
          left: -40,
          right: -40,
          child: IgnorePointer(
            child: Container(
              height: 180,
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.elliptical(340, 150),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    VoltareColors.maroon.withValues(alpha: 0.06),
                    VoltareColors.maroon.withValues(alpha: 0.02),
                  ],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
