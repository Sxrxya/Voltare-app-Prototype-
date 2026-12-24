import 'package:material_ui/material_ui.dart';
import '../core/theme/voltare_theme.dart';

/// The official VOLTARE symbol, extracted from the launcher icon artwork
/// (`voltare_app_icon.png`) and tinted with [color].
class VoltareSymbol extends StatelessWidget {
  const VoltareSymbol({super.key, this.height, required this.color});

  final double? height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/voltare_symbol.png',
      height: height,
      fit: BoxFit.contain,
      color: color,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Voltare',
    );
  }
}

/// Exact VOLTARE winged emblem rendered via CustomPainter matching `#voltare-wings`
/// from the updated HTML prototype (viewBox 0 0 200 185).
class VoltareWingedLogo extends StatelessWidget {
  const VoltareWingedLogo({
    super.key,
    this.width = 48,
    this.height = 44,
    this.lightOnMaroon = false,
  });

  final double width;
  final double height;
  final bool lightOnMaroon;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'VOLTARE winged emblem',
      child: CustomPaint(
        size: Size(width, height),
        painter: _VoltareWingPainter(lightOnMaroon: lightOnMaroon),
      ),
    );
  }
}

class _VoltareWingPainter extends CustomPainter {
  const _VoltareWingPainter({required this.lightOnMaroon});

  final bool lightOnMaroon;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 200.0;
    final sy = size.height / 185.0;

    // Exact path from <symbol id="voltare-wings" viewBox="0 0 200 185">
    final path = Path()
      ..moveTo(100 * sx, 172 * sy)
      ..cubicTo(85 * sx, 159 * sy, 69 * sx, 144 * sy, 55 * sx, 125 * sy)
      ..lineTo(82 * sx, 128 * sy)
      ..cubicTo(61 * sx, 121 * sy, 43 * sx, 111 * sy, 33 * sx, 93 * sy)
      ..cubicTo(24 * sx, 78 * sy, 19 * sx, 63 * sy, 14 * sx, 48 * sy)
      ..cubicTo(28 * sx, 57 * sy, 42 * sx, 66 * sy, 56 * sx, 74 * sy)
      ..cubicTo(38 * sx, 61 * sy, 24 * sx, 47 * sy, 12 * sx, 31 * sy)
      ..cubicTo(8 * sx, 19 * sy, 8 * sx, 9 * sy, 10 * sx, 2 * sy)
      ..cubicTo(25 * sx, 27 * sy, 45 * sx, 53 * sy, 69 * sx, 78 * sy)
      ..cubicTo(83 * sx, 92 * sy, 98 * sx, 107 * sy, 104 * sx, 123 * sy)
      ..cubicTo(106 * sx, 129 * sy, 105 * sx, 135 * sy, 101 * sx, 139 * sy)
      ..cubicTo(112 * sx, 130 * sy, 120 * sx, 116 * sy, 119 * sx, 101 * sy)
      ..cubicTo(119 * sx, 96 * sy, 117 * sx, 92 * sy, 115 * sx, 88 * sy)
      ..cubicTo(139 * sx, 66 * sy, 164 * sx, 38 * sy, 190 * sx, 2 * sy)
      ..cubicTo(192 * sx, 10 * sy, 192 * sx, 21 * sy, 188 * sx, 33 * sy)
      ..cubicTo(176 * sx, 49 * sy, 162 * sx, 63 * sy, 144 * sx, 76 * sy)
      ..cubicTo(158 * sx, 68 * sy, 172 * sx, 59 * sy, 186 * sx, 50 * sy)
      ..cubicTo(181 * sx, 65 * sy, 176 * sx, 80 * sy, 167 * sx, 95 * sy)
      ..cubicTo(157 * sx, 112 * sy, 139 * sx, 122 * sy, 118 * sx, 128 * sy)
      ..lineTo(145 * sx, 125 * sy)
      ..cubicTo(131 * sx, 144 * sy, 115 * sx, 159 * sy, 100 * sx, 172 * sy)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = lightOnMaroon ? Colors.white : VoltareColors.maroon
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _VoltareWingPainter oldDelegate) {
    return oldDelegate.lightOnMaroon != lightOnMaroon;
  }
}
