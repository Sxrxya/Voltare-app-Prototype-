import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../models/hr_analytics.dart';

/// Checked for colour-blind readers against white. Every chart also names its
/// parts in text.
const hrColors = {
  'selected': Color(0xFF17906F), 'rejected': Color(0xFFA62A48), 'backup': Color(0xFFBD7F12), 'completed': VoltareColors.maroon, 'pending': Color(0xFFD9D0CC),
};
const hrLabels = {'selected': 'Selected', 'rejected': 'Rejected', 'backup': 'Backup', 'completed': 'Completed', 'pending': 'Pending'};

String _share(int value, int total) => total == 0 ? '0%' : '${(value * 100 / total).toStringAsFixed(1)}%';

class HrCard extends StatelessWidget {
  const HrCard({super.key, required this.title, this.note, this.action, required this.child});
  final String title;
  final String? note;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: VoltareColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            if (action != null) action!,
          ]),
          if (note != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(note!, style: const TextStyle(fontSize: 12.5, color: VoltareColors.inkSecondary))),
          const SizedBox(height: 16),
          child,
        ]),
      );
}

class HrLegend extends StatelessWidget {
  const HrLegend(this.parts, {super.key});
  final Map<String, int?> parts;

  @override
  Widget build(BuildContext context) {
    final total = parts.values.fold<int>(0, (sum, value) => sum + (value ?? 0));
    return Wrap(spacing: 18, runSpacing: 8, children: [
      for (final MapEntry(:key, :value) in parts.entries)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: hrColors[key], borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 6),
          Flexible(child: Text(value == null ? hrLabels[key]! : '${hrLabels[key]} $value (${_share(value, total)})', style: const TextStyle(fontSize: 12.5))),
        ]),
    ]);
  }
}

/// One bar in parts, [fraction] of the width long. Pointing at a part, or
/// tapping it, tells its number.
class HrBar extends StatelessWidget {
  const HrBar(this.parts, {super.key, this.fraction = 1, this.height = 18});
  final Map<String, int> parts;
  final double fraction;
  final double height;

  @override
  Widget build(BuildContext context) {
    final total = parts.values.fold<int>(0, (sum, value) => sum + value);
    if (total == 0) return SizedBox(height: height);
    final shown = parts.entries.where((part) => part.value > 0).toList();
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: fraction.clamp(.01, 1),
        child: ClipRRect(
          borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
          child: SizedBox(
            height: height,
            child: Row(children: [
              for (final (i, part) in shown.indexed)
                Expanded(
                  flex: part.value,
                  child: Tooltip(
                    message: '${hrLabels[part.key]}: ${part.value} of $total (${_share(part.value, total)})',
                    triggerMode: TooltipTriggerMode.tap,
                    child: Container(margin: EdgeInsets.only(left: i == 0 ? 0 : 2), color: hrColors[part.key]),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Decisions per day, on one scale.
class HrActivityChart extends StatelessWidget {
  const HrActivityChart(this.days, {super.key});
  final List<HrDay> days;

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String label(String date) => '${int.parse(date.substring(8, 10))} ${_months[int.parse(date.substring(5, 7)) - 1]}';

  @override
  Widget build(BuildContext context) {
    int sum(HrDay day) => day.selected + day.rejected + day.backup;
    final most = days.map(sum).fold<int>(1, (a, b) => a > b ? a : b);
    const height = 150.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final day in days)
            Tooltip(
              triggerMode: TooltipTriggerMode.tap,
              message: '${label(day.date)}: ${sum(day)} decisions\nSelected ${day.selected} · Rejected ${day.rejected} · Backup ${day.backup}',
              child: SizedBox(
                width: 46,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (sum(day) == most) Text('$most', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                    child: Column(children: [
                      for (final (key, value) in [('backup', day.backup), ('rejected', day.rejected), ('selected', day.selected)])
                        if (value > 0) Container(width: 22, height: height * value / most, padding: const EdgeInsets.only(bottom: 2), color: Colors.white, child: ColoredBox(color: hrColors[key]!, child: const SizedBox.expand())),
                    ]),
                  ),
                  Container(height: 1, color: VoltareColors.border),
                  const SizedBox(height: 6),
                  Text(label(day.date), style: const TextStyle(fontSize: 11, color: VoltareColors.inkSecondary)),
                ]),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      const HrLegend({'selected': null, 'rejected': null, 'backup': null}),
    ]);
  }
}

/// A decision as an icon with its name.
class HrDecision extends StatelessWidget {
  const HrDecision(this.decision, {super.key});
  final String decision;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(switch (decision) {
          'selected' => Icons.check_circle_outline_rounded, 'rejected' => Icons.cancel_outlined, 'backup' => Icons.swap_horiz_rounded, _ => Icons.schedule_rounded,
        }, size: 16, color: decision == 'pending' ? VoltareColors.inkSecondary : hrColors[decision]),
        const SizedBox(width: 5),
        Text(hrLabels[decision] ?? decision),
      ]);
}
