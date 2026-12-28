import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import 'notifications_sheet.dart';
import 'vci_report_view.dart';
import '../widgets/account_actions.dart';
import '../widgets/candidate_id_card.dart';

/// Max resume size accepted by the backend (`POST /api/resumes/upload`).
const int _maxResumeBytes = 5 * 1024 * 1024;

void _showSnack(BuildContext context, String message, {SnackBarAction? action}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), action: action));
}

/// Picks an image and uploads it through [AuthNotifier.uploadProfilePicture].
/// Shared by the profile header and the Edit Profile screen.
Future<void> pickAndUploadProfilePhoto(BuildContext context, WidgetRef ref) async {
  if (AppConfig.demoMode || !AppConfig.hasBackendUrl) {
    _showSnack(context, 'Photo uploads need the live Voltare backend.');
    return;
  }
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
    withData: true,
  );
  if (picked == null || picked.files.isEmpty) return;
  final f = picked.files.first;
  final bytes = f.bytes;
  if (bytes == null) return;
  final ext = (f.extension ?? 'jpg').toLowerCase();
  final mime = ext == 'png'
      ? 'image/png'
      : ext == 'webp'
          ? 'image/webp'
          : 'image/jpeg';
  try {
    await ref.read(authProvider.notifier).uploadProfilePicture(
          fileName: f.name,
          mimeType: mime,
          bytes: bytes,
        );
    if (context.mounted) _showSnack(context, 'Profile photo updated.');
  } catch (_) {
    if (context.mounted) _showSnack(context, 'Could not update your photo. Please try again.');
  }
}

enum _VciStatus { completed, pending, checking, unknown }

class CandidateProfileScreen extends ConsumerStatefulWidget {
  const CandidateProfileScreen({super.key, this.onOpenApplications});

  final VoidCallback? onOpenApplications;

  @override
  ConsumerState<CandidateProfileScreen> createState() =>
      _CandidateProfileScreenState();
}

