import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

class CompetencyChart extends StatefulWidget {
  const CompetencyChart(this.title, this.labels, this.scores,
      {super.key, this.scale = 1});
  final String title;
  final List<String> labels;
  final Map scores;
  final int scale;
  @override
  State<CompetencyChart> createState() => _ChartState();
}

class _ChartState extends State<CompetencyChart> {
  int selected = 0;
  @override
  Widget build(BuildContext context) {
    final values = widget.labels
        .map((key) => (widget.scores[key] as num?)?.toDouble())
        .toList();
    final value = values[selected];
    final accent = Theme.of(context).colorScheme.primary;
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Text(widget.title,
                  style: Theme.of(context).textTheme.titleMedium),
              if (values.contains(null))
                const Text('Waiting for all five scores')
              else
                Semantics(
                    label: 'Tap a spoke to inspect a score',
                    child: GestureDetector(key:ValueKey(widget.title),
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (tap) {
                          final point =
                              tap.localPosition - const Offset(111, 111);
                          setState(() => selected = point.distance < 24
                              ? (selected + 1) % 5
                              : ((point.direction + math.pi / 2) *
                                          5 /
                                          (2 * math.pi))
                                      .round() %
                                  5);
                        },
                        child: TweenAnimationBuilder<double>(
                            key: ValueKey(selected),
                            duration: Duration(
                                milliseconds:
                                    MediaQuery.disableAnimationsOf(context)
                                        ? 0
                                        : 780),
                            tween: Tween(begin: .12, end: 1),
                            curve: Curves.easeOutCubic,
                            builder: (_, progress, child) => CustomPaint(
                                size: const Size.square(222),
                                painter: _Radar(values.cast<double>(), selected,
                                    accent, progress))))),
              AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                      '${widget.labels[selected]}  ·  ${value == null ? "—" : (value * widget.scale).toStringAsFixed(2)} / ${10 * widget.scale}',
                      key: ValueKey(selected),
                      style: TextStyle(
                          color: accent, fontWeight: FontWeight.bold))),
              Wrap(alignment: WrapAlignment.center, spacing: 5, children: [
                for (int i = 0; i < 5; i++)
                  ChoiceChip(
                      label: Text('${i + 1}  ${widget.labels[i]}'),
                      selected: i == selected,
                      onSelected: (_) => setState(() => selected = i))
              ])
            ])));
  }
}

class _Radar extends CustomPainter {
  _Radar(this.values, this.selected, this.color, this.progress);
  final List<double> values;
  final int selected;
  final Color color;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    Offset point(int i, double r) =>
        center + Offset.fromDirection(i * math.pi * 2 / 5 - math.pi / 2, r);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = color.withValues(alpha: .22);
    for (int n = 1; n <= 5; n++) {
      canvas.drawPath(
          Path()
            ..addPolygon(
                [for (int i = 0; i < 5; i++) point(i, n * 17.0)], true),
          line);
    }
    for (int i = 0; i < 5; i++) {
      canvas.drawLine(center, point(i, 85), line);
      final label = TextPainter(
          text: TextSpan(
              text: '${i + 1}',
              style: TextStyle(
                  color: color, fontWeight: FontWeight.bold, fontSize: 14)),
          textDirection: TextDirection.ltr)
        ..layout();
      label.paint(canvas, point(i, 99) - label.size.center(Offset.zero));
    }
    final points = [
      for (int i = 0; i < 5; i++) point(i, values[i] * 8.5 * progress)
    ];
    final shape = Path()..addPolygon(points, true);
    final bounds=Offset.zero & size;
    canvas.drawPath(shape,Paint()..shader=RadialGradient(colors:[
      color.withValues(alpha:.06),color.withValues(alpha:.36),
    ]).createShader(bounds));
    canvas.drawLine(center,points[selected],Paint()..strokeWidth=2..color=color.withValues(alpha:.6));
    canvas.drawPath(
        shape,
        line
          ..color = color
          ..strokeWidth = 2);
    for (int i = 0; i < 5; i++) {
      canvas.drawCircle(
          points[i], i == selected ? 6 : 3, Paint()..color = color);
    }
    canvas.drawCircle(points[selected], 10+20*progress,
        Paint()..style=PaintingStyle.stroke..strokeWidth=2..color=color.withValues(alpha:1-progress.clamp(0,1)));
    canvas.drawCircle(points[selected], 11,Paint()..color=color.withValues(alpha:.17));
    canvas.drawCircle(points[selected], 3,Paint()..color=Colors.white);
  }

  @override
  bool shouldRepaint(_Radar old) => true;
}
