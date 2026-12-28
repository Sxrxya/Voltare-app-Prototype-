import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../providers/voltare_providers.dart';

/// Opens an email to the Voltare administrator. Phones without a mail app get
/// the address to copy instead.
Future<void> contactAdministrator(
  BuildContext context, {
  required String subject,
  String body = '',
}) async {
  final uri = Uri(
    scheme: 'mailto',
    path: AppConfig.supportEmail,
    query: 'subject=${Uri.encodeComponent(subject)}'
        '&body=${Uri.encodeComponent(body)}',
  );
  final opened = await launchUrl(uri).catchError((_) => false);
  if (opened || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Contact the administrator'),
      content: const Text('Write to ${AppConfig.supportEmail}.'),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(
              const ClipboardData(text: AppConfig.supportEmail),
            );
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
          child: const Text('Copy address'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// Links to the policies that have been published. Shows nothing until their
/// addresses are given to the build.
class PolicyLinks extends StatelessWidget {
  const PolicyLinks({
    super.key,
    this.privacyUrl = AppConfig.privacyPolicyUrl,
    this.termsUrl = AppConfig.termsUrl,
  });

  final String privacyUrl;
  final String termsUrl;

  @override
  Widget build(BuildContext context) {
    final links = [
      for (final (label, url) in [
        ('Privacy Policy', privacyUrl),
        ('Terms', termsUrl),
      ])
        if (Uri.tryParse(url) case final uri?
            when uri.isScheme('https') && uri.host.isNotEmpty)
          TextButton(
            onPressed: () =>
                launchUrl(uri, mode: LaunchMode.externalApplication),
            child: Text(label),
          ),
    ];
    return Wrap(alignment: WrapAlignment.center, children: links);
  }
}

Future<void> showDeleteAccountDialog(BuildContext context) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _DeletionGate(),
    );

/// Offers deletion only while the server allows it, and the administrator's
/// address otherwise.
class _DeletionGate extends ConsumerStatefulWidget {
  const _DeletionGate();

  @override
  ConsumerState<_DeletionGate> createState() => _DeletionGateState();
}

class _DeletionGateState extends ConsumerState<_DeletionGate> {
  late final Future<bool> _enabled =
      ref.read(authProvider.notifier).accountDeletionEnabled();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: _enabled,
        builder: (context, snapshot) {
          if (snapshot.data == true) return const _DeleteAccountDialog();
          final checking = snapshot.connectionState != ConnectionState.done;
          final off = snapshot.data == false;
          return AlertDialog(
            title: const Text('Delete your account?'),
            scrollable: true,
            content: checking
                ? const LinearProgressIndicator()
                : Text(
                    off
                        ? 'You cannot delete your account in the app yet. '
                            'Contact the administrator to ask about it.\n\n'
                            'Applications and assessment reports already sent '
                            'to recruitment are separate records. They are '
                            'not deleted with an account.'
                        : 'Could not check whether deletion is available. '
                            'Check your connection and try again.',
                  ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
              if (off)
                FilledButton(
                  onPressed: () => contactAdministrator(
                    context,
                    subject: 'Account deletion',
                    body: 'Account email: '
                        '${ref.read(authProvider).user?.email ?? ''}\n\n',
                  ),
                  child: const Text('Contact Administrator'),
                ),
            ],
          );
        },
      );
}

class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() =>
      _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  final _password = TextEditingController();
  late final bool _needsPassword =
      ref.read(authProvider.notifier).signsInWithPassword;
  bool _understood = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final error = await ref
        .read(authProvider.notifier)
        .deleteAccount(password: _needsPassword ? _password.text : null);
    if (error == null) {
      if (mounted) navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Your account has been deleted.')),
      );
      return;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_busy,
        child: AlertDialog(
          title: const Text('Delete your account?'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This removes your sign-in, profile, photo, saved resume and '
                'notifications. It cannot be undone.\n\n'
                'Applications and assessment reports already sent to '
                'recruitment are not deleted with the account. Write to '
                '${AppConfig.supportEmail} if you have questions about them.',
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _understood,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _understood = value ?? false),
                title: const Text('I understand and want to delete my account'),
              ),
              if (_needsPassword)
                TextField(
                  controller: _password,
                  enabled: !_busy,
                  obscureText: true,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Your password'),
                )
              else
                const Text('Google will ask you to confirm that it is you.'),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!,
                    style: VoltareTheme.bodySans(
                      fontSize: 13,
                      color: VoltareColors.danger,
                    ),
                  ),
                ),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: LinearProgressIndicator(),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: const Text('Keep account'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: VoltareColors.danger,
              ),
              onPressed: _busy ||
                      !_understood ||
                      (_needsPassword && _password.text.isEmpty)
                  ? null
                  : _delete,
              child: const Text('Delete account'),
            ),
          ],
        ),
      );
}