class _CandidateProfileScreenState
    extends ConsumerState<CandidateProfileScreen> {
  bool _photoBusy = false;
  bool _resumeBusy = false;

  Future<void> _runBusy(
    void Function(bool) setBusy,
    Future<void> Function() action,
  ) async {
    setState(() => setBusy(true));
    try {
      await action();
    } finally {
      if (mounted) setState(() => setBusy(false));
    }
  }

  // ---------------------------------------------------------------- actions

  void _openApplications() {
    if (widget.onOpenApplications != null) {
      widget.onOpenApplications!();
    } else if (context.canPop()) {
      context.pop('go_applications');
    } else {
      context.go('/candidate/applications');
    }
  }

  void _openVciReport() {
    if (context.canPop()) {
      context.pop('go_vci');
    } else {
      context.go('/candidate');
    }
  }

  Future<void> _uploadResume() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final f = picked.files.first;
    final bytes = f.bytes;
    if (bytes == null || !mounted) return;
    if (bytes.length > _maxResumeBytes) {
      _showSnack(context, 'Resume must be a PDF of 5 MB or less.');
      return;
    }
    await _runBusy((v) => _resumeBusy = v, () async {
      try {
        await ref.read(authProvider.notifier).uploadResume(
              fileName: f.name,
              mimeType: 'application/pdf',
              bytes: bytes,
            );
        if (mounted) _showSnack(context, 'Uploaded ${f.name}.');
      } catch (_) {
        if (mounted) _showSnack(context, 'Could not upload your resume. Please try again.');
      }
    });
  }

  Future<void> _downloadResume(AuthUser user) async {
    final resumeId = user.resumeId;
    if (resumeId == null) return;
    await _runBusy((v) => _resumeBusy = v, () async {
      try {
        final record =
            await ref.read(voltareRepositoryProvider).fetchResume(resumeId);
        if (record == null || record.contentBase64.isEmpty) {
          if (mounted) _showSnack(context, 'Your resume is unavailable right now.');
          return;
        }
        final savedPath = await FilePicker.platform.saveFile(
          dialogTitle: 'Save resume',
          fileName: user.resumeName ?? record.fileName,
          bytes: base64Decode(record.contentBase64),
        );
        if (savedPath != null && mounted) _showSnack(context, 'Resume saved.');
      } on UnimplementedError {
        if (mounted) _showSnack(context, 'Resume download is available in the mobile app.');
      } catch (_) {
        if (mounted) _showSnack(context, 'Could not download your resume. Please try again.');
      }
    });
  }

  Future<void> _onResumeTap(AuthUser user) async {
    if (_resumeBusy) return;
    if (user.resumeId == null) {
      await _uploadResume();
      return;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  user.resumeName ?? 'Resume',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: VoltareTheme.bodySans(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: VoltareColors.ink,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.download_rounded, color: VoltareColors.maroon),
                title: const Text('Download resume'),
                onTap: () => Navigator.pop(sheetContext, 'download'),
              ),
              ListTile(
                leading: const Icon(Icons.upload_file_rounded, color: VoltareColors.maroon),
                title: const Text('Replace with a new PDF'),
                onTap: () => Navigator.pop(sheetContext, 'replace'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'download') await _downloadResume(user);
    if (choice == 'replace') await _uploadResume();
  }

  Future<void> _openLinkedIn(AuthUser user) async {
    final raw = (user.linkedinUrl ?? '').trim();
    if (raw.isEmpty) {
      _showSnack(
        context,
        'No LinkedIn URL saved yet.',
        action: SnackBarAction(
          label: 'Add',
          onPressed: () => context.push('/candidate/edit-profile'),
        ),
      );
      return;
    }
    final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
    final valid = uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
    final opened = valid &&
        await launchUrl(uri, mode: LaunchMode.externalApplication)
            .catchError((_) => false);
    if (!opened && mounted) {
      _showSnack(context, 'Could not open your LinkedIn profile. Check the URL in Edit Profile.');
    }
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will need to sign in again to access your profile.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: VoltareColors.danger),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(authProvider.notifier).signOut();
    }
  }

  Widget _identityCard(AuthUser user) {
    final identity = ref.watch(candidateIdentityProvider(user.id));
    void reload() => ref.invalidate(candidateIdentityProvider(user.id));
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: CandidateIdCard(
            data: identity.valueOrNull,
            failed: identity.hasError,
            onRetry: reload,
            onVerifyEmail: () async {
              final message = await ref.read(authProvider.notifier).sendCandidateVerification();
              if (!mounted) return;
              _showSnack(context, message);
              reload();
            },
            onCorrection: _requestCorrection,
          ),
        ),
      ),
    );
  }

  Future<void> _requestCorrection() async {
    var details = '';
    final send = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Request a correction'),
        content: TextField(
          maxLength: 500,
          maxLines: 4,
          autofocus: true,
          onChanged: (value) => details = value.trim(),
          decoration: const InputDecoration(
            hintText: 'What is wrong, and what is correct? For example your registration number, degree or department.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Send for review')),
        ],
      ),
    );
    if (send != true || !mounted) return;
    if (details.length < 5) {
      _showSnack(context, 'Provide more details.');
      return;
    }
    try {
      await ref.read(dioClientProvider).raw.post('/api/identity/corrections', data: {'details': details});
      if (mounted) _showSnack(context, 'Request sent to recruitment.');
    } catch (_) {
      if (mounted) _showSnack(context, 'Unable to send your request. Try again.');
    }
  }

  // ---------------------------------------------------------------- VCI

  _VciStatus _vciStatus(AuthUser user) {
    // Demo mode has no backend; the seeded DemoDatabase user is the source.
    if (AppConfig.demoMode) {
      return user.hasCompletedVci ? _VciStatus.completed : _VciStatus.pending;
    }
    // Production: Teable `has_completed_vci`, served by GET /api/vci.
    return ref.watch(liveVciProvider(user.id)).when(
          loading: () => _VciStatus.checking,
          error: (_, __) => _VciStatus.unknown,
          data: (value) => switch (value['status']) {
            'pending' || 'id_review' || 'verify_email' || 'details_required' => _VciStatus.pending,
            // 'unavailable' = assessment completed, report not yet released.
            'available' || 'unavailable' => _VciStatus.completed,
            _ => _VciStatus.unknown,
          },
        );
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    if (user == null) return const SizedBox.shrink();
    final vci = _vciStatus(user);
    final linkedin = (user.linkedinUrl ?? '').trim();

    return Scaffold(
      backgroundColor: VoltareColors.cream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/candidate');
            }
          },
        ),
        title: const Text('My Profile'),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _ProfileHeader(
              user: user,
              photoBusy: _photoBusy,
              onEditPhoto: () => _runBusy(
                (v) => _photoBusy = v,
                () => pickAndUploadProfilePhoto(context, ref),
              ),
            ),
            if (!AppConfig.demoMode) _identityCard(user),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _SettingsCard(
                    children: [
                      _ProfileMenuRow(
                        icon: Icons.assignment_outlined,
                        title: 'My Applications',
                        onTap: _openApplications,
                      ),
                      _ProfileMenuRow(
                        icon: Icons.edit_outlined,
                        title: 'Edit Profile',
                        onTap: () => context.push('/candidate/edit-profile'),
                      ),
                      _ProfileMenuRow(
                        icon: Icons.notifications_none_rounded,
                        title: 'Notifications',
                        onTap: () => showNotificationsSheet(context, ref),
                      ),
                      _ProfileMenuRow(
                        icon: Icons.description_outlined,
                        title: 'Resume',
                        subtitle: user.resumeName ?? 'Upload your resume (PDF, max 5 MB)',
                        trailing: _resumeBusy ? const _RowSpinner() : null,
                        onTap: () => _onResumeTap(user),
                      ),
                      _ProfileMenuRow(
                        icon: Icons.link_rounded,
                        title: 'LinkedIn Profile',
                        subtitle: linkedin.isEmpty
                            ? 'Not added yet'
                            : linkedin.replaceFirst(RegExp(r'^https?://(www\.)?'), ''),
                        trailing: linkedin.isEmpty
                            ? null
                            : const Icon(
                                Icons.open_in_new_rounded,
                                size: 18,
                                color: VoltareColors.inkMuted,
                              ),
                        onTap: () => _openLinkedIn(user),
                      ),
                      _ProfileMenuRow(
                        icon: Icons.verified_outlined,
                        title: 'VCI Assessment',
                        trailing: _VciStatusPill(status: vci),
                        showDivider: false,
                        onTap: vci == _VciStatus.unknown && !AppConfig.demoMode
                            ? () => ref.invalidate(liveVciProvider(user.id))
                            : _openVciReport,
                      ),
                      _ProfileMenuRow(
                        icon: Icons.support_agent_rounded,
                        title: 'Help & Support',
                        onTap: () => contactAdministrator(
                          context,
                          subject: 'Candidate support',
                          body: 'Account email: ${user.email}\n\n',
                        ),
                      ),
                      _ProfileMenuRow(
                        icon: Icons.logout_rounded,
                        title: 'Logout',
                        isDanger: true,
                        onTap: _confirmLogout,
                      ),
                      _ProfileMenuRow(
                        icon: Icons.delete_outline_rounded,
                        title: 'Delete Account',
                        isDanger: true,
                        showDivider: false,
                        onTap: () => showDeleteAccountDialog(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const PolicyLinks(),
          ],
        ),
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.user,
    required this.photoBusy,
    required this.onEditPhoto,
  });

  final AuthUser user;
  final bool photoBusy;
  final VoidCallback onEditPhoto;

  @override
  Widget build(BuildContext context) {
    final picUrl = user.profilePicUrl ?? '';
    const placeholder = Icon(
      Icons.person_rounded,
      size: 48,
      color: Color(0xFF9E7E84),
    );

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [VoltareColors.maroonHeroStart, VoltareColors.cream],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        child: Column(
          children: [
            Semantics(
              button: true,
              label: 'Change profile photo',
              child: GestureDetector(
                onTap: photoBusy ? null : onEditPhoto,
                child: SizedBox(
                  width: 96,
                  height: 96,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: VoltareColors.maroonSoft,
                          border: Border.all(color: Colors.white, width: 4),
                          boxShadow: [
                            BoxShadow(
                              color: VoltareColors.maroon.withValues(alpha: 0.14),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: picUrl.isNotEmpty
                              ? Image.network(
                                  picUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => placeholder,
                                )
                              : placeholder,
                        ),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 2,
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: VoltareColors.maroon,
                            border: Border.all(color: Colors.white, width: 2.5),
                          ),
                          child: photoBusy
                              ? const Padding(
                                  padding: EdgeInsets.all(7),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.photo_camera_outlined,
                                  size: 15,
                                  color: Colors.white,
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              user.fullName,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: VoltareTheme.bodySans(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: VoltareColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              user.email,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VoltareTheme.bodySans(
                fontSize: 13.5,
                color: VoltareColors.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CandidateEditProfileScreen extends ConsumerStatefulWidget {
  const CandidateEditProfileScreen({super.key});

  @override
  ConsumerState<CandidateEditProfileScreen> createState() =>
      _CandidateEditProfileScreenState();
}

class _CandidateEditProfileScreenState
    extends ConsumerState<CandidateEditProfileScreen> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _collegeCtrl = TextEditingController();
  final _deptCtrl = TextEditingController();
  final _linkedinCtrl = TextEditingController();
  final _skillsCtrl = TextEditingController();
  bool _saving = false;
  String? _seededId;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _collegeCtrl.dispose();
    _deptCtrl.dispose();
    _linkedinCtrl.dispose();
    _skillsCtrl.dispose();
    super.dispose();
  }

  void _seed(AuthUser u) {
    if (_seededId == u.id) return;
    _seededId = u.id;
    _nameCtrl.text = u.fullName;
    _emailCtrl.text = u.email;
    _phoneCtrl.text = u.phone;
    _collegeCtrl.text = u.collegeName ?? '';
    _deptCtrl.text = u.department ?? '';
    _linkedinCtrl.text = u.linkedinUrl ?? '';
    _skillsCtrl.text = u.skills ?? '';
  }

  Future<void> _save(AuthUser user) async {
    setState(() => _saving = true);
    try {
      await ref.read(authProvider.notifier).updateProfile(
            user.copyWith(
              fullName: _nameCtrl.text.trim(),
              phone: _phoneCtrl.text.trim(),
              collegeName: _collegeCtrl.text.trim(),
              department: _deptCtrl.text.trim(),
              linkedinUrl: _linkedinCtrl.text.trim(),
              skills: _skillsCtrl.text.trim(),
            ),
          );
      if (mounted) {
        final sync = ref.read(voltareRepositoryProvider).lastMasterSync;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
          sync == 'review'
              ? 'Profile saved. Your name and department are part of your recruitment record, so recruitment confirms that change.'
              : sync == 'pending'
                  ? 'Profile saved. Your recruitment record will update shortly.'
                  : 'Profile updated successfully!')));
        if (context.canPop()) context.pop();
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    if (user == null) return const SizedBox.shrink();
    _seed(user);

    return Scaffold(
      backgroundColor: VoltareColors.cream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/candidate/profile');
            }
          },
        ),
        title: const Text('Edit Profile'),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              children: [
                Center(
                  child: Column(
                    children: [
                      Container(
                        width: 78,
                        height: 78,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: VoltareColors.maroonSoft,
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                        child: ClipOval(
                          child: (user.profilePicUrl ?? '').isNotEmpty
                              ? Image.network(
                                  user.profilePicUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(
                                    Icons.person_rounded,
                                    size: 38,
                                    color: Color(0xFF9E7E84),
                                  ),
                                )
                              : const Icon(
                                  Icons.person_rounded,
                                  size: 38,
                                  color: Color(0xFF9E7E84),
                                ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => pickAndUploadProfilePhoto(context, ref),
                        child: Text(
                          'Change Photo',
                          style: VoltareTheme.bodySans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: VoltareColors.maroon,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Full Name',
                    prefixIcon: Icon(Icons.person_rounded, size: 18, color: VoltareColors.maroon),
                    fillColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _emailCtrl,
                  enabled: false,
                  decoration: const InputDecoration(
                    labelText: 'Email Address',
                    prefixIcon: Icon(Icons.mail_rounded, size: 18, color: VoltareColors.maroon),
                    fillColor: VoltareColors.disabledFill,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone Number',
                    prefixIcon: Icon(Icons.phone_rounded, size: 18, color: VoltareColors.maroon),
                    fillColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _collegeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'College Name',
                    prefixIcon: Icon(Icons.account_balance_rounded, size: 18, color: VoltareColors.maroon),
                    fillColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _deptCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Department',
                    prefixIcon: Icon(Icons.school_rounded, size: 18, color: VoltareColors.maroon),
                    fillColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _linkedinCtrl,
                  decoration: const InputDecoration(
                    labelText: 'LinkedIn URL',
                    prefixIcon: Icon(Icons.link_rounded, size: 18, color: VoltareColors.maroon),
                    fillColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _skillsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Key Skills',
                    prefixIcon: Icon(Icons.edit_note_rounded, size: 18, color: VoltareColors.maroon),
                    fillColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
              child: ElevatedButton(
                onPressed: _saving ? null : () => _save(user),
                child: Text(_saving ? 'Saving...' : 'Save Changes'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: VoltareColors.border.withValues(alpha: 0.7)),
        boxShadow: [
          BoxShadow(
            color: VoltareColors.maroon.withValues(alpha: 0.06),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _ProfileMenuRow extends StatelessWidget {
  const _ProfileMenuRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.isDanger = false,
    this.showDivider = true,
  });

  static const double _iconBox = 40;
  static const double _hPad = 16;

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback onTap;
  final bool isDanger;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final accent = isDanger ? VoltareColors.danger : VoltareColors.maroon;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isDanger) const Divider(height: 1, thickness: 1, color: VoltareColors.border),
        InkWell(
          onTap: onTap,
          splashColor: accent.withValues(alpha: 0.08),
          highlightColor: accent.withValues(alpha: 0.04),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _hPad, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: _iconBox,
                    height: _iconBox,
                    decoration: BoxDecoration(
                      color: isDanger ? VoltareColors.dangerBg : VoltareColors.maroonSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, size: 20, color: accent),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VoltareTheme.bodySans(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: isDanger ? VoltareColors.danger : VoltareColors.ink,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VoltareTheme.bodySans(
                              fontSize: 12.5,
                              color: VoltareColors.inkSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  trailing ??
                      (isDanger
                          ? const SizedBox.shrink()
                          : const Icon(
                              Icons.chevron_right_rounded,
                              size: 22,
                              color: VoltareColors.inkMuted,
                            )),
                ],
              ),
            ),
          ),
        ),
        if (showDivider)
          const Divider(
            height: 1,
            thickness: 1,
            indent: _hPad + _iconBox + 14,
            color: VoltareColors.divider,
          ),
      ],
    );
  }
}

class _RowSpinner extends StatelessWidget {
  const _RowSpinner();

  @override
  Widget build(BuildContext context) => const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: VoltareColors.maroon),
      );
}

class _VciStatusPill extends StatelessWidget {
  const _VciStatusPill({required this.status});

  final _VciStatus status;

  @override
  Widget build(BuildContext context) {
    if (status == _VciStatus.checking) return const _RowSpinner();
    final (label, icon, fg, bg) = switch (status) {
      _VciStatus.completed => (
          'Completed',
          Icons.check_circle_rounded,
          VoltareColors.success,
          VoltareColors.successBg,
        ),
      _VciStatus.pending => (
          'Pending',
          Icons.schedule_rounded,
          VoltareColors.warning,
          VoltareColors.warningBg,
        ),
      _ => (
          'Retry',
          Icons.refresh_rounded,
          VoltareColors.inkSecondary,
          VoltareColors.disabledFill,
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: VoltareTheme.bodySans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
