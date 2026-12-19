import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import 'notifications_sheet.dart';

class CandidateProfileScreen extends ConsumerWidget {
  const CandidateProfileScreen({super.key, this.onOpenApplications});

  final VoidCallback? onOpenApplications;

  Future<void> _pickAndUploadResume(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'doc', 'docx'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final f = picked.files.first;
    final bytes = f.bytes;
    if (bytes == null) return;
    final mime = f.extension == 'pdf'
        ? 'application/pdf'
        : 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    await ref.read(authProvider.notifier).uploadResume(
          fileName: f.name,
          mimeType: mime,
          bytes: bytes,
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Uploaded ${f.name} to Resume Vault.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).user;
    if (user == null) return const SizedBox.shrink();

    return Scaffold(
      backgroundColor: VoltareColors.cream,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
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
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 32),
        children: [
          Center(
            child: Column(
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: VoltareColors.maroonSoft,
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: VoltareColors.maroon.withValues(alpha: 0.12),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: (user.profilePicUrl ?? '').isNotEmpty
                        ? Image.network(
                            user.profilePicUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Icon(
                              Icons.person_rounded,
                              size: 42,
                              color: Color(0xFF9E7E84),
                            ),
                          )
                        : const Icon(
                            Icons.person_rounded,
                            size: 42,
                            color: Color(0xFF9E7E84),
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  user.fullName,
                  style: VoltareTheme.bodySans(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  user.email,
                  style: VoltareTheme.bodySans(
                    fontSize: 13,
                    color: VoltareColors.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: VoltareColors.border),
            ),
            child: Column(
              children: [
                _MenuRow(
                  icon: Icons.assignment_rounded,
                  label: 'My Applications',
                  onTap: () {
                    if (onOpenApplications != null) {
                      onOpenApplications!();
                    } else if (context.canPop()) {
                      context.pop('go_applications');
                    } else {
                      context.go('/candidate');
                    }
                  },
                ),
                _MenuRow(
                  icon: Icons.edit_rounded,
                  label: 'Edit Profile',
                  onTap: () => context.push('/candidate/edit-profile'),
                ),
                _MenuRow(
                  icon: Icons.notifications_rounded,
                  label: 'Notifications',
                  onTap: () => showNotificationsSheet(context, ref),
                ),
                _MenuRow(
                  icon: Icons.description_rounded,
                  label: user.resumeName == null
                      ? 'Upload Resume (PDF)'
                      : 'Resume: ${user.resumeName}',
                  onTap: () => _pickAndUploadResume(context, ref),
                ),
                _MenuRow(
                  icon: Icons.work_outline_rounded,
                  label: 'LinkedIn Profile',
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          user.linkedinUrl ?? 'No LinkedIn URL saved yet.',
                        ),
                      ),
                    );
                  },
                ),
                if (AppConfig.demoMode)
                  SwitchListTile.adaptive(
                    secondary: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: VoltareColors.maroonSoft,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(
                        Icons.verified_user_rounded,
                        size: 17,
                        color: VoltareColors.maroon,
                      ),
                    ),
                    title: Text(
                      'VCI Assessment Completed (Demo)',
                      style: VoltareTheme.bodySans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    activeTrackColor: VoltareColors.maroon,
                    value: user.hasCompletedVci,
                    onChanged: (_) =>
                        ref.read(authProvider.notifier).toggleVciAssessment(),
                  ),
                _MenuRow(
                  icon: Icons.logout_rounded,
                  label: 'Logout',
                  isDanger: true,
                  showDivider: false,
                  onTap: () => ref.read(authProvider.notifier).signOut(),
                ),
              ],
            ),
          ),
        ],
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
    _skillsCtrl.text = u.skills ?? 'Java, Python, SQL, Payment Systems';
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile updated successfully!')),
        );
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
                        onPressed: () async {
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
                          await ref.read(authProvider.notifier).uploadProfilePicture(
                                fileName: f.name,
                                mimeType: mime,
                                bytes: bytes,
                              );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Profile photo ${f.name} updated.'),
                              ),
                            );
                          }
                        },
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
                    labelText: 'Department & Degree',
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

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isDanger = false,
    this.showDivider = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isDanger;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          onTap: onTap,
          leading: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: VoltareColors.maroonSoft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              icon,
              size: 17,
              color: isDanger ? VoltareColors.danger : VoltareColors.maroon,
            ),
          ),
          title: Text(
            label,
            style: VoltareTheme.bodySans(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isDanger ? VoltareColors.danger : VoltareColors.ink,
            ),
          ),
          trailing: const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: VoltareColors.inkMuted,
          ),
        ),
        if (showDivider) const Divider(height: 1, color: Color(0xFFF2EAE7)),
      ],
    );
  }
}
