import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../widgets/job_editor_sheet.dart';
import '../widgets/voltare_decor.dart';
import '../widgets/voltare_ui.dart';
import 'native_application_sheet.dart';

class JobDetailScreen extends ConsumerStatefulWidget {
  const JobDetailScreen({super.key, required this.jobIdOrRecordId});

  final String jobIdOrRecordId;

  @override
  ConsumerState<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends ConsumerState<JobDetailScreen> {
  bool _showSuccessScreen = false;

  JobRecord? _findJob(List<JobRecord> jobs) {
    for (final j in jobs) {
      if (j.wixRecordId == widget.jobIdOrRecordId ||
          j.jobId == widget.jobIdOrRecordId) {
        return j;
      }
    }
    return null;
  }

  Future<void> _openApplicationFormSheet(JobRecord job, AuthUser user) async {
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VoltareColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => NativeApplicationSheet(job: job, user: user),
    );
    if (submitted == true && mounted) {
      setState(() => _showSuccessScreen = true);
    }
  }

  Future<void> _launchFillout(JobRecord job) async {
    final launched = await ref
        .read(filloutAdapterProvider)
        .launchExternalForm(job.applyLink);
    if (!mounted) return;
    if (!launched) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open external Fillout URL.'),
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'External Fillout Form Opened',
          style: VoltareTheme.brandSerif(fontSize: 22),
        ),
        content: Text(
          'Once you submit the Fillout form for ${job.jobTitle}, tap Confirm to record it in your VOLTARE Applications tracker.',
          style: VoltareTheme.bodySans(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Later'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm Submission'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      try {
        await ref.read(voltareDataProvider.notifier).refreshAll();
        if (mounted) {
          setState(() => _showSuccessScreen = true);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString())),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final data = ref.watch(voltareDataProvider);
    final user = auth.user;
    final job = _findJob(data.jobs);

    if (_showSuccessScreen) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            if (context.canPop()) {
              context.pop('go_applications');
            } else {
              context.go('/candidate');
            }
          }
        },
        child: Scaffold(
          backgroundColor: VoltareColors.cream,
          body: VoltareAuthDecor(
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 24,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 150,
                        height: 150,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned(
                              top: 14,
                              left: 34,
                              child: Container(
                                width: 10,
                                height: 4,
                                color: const Color(0xFFC86475),
                              ),
                            ),
                            Positioned(
                              top: 10,
                              right: 36,
                              child: Container(
                                width: 6,
                                height: 12,
                                color: VoltareColors.maroon,
                              ),
                            ),
                            Positioned(
                              bottom: 18,
                              left: 24,
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFE09A6A),
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 16,
                              right: 26,
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFD48291),
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                            Container(
                              width: 96,
                              height: 96,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const LinearGradient(
                                  colors: [
                                    VoltareColors.maroonHighlight,
                                    VoltareColors.maroon,
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: VoltareColors.maroon
                                        .withValues(alpha: 0.3),
                                    blurRadius: 24,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.check_rounded,
                                size: 46,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Application Submitted!',
                        textAlign: TextAlign.center,
                        style: VoltareTheme.bodySans(
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Your application has been successfully submitted.',
                        textAlign: TextAlign.center,
                        style: VoltareTheme.bodySans(
                          fontSize: 14,
                          color: VoltareColors.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 28),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: () {
                              if (context.canPop()) {
                                context.pop('go_applications');
                              } else {
                                context.go('/candidate');
                              }
                            },
                            child: const Text('Go to My Applications'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: VoltareColors.cream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/');
            }
          },
        ),
        title: const Text('Job Details'),
        actions: [
          if (job != null)
            IconButton(
              tooltip: 'Share Role',
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                await Clipboard.setData(
                  ClipboardData(
                    text: '${job.jobTitle} at ${job.companyName} (${job.jobId})',
                  ),
                );
                if (!mounted) return;
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('Job link copied to clipboard!'),
                  ),
                );
              },
              icon: const Icon(Icons.share_outlined),
            ),
          if (job != null &&
              user != null &&
              (user.role == UserRole.superAdmin ||
                  user.role == UserRole.recruiter))
            IconButton(
              tooltip: 'Edit Role',
              onPressed: () => showJobEditorSheet(context, ref, existing: job),
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: job == null
          ? const Padding(
              padding: EdgeInsets.all(20),
              child: EmptyStateCard(
                icon: Icons.work_off_outlined,
                title: 'Role not found',
                subtitle: 'This role may have been archived or removed.',
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 780),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    job.jobTitle,
                                    style: VoltareTheme.bodySans(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                StatusReadout(
                                  status: job.isOpen ? 'Open' : 'Closed',
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${job.companyName} • ${job.location}',
                              style: VoltareTheme.bodySans(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: VoltareColors.inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                _PillMeta(
                                  icon: Icons.work_outline_rounded,
                                  text: job.jobType,
                                ),
                                _PillMeta(
                                  icon: Icons.schedule_rounded,
                                  text:
                                      'Posted ${formatShortDate(job.postedAt)}',
                                ),
                                if (job.compensation.isNotEmpty)
                                  _PillMeta(
                                    icon: Icons.payments_outlined,
                                    text: job.compensation,
                                  ),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 18),
                              child: Divider(),
                            ),
                            Text(
                              'About the Role',
                              style: VoltareTheme.bodySans(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              job.summary,
                              style: VoltareTheme.bodySans(
                                fontSize: 13.5,
                                height: 1.6,
                                color: VoltareColors.inkSecondary,
                              ),
                            ),
                            for (final section in job.sections) ...[
                              const SizedBox(height: 20),
                              Text(
                                section.heading,
                                style: VoltareTheme.bodySans(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 8),
                              for (final p in section.paragraphs)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Text(
                                    p,
                                    style: VoltareTheme.bodySans(
                                      fontSize: 13.5,
                                      height: 1.55,
                                      color: VoltareColors.inkSecondary,
                                    ),
                                  ),
                                ),
                              for (final b in section.bullets)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 9),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Icon(
                                        Icons.check_rounded,
                                        size: 16,
                                        color: VoltareColors.maroon,
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Text(
                                          b,
                                          style: VoltareTheme.bodySans(
                                            fontSize: 13.5,
                                            height: 1.45,
                                            color: VoltareColors.inkSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (user != null)
                  SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                      decoration: const BoxDecoration(
                        color: VoltareColors.cream,
                        border: Border(
                          top: BorderSide(color: VoltareColors.border),
                        ),
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 780),
                          child: user.role == UserRole.candidate
                              ? _buildCandidateCta(job, user, data.applications)
                              : _buildStaffCta(job),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildCandidateCta(
    JobRecord job,
    AuthUser user,
    List<ApplicationRecord> applications,
  ) {
    final existing = applications.where(
      (a) =>
          a.candidateId == user.id && !a.canReapply &&
          (a.wixJobRecordId == job.wixRecordId || a.jobId == job.jobId),
    );

    if (existing.isNotEmpty) {
      final app = existing.first;
      return VoltareCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.task_alt_rounded, color: VoltareColors.success),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Submitted ${formatShortDate(app.submittedAt)}',
                style: VoltareTheme.bodySans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            StatusReadout(status: app.applicationStatus.label),
          ],
        ),
      );
    }

    if (!job.isOpen) {
      return const VoltareCard(
        padding: EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.lock_outline_rounded, color: VoltareColors.danger),
            SizedBox(width: 10),
            Expanded(
              child: Text('Applications for this role are currently closed.'),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton(
          onPressed: () => _openApplicationFormSheet(job, user),
          child: const Text('Apply Now'),
        ),
        if (job.isApplyLinkValid && job.applyLink.isNotEmpty) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _launchFillout(job),
            icon: const Icon(Icons.open_in_new_rounded, size: 17),
            label: const Text('Apply via Fillout External Form'),
          ),
        ],
      ],
    );
  }

  Widget _buildStaffCta(JobRecord job) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => showJobEditorSheet(context, ref, existing: job),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit Role'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton.icon(
            onPressed: () => ref
                .read(voltareDataProvider.notifier)
                .toggleJobStatus(job.wixRecordId, !job.isOpen),
            icon: Icon(
              job.isOpen
                  ? Icons.pause_circle_outline_rounded
                  : Icons.check_circle_outline_rounded,
              size: 18,
            ),
            label: Text(job.isOpen ? 'Close Role' : 'Reopen Role'),
          ),
        ),
      ],
    );
  }
}

class _PillMeta extends StatelessWidget {
  const _PillMeta({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: VoltareColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: VoltareColors.maroon),
          const SizedBox(width: 7),
          Text(
            text,
            style: VoltareTheme.bodySans(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: VoltareColors.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
