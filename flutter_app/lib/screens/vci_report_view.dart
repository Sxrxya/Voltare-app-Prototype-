import 'vci_actions.dart';
import 'competency_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';

final liveVciProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, uid) async {
  final response = await ref.watch(dioClientProvider).raw.get<Map<String, dynamic>>('/api/vci');
  return response.data ?? const {};
});

/// Voltare Competency Index (VCI) Evaluation Report matching the updated HTML sheet.
class VciReportView extends ConsumerWidget {
  const VciReportView({super.key, required this.user});

  final AuthUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!AppConfig.demoMode) {
      return ref.watch(liveVciProvider(user.id)).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(child: TextButton(
          onPressed: () => ref.invalidate(liveVciProvider(user.id)),
          child: const Text('Could not open VCI report. Retry'),
        )),
        data: (value) {
          final report = value['report'];
          if (value['status'] != 'available' || report is! Map<String, dynamic>) {
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text('Voltare Competency Index',style:Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height:16),
                if(value['requested']==true) Text('Assessment requested · ${value['requestStatus']??'Pending'}')
                else if(value['status']=='pending') ...[
                  const Text('Request an assessment or ask the team to release an existing report.'),
                  const SizedBox(height:16),
                  VciRequestButton(ref.read(dioClientProvider).raw,()=>ref.invalidate(liveVciProvider(user.id)),initial:true),
                ] else const Text('Your report needs a verified match. Contact recruitment.'),
                TextButton(onPressed:()=>ref.invalidate(liveVciProvider(user.id)),child:const Text('Refresh status'))
              ],
            );
          }
          final scores=report['scores'] as Map;
          final date=DateTime.tryParse(value['reviewAfter']??'');
          return RefreshIndicator(onRefresh:()async{ref.invalidate(liveVciProvider(user.id));await ref.read(liveVciProvider(user.id).future);},child:ListView(
            physics:const AlwaysScrollableScrollPhysics(),
            padding:const EdgeInsets.all(16),children:[
             _VciCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              const _VciSectionHeader('CANDIDATE PERFORMANCE'),
              Text(user.fullName),SelectableText(value['candidateId']??''),
              Text([user.collegeName,user.department,user.degree].whereType<String>().join(' · ')),
              for(final item in const {'assessment':'Assessment / 40','weightedMatrix':'Screening & interview / 60','final':'Final / 100','core':'Behaviour / 50','test':'Scaled assessment / 50','aggregate':'Report aggregate / 100','composite':'Profile / 100'}.entries)
                _VciMetaRow(item.value, (report[item.key] as num?)?.toStringAsFixed(2)??'—'),
             ])),
             CompetencyChart('Behavioural competencies',const ['Professionalism','Communication','Reasoning','Aptitude','Leadership'],scores),
             CompetencyChart('Profile competencies',const ['Skills','Academic','Projects','Experience','Role Fit'],scores,scale:2),
             for(final section in const {'remarks':'Evaluator remarks','strengths':'Strengths','improvements':'Areas for improvement'}.entries)
               if((value['feedback']?[section.key]??'').toString().trim().isNotEmpty)
                 _VciCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                   _VciSectionHeader(section.value),Text(value['feedback'][section.key])])),
             OutlinedButton.icon(icon:const Icon(Icons.download),label:const Text('Download VCI PDF'),
               onPressed:()=>downloadVci(context,value['candidateId'],report,value['feedback'],value['releasedAt'])),
             for(final old in value['history'] as List? ?? [])
               ExpansionTile(title:Text('Previous report · ${old['vciReleasedAt'].toString().split('T').first}'),
                 children:[
                   for(final entry in (old['report']['scores'] as Map).entries)
                     _VciMetaRow(entry.key,'${entry.value} → ${scores[entry.key]??"—"}'),
                   TextButton(onPressed:()=>downloadVci(context,value['candidateId'],old['report'],old['feedback'],old['vciReleasedAt']),child:const Text('Download previous PDF'))]),
             if(value['requested']==true)Text('Review requested · ${value['requestStatus']??"Pending"}')
             else if(date!=null && !date.isAfter(DateTime.now()))
               VciRequestButton(ref.read(dioClientProvider).raw,()=>ref.invalidate(liveVciProvider(user.id)),initial:false)
             else Text(date==null?'Review date awaiting confirmation':'Review available ${date.toLocal().toString().split(" ").first}')
            ]));
        },
      );
    }
    if (!user.hasCompletedVci) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 74,
                  height: 74,
                  decoration: const BoxDecoration(
                    color: VoltareColors.maroonSoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.verified_user_outlined,
                    size: 34,
                    color: VoltareColors.maroon,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'VCI Not Available Yet',
                  textAlign: TextAlign.center,
                  style: VoltareTheme.bodySans(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Complete your Voltare Competency Assessment to unlock your VCI score and interview evaluation report.',
                  textAlign: TextAlign.center,
                  style: VoltareTheme.bodySans(
                    fontSize: 13,
                    height: 1.5,
                    color: VoltareColors.inkSecondary,
                  ),
                ),
                if (AppConfig.demoMode) ...[
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: () =>
                        ref.read(authProvider.notifier).toggleVciAssessment(),
                    child: const Text('Simulate Completed Assessment'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return _buildReport(VciReport.forUser(user));
  }

  Widget _buildReport(VciReport report) {
    final gridCompetencies =
        report.competencies.where((c) => !c.fullWidth).toList();
    final wideCompetencies =
        report.competencies.where((c) => c.fullWidth).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        // 1. CANDIDATE INFORMATION
        _VciCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _VciSectionHeader('CANDIDATE INFORMATION'),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: VoltareColors.maroon,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: Text(
                        report.initials,
                        style: VoltareTheme.brandSerif(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          report.candidateName,
                          style: VoltareTheme.brandSerif(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            color: VoltareColors.ink,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          report.targetRole,
                          style: VoltareTheme.brandSerif(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: VoltareColors.vciMutedText,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _VciMetaRow('COLLEGE', report.college),
              const SizedBox(height: 6),
              _VciMetaRow('DEPARTMENT', report.department),
              const SizedBox(height: 6),
              _VciMetaRow('DEGREE', report.degree),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. PERFORMANCE SUMMARY
        _VciCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _VciSectionHeader('PERFORMANCE SUMMARY'),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'DIMENSION',
                      style: VoltareTheme.brandSerif(
                        fontSize: 11,
                        color: VoltareColors.vciMutedText,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 34,
                    child: Text(
                      'WT.',
                      textAlign: TextAlign.center,
                      style: VoltareTheme.brandSerif(
                        fontSize: 11,
                        color: VoltareColors.vciMutedText,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 60,
                    child: Text(
                      'SCORE',
                      textAlign: TextAlign.right,
                      style: VoltareTheme.brandSerif(
                        fontSize: 11,
                        color: VoltareColors.vciMutedText,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Divider(color: Color(0xFFF1EAE6)),
              for (final dim in report.dimensions) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              dim.name,
                              style: VoltareTheme.brandSerif(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: VoltareColors.ink,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 34,
                            child: Text(
                              '${dim.weightPercent}%',
                              textAlign: TextAlign.center,
                              style: VoltareTheme.brandSerif(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: VoltareColors.vciMutedText,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 60,
                            child: Text.rich(
                              TextSpan(
                                text: '${dim.score} ',
                                style: VoltareTheme.brandSerif(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: VoltareColors.maroon,
                                  letterSpacing: 0.1,
                                ),
                                children: [
                                  TextSpan(
                                    text: '/${dim.maxScore.toInt()}',
                                    style: VoltareTheme.brandSerif(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: VoltareColors.vciMutedText,
                                      letterSpacing: 0,
                                    ),
                                  ),
                                ],
                              ),
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      _VciGradientBar(fraction: dim.fraction),
                    ],
                  ),
                ),
                const Divider(color: Color(0xFFF3ECE8)),
              ],
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                decoration: BoxDecoration(
                  color: VoltareColors.vciCompositeBg,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: const Color(0xFFE8DFD9)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Weighted Composite Score',
                        style: VoltareTheme.brandSerif(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: VoltareColors.ink,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text.rich(
                      TextSpan(
                        text: '${report.compositeScore} ',
                        style: VoltareTheme.brandSerif(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: VoltareColors.maroon,
                          letterSpacing: 0.1,
                        ),
                        children: [
                          TextSpan(
                            text: '/100',
                            style: VoltareTheme.brandSerif(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: VoltareColors.vciMutedText,
                              letterSpacing: 0,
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
        const SizedBox(height: 14),

        // 3. COMPETENCY BREAKDOWN
        _VciCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _VciSectionHeader('COMPETENCY BREAKDOWN'),
              GridView.builder(
                itemCount: gridCompetencies.length,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  mainAxisExtent: 132,
                ),
                itemBuilder: (ctx, idx) =>
                    _VciCompetencyTile(item: gridCompetencies[idx]),
              ),
              for (final wide in wideCompetencies) ...[
                const SizedBox(height: 10),
                _VciCompetencyTile(item: wide),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 4. LATEST INTERVIEW EVALUATION
        _VciCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _VciSectionHeader('LATEST INTERVIEW EVALUATION'),
              _VciEvalRow('Evaluator', report.evaluatorName),
              _VciEvalRow('Evaluation Date', report.evaluationDate),
              _VciEvalRow('Evaluation ID', report.evaluationId),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 5. EVALUATOR REMARKS
        _VciCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _VciSectionHeader('EVALUATOR REMARKS'),
              Text(
                report.remarks,
                style: VoltareTheme.brandSerif(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  fontStyle: FontStyle.italic,
                  color: VoltareColors.vciMutedText,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VciCard extends StatelessWidget {
  const _VciCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: VoltareColors.border),
      ),
      child: child,
    );
  }
}

class _VciSectionHeader extends StatelessWidget {
  const _VciSectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: VoltareTheme.brandSerif(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: VoltareColors.maroon,
            letterSpacing: 1.3,
          ),
        ),
        const SizedBox(height: 10),
        const Divider(color: Color(0xFFEAE1DC)),
        const SizedBox(height: 14),
      ],
    );
  }
}

class _VciMetaRow extends StatelessWidget {
  const _VciMetaRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: VoltareTheme.brandSerif(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: VoltareColors.vciMutedText,
              letterSpacing: 0.7,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: VoltareTheme.brandSerif(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: VoltareColors.ink,
              letterSpacing: 0.1,
            ),
          ),
        ),
      ],
    );
  }
}

class _VciGradientBar extends StatelessWidget {
  const _VciGradientBar({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: 7,
        child: LayoutBuilder(
          builder: (ctx, c) => Stack(
            children: [
              Container(color: VoltareColors.vciBarTrack),
              Container(
                width: c.maxWidth * fraction,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      VoltareColors.maroonDark,
                      Color(0xFF861D31),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VciCompetencyTile extends StatelessWidget {
  const _VciCompetencyTile({required this.item});

  final VciCompetencyScore item;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
      decoration: BoxDecoration(
        color: VoltareColors.vciCardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: VoltareColors.vciBorder),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            item.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: VoltareTheme.brandSerif(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF5C5052),
              letterSpacing: 0.1,
            ),
          ),
          Column(
            children: [
              Text(
                item.score.toStringAsFixed(1),
                style: VoltareTheme.brandSerif(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: VoltareColors.maroon,
                  letterSpacing: 0.1,
                ),
              ),
              Text(
                '/${item.maxScore.toInt()}',
                style: VoltareTheme.brandSerif(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: VoltareColors.vciMutedText,
                  letterSpacing: 0,
                ),
              ),
              const SizedBox(height: 8),
              _VciGradientBar(fraction: item.fraction),
            ],
          ),
        ],
      ),
    );
  }
}

class _VciEvalRow extends StatelessWidget {
  const _VciEvalRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: VoltareTheme.brandSerif(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: VoltareColors.vciMutedText,
                letterSpacing: 0.1,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: VoltareTheme.brandSerif(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: VoltareColors.ink,
                letterSpacing: 0.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
