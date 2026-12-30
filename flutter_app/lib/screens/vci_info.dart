part of 'vci_report_view.dart';

/// The small (i) beside a competency.
class VciInfoButton extends StatelessWidget {
  const VciInfoButton(this.competency, this.label, this.score, {super.key});

  final String competency;
  final String label;

  /// Out of 10, as assessed.
  final num? score;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'About $label',
        icon: const Icon(Icons.info_outline_rounded, size: 18),
        color: VoltareColors.maroon,
        visualDensity: VisualDensity.standard,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        onPressed: () => showVciInfo(context, competency, label, score),
      );
}

/// A sheet from below on phones, a dialog on wider screens.
Future<void> showVciInfo(BuildContext context, String competency, String label, num? score) {
  final guide = vciGuides[competency];
  if (guide == null) return Future.value();
  final body = _VciInfo(guide, label, score);
  if (MediaQuery.sizeOf(context).width >= 700) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: body),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => body,
  );
}

class _VciInfo extends StatelessWidget {
  const _VciInfo(this.guide, this.label, this.score);

  final VciGuide guide;
  final String label;
  final num? score;

  @override
  Widget build(BuildContext context) {
    final mine = guide.bandFor(score);
    const muted = TextStyle(fontSize: 12.5, color: VoltareColors.inkSecondary);
    Widget title(String text) => Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 8),
          child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, color: VoltareColors.ink)),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Semantics(header: true, child: Text(label, style: VoltareTheme.brandSerif(fontSize: 20, letterSpacing: .2)))),
          IconButton(tooltip: 'Close', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
        ]),
        Text(guide.definition, style: const TextStyle(height: 1.45)),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: VoltareColors.vciCardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: VoltareColors.vciBorder)),
          child: Wrap(spacing: 26, runSpacing: 12, children: [
            for (final (name, value) in [
              ('Your score', '${vciNumber(score)} / 10'),
              if (guide.weighted) ('Counts in your composite', '${vciNumber(score == null ? null : score! * 2)} / 20'),
              ('Category', mine?.name ?? 'Not scored yet'),
            ])
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: muted),
                const SizedBox(height: 2),
                Text(value, style: VoltareTheme.brandSerif(fontSize: 18, letterSpacing: .1)),
              ]),
          ]),
        ),
        title('What is assessed'),
        for (final item in guide.assessed) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('•  $item')),
        title(guide.weighted ? 'How to read it (maximum 10, weight 20%)' : 'How to read it (maximum 10)'),
        for (final band in guide.bands)
          Semantics(
            selected: band == mine,
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: band == mine ? VoltareColors.maroonSoft : null,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: band == mine ? VoltareColors.maroon : VoltareColors.vciBorder),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 58, child: Text(band.range, style: const TextStyle(fontWeight: FontWeight.w700, color: VoltareColors.maroon))),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(band.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (band.note != null) Text(band.note!, style: muted),
                ])),
                if (band == mine) const Text('You', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: VoltareColors.maroon)),
              ]),
            ),
          ),
        if (guide.weighted)
          const Text('Each profile competency is scored out of 10 and doubled, so the five together make a score out of 100.', style: muted),
      ]),
    );
  }
}

/// How the report is made and what it does and does not mean.
class VciMethodology extends StatelessWidget {
  const VciMethodology({super.key});

  @override
  Widget build(BuildContext context) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: VoltareColors.border)),
        child: Material(
          type: MaterialType.transparency,
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: const Icon(Icons.menu_book_outlined, color: VoltareColors.maroon),
            title: Text('Understanding Your VCI Report', style: VoltareTheme.brandSerif(fontSize: 16, letterSpacing: .1)),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (title, text) in vciMethodology)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(text, style: const TextStyle(height: 1.45, color: VoltareColors.inkSecondary)),
                  ]),
                ),
            ],
          ),
        ),
      );
}
