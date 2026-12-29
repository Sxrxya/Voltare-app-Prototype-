import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../providers/voltare_providers.dart';
import '../services/auth_errors.dart';
import '../widgets/admin_dialogs.dart';
import '../widgets/voltare_decor.dart';
import '../widgets/voltare_logo.dart';
import 'admin_management_panel.dart' show weakPassword;

/// The first sign-in of an administrator: confirm the email address, then
/// replace the temporary password. The server keeps everything closed until then.
class AdminSetupScreen extends ConsumerStatefulWidget {
  const AdminSetupScreen({super.key});

  @override
  ConsumerState<AdminSetupScreen> createState() => _AdminSetupScreenState();
}

class _AdminSetupScreenState extends ConsumerState<AdminSetupScreen> {
  final _form = GlobalKey<FormState>();
  final _temporary = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _busy = false;
  bool _failed = false;
  String _message = '';

  AuthController get _auth => ref.read(authProvider.notifier);
  bool get _verifying => ref.read(authProvider).user?.adminAccess?.state == 'verify_email';

  @override
  void initState() {
    super.initState();
    if (_verifying) unawaited(Future.microtask(_sendLink));
  }

  @override
  void dispose() {
    _temporary.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = '';
    });
    var message = '';
    var failed = false;
    try {
      message = await action();
    } catch (error) {
      message = authErrorMessage(error);
      failed = true;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _message = message;
        _failed = failed;
      });
    }
  }

  Future<void> _sendLink() => _run(() async {
        await _auth.sendAdminVerificationEmail();
        return 'We sent a link to your email address. It can take a few minutes; look in the spam folder too.';
      });

  Future<void> _check() => _run(() async {
        await _auth.reloadAdmin();
        return _verifying ? 'The address is not confirmed yet. Open the link in the email first.' : '';
      });

  Future<void> _savePassword() async {
    if (!_form.currentState!.validate()) return;
    await _run(() async {
      await _auth.chooseAdminPassword(temporary: _temporary.text, password: _password.text);
      return '';
    });
  }

  Widget _passwordField(String label, TextEditingController controller, String? Function(String) check) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          controller: controller,
          obscureText: true,
          decoration: InputDecoration(labelText: label, errorMaxLines: 3),
          validator: (value) => check(value ?? ''),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final verifying = user?.adminAccess?.state == 'verify_email';
    return Scaffold(
      backgroundColor: VoltareColors.cream,
      body: VoltareAuthDecor(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Card(
                  elevation: 3,
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Form(
                      key: _form,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Center(child: VoltareWingedLogo(width: 56, height: 50)),
                          const SizedBox(height: 16),
                          Text(
                            verifying ? 'Confirm your email address' : 'Choose your own password',
                            textAlign: TextAlign.center,
                            style: VoltareTheme.brandSerif(fontSize: 26),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            verifying
                                ? 'Step 1 of 2. Open the link we send to ${user?.email}, then come back to this page.'
                                : 'Step 2 of 2. The temporary password stops working after this.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: VoltareColors.inkSecondary),
                          ),
                          const SizedBox(height: 20),
                          if (!verifying) ...[
                            _passwordField('Temporary password', _temporary,
                                (value) => value.isEmpty ? 'Enter the temporary password you were given.' : null),
                            _passwordField(
                                'New password',
                                _password,
                                (value) => value == _temporary.text
                                    ? 'Choose a password that is different from the temporary one.'
                                    : weakPassword(value)),
                            _passwordField('Repeat the new password', _repeat,
                                (value) => value == _password.text ? null : 'The two passwords are not the same.'),
                          ],
                          if (_message.isNotEmpty) AdminNote(_message, warning: _failed),
                          const SizedBox(height: 10),
                          FilledButton(
                            onPressed: _busy ? null : verifying ? _check : _savePassword,
                            child: Text(verifying ? 'I have opened the link' : 'Save and open the portal'),
                          ),
                          const SizedBox(height: 8),
                          if (verifying)
                            TextButton(onPressed: _busy ? null : _sendLink, child: const Text('Send the link again')),
                          TextButton(onPressed: _busy ? null : _auth.signOut, child: const Text('Sign out')),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
