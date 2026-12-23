import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../providers/voltare_providers.dart';
import '../widgets/voltare_decor.dart';
import '../widgets/voltare_logo.dart';

class AdminLoginScreen extends ConsumerStatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  ConsumerState<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends ConsumerState<AdminLoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _authenticator=TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _authenticator.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final success = await ref.read(authProvider.notifier).signInAsAdmin(
          _emailController.text.trim(),
          _passwordController.text,
          authenticatorCode:_authenticator.text.trim(),
        );
    if (success && mounted) context.go('/admin');
  }

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.isWeb) return const AdminPlatformBlockedScreen();

    final auth = ref.watch(authProvider);
    return Scaffold(
      backgroundColor: VoltareColors.cream,
      body: VoltareAuthDecor(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Card(
                  elevation: 3,
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(
                          child: VoltareWingedLogo(width: 56, height: 50),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Administrator sign in',
                          textAlign: TextAlign.center,
                          style: VoltareTheme.brandSerif(fontSize: 28),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Access is limited to accounts authorized by Voltare.',
                          textAlign: TextAlign.center,
                          style: VoltareTheme.bodySans(
                            fontSize: 13,
                            color: VoltareColors.inkSecondary,
                          ),
                        ),
                        if (AppConfig.demoMode) ...[
                          const SizedBox(height: 14),
                          const _AdminNotice(
                            message:
                                'Demo mode uses local sample data. It does not grant production access.',
                          ),
                        ],
                        const SizedBox(height: 22),
                        TextField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.username],
                          decoration: const InputDecoration(
                            labelText: 'Administrator email',
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                          onSubmitted: (_) => _signIn(),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          autofillHints: const [AutofillHints.password],
                          decoration: InputDecoration(
                            labelText: 'Password',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          onSubmitted: (_) => _signIn(),
                        ),
                        const SizedBox(height:14),
                        TextField(controller:_authenticator,keyboardType:TextInputType.number,autofillHints:const [AutofillHints.oneTimeCode],
                          decoration:const InputDecoration(labelText:'Authenticator code (if enrolled)',prefixIcon:Icon(Icons.shield_outlined)),onSubmitted:(_)=>_signIn()),
                        if (auth.error != null) ...[
                          const SizedBox(height: 12),
                          _AdminNotice(message: auth.error!),
                        ],
                        const SizedBox(height: 18),
                        ElevatedButton(
                          onPressed: auth.isLoading ? null : _signIn,
                          child: auth.isLoading
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Verify and continue'),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => context.go('/auth'),
                          child: const Text('Back to Voltare login'),
                        ),
                      ],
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

class AdminPlatformBlockedScreen extends ConsumerWidget {
  const AdminPlatformBlockedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.admin_panel_settings_outlined,
                  size: 54,
                  color: VoltareColors.maroon,
                ),
                const SizedBox(height: 14),
                Text(
                  'Admin dashboard is web-only',
                  textAlign: TextAlign.center,
                  style: VoltareTheme.brandSerif(fontSize: 25),
                ),
                const SizedBox(height: 8),
                Text(
                  'Open Voltare in a web browser to use administrator tools.',
                  textAlign: TextAlign.center,
                  style: VoltareTheme.bodySans(
                    fontSize: 14,
                    color: VoltareColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 18),
                ElevatedButton(
                  onPressed: () async {
                    await ref.read(authProvider.notifier).signOut();
                    if (context.mounted) context.go('/auth');
                  },
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AdminNotice extends StatelessWidget {
  const _AdminNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: VoltareColors.warningBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        message,
        style: VoltareTheme.bodySans(
          fontSize: 12.5,
          color: VoltareColors.warning,
        ),
      ),
    );
  }
}
