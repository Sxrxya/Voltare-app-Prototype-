import '../services/auth_errors.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../data/demo_database.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../services/adapters/service_interfaces.dart';
import '../services/college_email_validator.dart';
import '../widgets/account_actions.dart';
import '../widgets/voltare_decor.dart';
import '../widgets/voltare_logo.dart';
import '../widgets/voltare_ui.dart';

enum _AuthSubScreen {
  login,
  candidateSignup,
  collegePartnerSignup,
  forgotPassword,
  otpVerification,
}

enum _LoginRoleTab { candidate, college }

enum _SignInMethod { email, otp }

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  _AuthSubScreen _subScreen = _AuthSubScreen.login;
  _LoginRoleTab _roleTab = _LoginRoleTab.candidate;
  _SignInMethod _signInMethod = _SignInMethod.email;

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _obscureLoginPw = true;
  bool _obscureSignupPw = true;
  bool _obscureConfirmPw = true;
  bool _acceptedPrivacyPolicy = false;

  // OTP inputs
  final _phoneCtrl = TextEditingController(text: '+91 98401 23456');

  final List<TextEditingController> _otpBoxCtrls =
      List.generate(6, (_) => TextEditingController());

  final List<FocusNode> _otpNodes = List.generate(6, (_) => FocusNode());

  String? _otpVerificationId;
  String? _otpHintBanner;

  Timer? _otpTimer;
  int _otpSeconds = 45;

  // Candidate signup
  final _candNameCtrl = TextEditingController();
  final _candEmailCtrl = TextEditingController();
  final _candPhoneCtrl = TextEditingController();

  final _candCollegeCtrl = TextEditingController(
    text: "St. Xavier's Institute of Technology",
  );

  final _candLinkedinCtrl = TextEditingController();
  final _candDeptCtrl = TextEditingController(text: 'B.E • CSE');
  final _candGradCtrl = TextEditingController(text: '2026');
  final _candPasswordCtrl = TextEditingController();
  final _candConfirmPwCtrl = TextEditingController();

  // College partnership
  final _colInstCtrl = TextEditingController();
  final _colRepCtrl = TextEditingController();

  final _colDesigCtrl = TextEditingController(
    text: 'Training & Placement Officer',
  );

  final _colEmailCtrl = TextEditingController();
  final _colPhoneCtrl = TextEditingController();
  final _colCityCtrl = TextEditingController();
  final _colAicteCtrl = TextEditingController();
  final _colPasswordCtrl = TextEditingController();

  String _batchSize = '500 – 1000 Students';

  // Forgot password
  final _forgotEmailCtrl = TextEditingController();

  @override
  void dispose() {
    _otpTimer?.cancel();

    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _phoneCtrl.dispose();

    for (final c in _otpBoxCtrls) {
      c.dispose();
    }

    for (final f in _otpNodes) {
      f.dispose();
    }

    _candNameCtrl.dispose();
    _candEmailCtrl.dispose();
    _candPhoneCtrl.dispose();
    _candCollegeCtrl.dispose();
    _candLinkedinCtrl.dispose();
    _candDeptCtrl.dispose();
    _candGradCtrl.dispose();
    _candPasswordCtrl.dispose();
    _candConfirmPwCtrl.dispose();

    _colInstCtrl.dispose();
    _colRepCtrl.dispose();
    _colDesigCtrl.dispose();
    _colEmailCtrl.dispose();
    _colPhoneCtrl.dispose();
    _colCityCtrl.dispose();
    _colAicteCtrl.dispose();
    _colPasswordCtrl.dispose();

    _forgotEmailCtrl.dispose();

    super.dispose();
  }

  void _startOtpCountdown() {
    _otpTimer?.cancel();

    setState(() => _otpSeconds = 45);

    _otpTimer = Timer.periodic(
      const Duration(seconds: 1),
      (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }

        if (_otpSeconds <= 1) {
          timer.cancel();
          setState(() => _otpSeconds = 0);
        } else {
          setState(() => _otpSeconds--);
        }
      },
    );
  }

  String get _enteredOtp => _otpBoxCtrls.map((c) => c.text.trim()).join();

  bool get _supportsGoogleSignIn => AppConfig.supportsGoogleSignIn;

  // ---------------------------------------------------------
  // EMAIL LOGIN
  // ---------------------------------------------------------

  void _openCollegeForm() {
    final pending = ref.read(authProvider).pendingCollegeAuth;
    if (pending == null) return;
    _colEmailCtrl.text = pending.email;
    if (pending.representativeName.isNotEmpty) {
      _colRepCtrl.text = pending.representativeName;
    }
    setState(() {
      _roleTab = _LoginRoleTab.college;
      _subScreen = _AuthSubScreen.collegePartnerSignup;
    });
  }

  /// Asks what a sign-in is for instead of letting the open tab decide.
  Future<void> _resolveAccountChoice() async {
    final choice = ref.read(authProvider).accountChoice;
    if (choice == null || !mounted) return;
    final controller = ref.read(authProvider.notifier);
    if (choice == AccountChoiceCode.newAccount) {
      final answer = await showDialog<_LoginRoleTab>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('How will you use VOLTARE?'),
          content: const Text(
            'This email has no VOLTARE account yet. Choose carefully: the two account types are separate.',
          ),
          actionsOverflowButtonSpacing: 8,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(_LoginRoleTab.college),
              child: const Text('I represent a college'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(_LoginRoleTab.candidate),
              child: const Text('I am looking for a job'),
            ),
          ],
        ),
      );
      switch (answer) {
        case _LoginRoleTab.candidate:
          await controller.continueAsCandidate();
        case _LoginRoleTab.college:
          if (await controller.continueAsCollege() && mounted) {
            _openCollegeForm();
          }
        case null:
          await controller.cancelPendingCollegeRegistration();
      }
      return;
    }
    final answer = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _CandidateAccountDialog(),
    );
    if (answer == 'open') {
      await controller.continueAsCandidate();
    } else {
      if (answer == 'requested') {
        _showToast(
          'Sent to the administrator. Your account keeps working as it is until they reply.',
        );
      }
      await controller.cancelPendingCollegeRegistration();
    }
  }

  Future<void> _returnToLogin({bool cancelPendingCollege = false}) async {
    _otpTimer?.cancel();
    if (cancelPendingCollege && ref.read(authProvider).pendingCollegeAuth != null) {
      await ref.read(authProvider.notifier).cancelPendingCollegeRegistration();
    } else {
      ref.read(authProvider.notifier).clearError();
    }
    if (!mounted) return;
    setState(() {
      _subScreen = _AuthSubScreen.login;
    });
  }

  Future<void> _submitEmailLogin() async {
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (email.isEmpty || password.isEmpty) {
      _showToast('Enter your email address and password.');
      return;
    }

    if (_roleTab == _LoginRoleTab.college) {
      final ok = await ref.read(authProvider.notifier).signInCollegeWithEmail(
            email,
            password,
          );
      if (!mounted || ok) return;
      _openCollegeForm();
      await _resolveAccountChoice();
      return;
    }

    await ref.read(authProvider.notifier).signInWithEmail(
          email,
          password,
        );
    await _resolveAccountChoice();
  }

  // ---------------------------------------------------------
  // GOOGLE LOGIN - CANDIDATE ONLY
  // ---------------------------------------------------------

  Future<void> _submitGoogleLogin() async {
    if (!_supportsGoogleSignIn) return;
    ref.read(authProvider.notifier).clearError();

    final success = await ref.read(authProvider.notifier).signInWithGoogle();

    if (!mounted) return;
    if (ref.read(authProvider).accountChoice != null) {
      await _resolveAccountChoice();
      return;
    }

    if (!success) {
      final error = ref.read(authProvider).error;

      if (error != null && error.isNotEmpty) {
        _showToast(safeAuthText(error));
      } else {
        _showToast('Google sign-in failed. Please try again.');
      }
    }
  }

  // ---------------------------------------------------------
  // DEMO LOGIN
  // ---------------------------------------------------------

  Future<void> _quickDemoSignIn(
    DemoAccountCredential account,
  ) async {
    if (!AppConfig.demoMode) return;

    _emailCtrl.text = account.user.email;
    _passwordCtrl.text = account.password;

    await ref.read(authProvider.notifier).signInWithEmail(
          account.user.email,
          account.password,
        );
  }

  // ---------------------------------------------------------
  // PHONE OTP
  // ---------------------------------------------------------

  Future<void> _sendPhoneOtpAndOpenScreen() async {
    final res = await ref
        .read(authProvider.notifier)
        .sendPhoneOtp(_phoneCtrl.text.trim());

    if (res != null && mounted) {
      for (final c in _otpBoxCtrls) {
        c.clear();
      }

      if (AppConfig.demoMode) {
        const demoCode = DemoDatabase.demoOtpCode;

        for (int i = 0; i < 6 && i < demoCode.length; i++) {
          _otpBoxCtrls[i].text = demoCode[i];
        }
      }

      setState(() {
        _otpVerificationId = res.verificationId;

        _otpHintBanner = res.demoHint ??
            'Verification code dispatched to ${res.maskedContact}';

        _subScreen = _AuthSubScreen.otpVerification;
      });

      _startOtpCountdown();
    }
  }

  Future<void> _verifyOtp() async {
    final code = _enteredOtp;

    if (code.length < 6) {
      _showToast('Enter the 6-digit verification code.');
      return;
    }

    await ref.read(authProvider.notifier).verifyPhoneOtp(
          phone: _phoneCtrl.text.trim(),
          code: code,
          verificationId: _otpVerificationId,
        );
  }

  // ---------------------------------------------------------
  // CANDIDATE SIGNUP
  // ---------------------------------------------------------

  Future<void> _submitCandidateSignup() async {
    final fullName = _candNameCtrl.text.trim();
    final email = _candEmailCtrl.text.trim();
    final password = _candPasswordCtrl.text;
    final confirmPassword = _candConfirmPwCtrl.text;
    if (fullName.isEmpty || email.isEmpty || !email.contains('@')) {
      _showToast('Enter a valid full name and email address.');
      return;
    }
    if (password.length < 8) {
      _showToast('Password must be at least 8 characters long.');
      return;
    }
    if (password != confirmPassword) {
      _showToast('Passwords do not match.');
      return;
    }
    if (!_acceptedPrivacyPolicy) {
      _showToast('Please accept the Terms & Privacy Policy to continue.');
      return;
    }

    await ref.read(authProvider.notifier).registerCandidate(
          fullName: fullName,
          email: email,
          password: password,
          phone: _candPhoneCtrl.text.trim(),
          collegeName: _candCollegeCtrl.text.trim(),
          department: _candDeptCtrl.text.trim(),
          graduationYear: int.tryParse(_candGradCtrl.text.trim()) ?? 2026,
        );
  }

  // ---------------------------------------------------------
  // COLLEGE PARTNER SIGNUP
  // ---------------------------------------------------------

  Future<void> _submitCollegePartner() async {
    // Signed in already: only the college's details are missing.
    final pending = ref.read(authProvider).pendingCollegeAuth;
    final institution = _colInstCtrl.text.trim();
    final representative = _colRepCtrl.text.trim();
    if (institution.isEmpty || representative.isEmpty) {
      _showToast('Enter the institution name and coordinator name.');
      return;
    }
    if (pending == null) {
      final email = validateCollegeEmail(_colEmailCtrl.text);
      if (!email.isValid) {
        _showToast(email.message!);
        return;
      }
      if (_colPasswordCtrl.text.length < 8) {
        _showToast('Password must be at least 8 characters long.');
        return;
      }
    }

    // The administrator checks these, so they are sent as plain labelled text.
    final aicte = _colAicteCtrl.text.trim();
    final address = [
      _colCityCtrl.text.trim(),
      if (aicte.isNotEmpty) 'AICTE code: $aicte',
      'Graduating batch: $_batchSize',
    ].where((part) => part.isNotEmpty).join('\n');
    final controller = ref.read(authProvider.notifier);
    // Once saved, the router opens the status screen.
    if (pending != null) {
      await controller.completeCollegeRegistration(
        representativeName: representative,
        phone: _colPhoneCtrl.text.trim(),
        institutionName: institution,
        designation: _colDesigCtrl.text.trim(),
        address: address,
      );
    } else {
      await controller.startCollegeRegistration(
        representativeName: representative,
        email: _colEmailCtrl.text.trim(),
        password: _colPasswordCtrl.text,
        phone: _colPhoneCtrl.text.trim(),
        institutionName: institution,
        designation: _colDesigCtrl.text.trim(),
        address: address,
      );
    }
  }

  // ---------------------------------------------------------
  // FORGOT PASSWORD
  // ---------------------------------------------------------

  Future<void> _submitForgotPassword() async {
    final email = _forgotEmailCtrl.text.trim();

    if (email.isEmpty) {
      _showToast('Enter your registered email ID.');
      return;
    }

    await ref.read(authAdapterProvider).requestPasswordReset(email);

    if (!mounted) return;

    _showToast('Password reset link / OTP processed for $email');

    setState(() {
      _subScreen = _AuthSubScreen.login;
    });
  }

  // ---------------------------------------------------------
  // TOAST
  // ---------------------------------------------------------

  void _showToast(String msg) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---------------------------------------------------------
  // MAIN BUILD
  // ---------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);

    final demoAccounts = AppConfig.demoMode
        ? ref.read(demoDatabaseProvider).demoQuickAccounts
        : const <DemoAccountCredential>[];

    return PopScope(
      canPop: _subScreen == _AuthSubScreen.login,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _subScreen != _AuthSubScreen.login) {
          unawaited(
            _returnToLogin(
              cancelPendingCollege:
                  _subScreen == _AuthSubScreen.collegePartnerSignup,
            ),
          );
        }
      },
      child: Scaffold(
        backgroundColor: VoltareColors.cream,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 900;

            final content = VoltareAuthDecor(
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      22,
                      16,
                      22,
                      32,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: 440,
                      ),
                      child: _buildSubScreen(
                        auth,
                        demoAccounts,
                      ),
                    ),
                  ),
                ),
              ),
            );

            if (isWide) {
              return Row(
                children: [
                  const Expanded(
                    flex: 5,
                    child: _EditorialWidePanel(),
                  ),
                  Expanded(
                    flex: 6,
                    child: content,
                  ),
                ],
              );
            }

            return content;
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // SUB SCREEN ROUTING
  // ---------------------------------------------------------

  Widget _buildSubScreen(
    AuthSessionState auth,
    List<DemoAccountCredential> demoAccounts,
  ) {
    switch (_subScreen) {
      case _AuthSubScreen.login:
        return _buildLoginView(auth, demoAccounts);

      case _AuthSubScreen.candidateSignup:
        return _buildCandidateSignupView(auth);

      case _AuthSubScreen.collegePartnerSignup:
        return _buildCollegePartnerView(auth);

      case _AuthSubScreen.forgotPassword:
        return _buildForgotPasswordView();

      case _AuthSubScreen.otpVerification:
        return _buildOtpVerificationView(auth);
    }
  }

  // ---------------------------------------------------------
  // ERROR BANNER
  // ---------------------------------------------------------

  Widget _buildErrorBanner(AuthSessionState auth) {
    if (auth.error == null) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: VoltareColors.dangerBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: VoltareColors.danger.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: VoltareColors.danger,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              safeAuthText(auth.error!),
              style: VoltareTheme.bodySans(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: VoltareColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------
  // GOOGLE SIGN-IN BUTTON
  // ---------------------------------------------------------

  Widget _buildGoogleSignInButton(
    AuthSessionState auth, {
    String label = 'Continue with Google',
    VoidCallback? onPressed,
  }) {
    if (!_supportsGoogleSignIn) {
      return const SizedBox.shrink();
    }

    return OutlinedButton(
      onPressed: auth.isLoading ? null : (onPressed ?? _submitGoogleLogin),
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: VoltareColors.inkSecondary,
        side: const BorderSide(
          color: VoltareColors.border,
        ),
        minimumSize: const Size(
          double.infinity,
          48,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            'G',
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.bold,
              color: Color(0xFF4285F4),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: VoltareTheme.bodySans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------
  // LOGIN VIEW
  // ---------------------------------------------------------

  Widget _buildLoginView(
    AuthSessionState auth,
    List<DemoAccountCredential> demoAccounts,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (AppConfig.demoMode) ...[
          const DemoModeBanner(compact: true),
          const SizedBox(height: 14),
        ],

        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: VoltareColors.cream,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Center(
                child: Image.asset(
                  'assets/images/voltare_brand_logo.png',
                  height: 92,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const VoltareWingedLogo(
                    width: 68,
                    height: 62,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Your Career. Our Priority.',
                style: VoltareTheme.brandSerif(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  fontStyle: FontStyle.italic,
                  color: VoltareColors.inkSecondary,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        // Candidate / College toggle
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: VoltareColors.border,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: _PillSegment(
                  label: 'Candidate',
                  selected: _roleTab == _LoginRoleTab.candidate,
                  onTap: () {
                    setState(() {
                      _roleTab = _LoginRoleTab.candidate;
                    });

                    ref.read(authProvider.notifier).clearError();
                  },
                ),
              ),
              Expanded(
                child: _PillSegment(
                  label: 'College',
                  selected: _roleTab == _LoginRoleTab.college,
                  onTap: () {
                    setState(() {
                      _roleTab = _LoginRoleTab.college;
                      _signInMethod = _SignInMethod.email;
                    });

                    ref.read(authProvider.notifier).clearError();
                  },
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        _buildErrorBanner(auth),

        if (_roleTab == _LoginRoleTab.candidate) ...[
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Email & Password'),
                selected: _signInMethod == _SignInMethod.email,
                onSelected: (_) {
                  setState(() {
                    _signInMethod = _SignInMethod.email;
                  });
                },
              ),
              if(AppConfig.demoMode)ChoiceChip(
                label: const Text('Phone OTP'),
                selected: _signInMethod == _SignInMethod.otp,
                onSelected: (_) {
                  setState(() {
                    _signInMethod = _SignInMethod.otp;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],

        // Email and password login
        if (_signInMethod == _SignInMethod.email ||
            _roleTab == _LoginRoleTab.college) ...[
          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              hintText: _roleTab == _LoginRoleTab.college
                  ? 'College Email ID'
                  : 'Email ID',
              prefixIcon: const Icon(
                Icons.mail_rounded,
                size: 19,
                color: VoltareColors.maroon,
              ),
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 11),
          TextField(
            controller: _passwordCtrl,
            obscureText: _obscureLoginPw,
            decoration: InputDecoration(
              hintText: 'Password',
              prefixIcon: const Icon(
                Icons.lock_rounded,
                size: 19,
                color: VoltareColors.maroon,
              ),
              fillColor: Colors.white,
              suffixIcon: IconButton(
                onPressed: () {
                  setState(() {
                    _obscureLoginPw = !_obscureLoginPw;
                  });
                },
                icon: Icon(
                  _obscureLoginPw
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 19,
                  color: VoltareColors.inkMuted,
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () {
                setState(() {
                  _subScreen = _AuthSubScreen.forgotPassword;
                });
              },
              child: Text(
                'Forgot Password?',
                style: VoltareTheme.bodySans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: VoltareColors.maroon,
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          ElevatedButton(
            onPressed: auth.isLoading ? null : _submitEmailLogin,
            child: auth.isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Login'),
          ),
        ] else ...[
          // Phone OTP login
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              hintText: '+91 98401 23456',
              labelText: 'Registered Phone Number',
              prefixIcon: Icon(
                Icons.phone_android_rounded,
                size: 19,
                color: VoltareColors.maroon,
              ),
              fillColor: Colors.white,
            ),
          ),

          const SizedBox(height: 14),

          ElevatedButton(
            onPressed: auth.isLoading ? null : _sendPhoneOtpAndOpenScreen,
            child: const Text('Send 6-Digit OTP'),
          ),
        ],

        // Google sign-in is available for Candidate accounts only (Android and Web).
        if (_supportsGoogleSignIn && _roleTab == _LoginRoleTab.candidate) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              const Expanded(
                child: Divider(),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'OR',
                  style: VoltareTheme.bodySans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: VoltareColors.inkMuted,
                  ),
                ),
              ),
              const Expanded(
                child: Divider(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildGoogleSignInButton(
            auth,
            label: 'Continue with Google',
          ),
        ],

        const SizedBox(height: 16),

        if (_roleTab == _LoginRoleTab.candidate)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'New to Voltare? ',
                style: VoltareTheme.bodySans(
                  fontSize: 13,
                  color: VoltareColors.inkSecondary,
                ),
              ),
              GestureDetector(
                onTap: () {
                  setState(() {
                    _subScreen = _AuthSubScreen.candidateSignup;
                  });
                },
                child: Text(
                  'Sign Up',
                  style: VoltareTheme.bodySans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: VoltareColors.maroon,
                  ),
                ),
              ),
            ],
          )
        else
          InkWell(
            borderRadius: BorderRadius.circular(15),
            onTap: () {
              setState(() {
                _subScreen = _AuthSubScreen.collegePartnerSignup;
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 15,
                vertical: 13,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(
                  color: VoltareColors.maroon.withValues(
                    alpha: 0.22,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'New Institution? Partner with Voltare',
                          style: VoltareTheme.bodySans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: VoltareColors.maroon,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Submit placement coordinator details for Voltare authority approval',
                          style: VoltareTheme.bodySans(
                            fontSize: 11.5,
                            color: VoltareColors.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: VoltareColors.maroon,
                  ),
                ],
              ),
            ),
          ),

        const SizedBox(height: 14),

        Text(
          'By continuing, you agree to our Terms & Conditions',
          textAlign: TextAlign.center,
          style: VoltareTheme.bodySans(
            fontSize: 11.5,
            color: VoltareColors.inkSecondary,
          ),
        ),

        const PolicyLinks(),

        if (AppConfig.isWeb) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => GoRouter.of(context).go('/admin/login'),
            child: const Text('Administrator login'),
          ),
        ],

        // Demo accounts
        if (AppConfig.demoMode && demoAccounts.isNotEmpty) ...[
          const SizedBox(height: 20),
          VoltareCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.bolt_rounded,
                      size: 18,
                      color: VoltareColors.maroon,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '1-Tap Demo Role Access',
                        style: VoltareTheme.bodySans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Management demo password: ${DemoDatabase.demoPassword}',
                  style: VoltareTheme.bodySans(
                    fontSize: 11.5,
                    color: VoltareColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                ...demoAccounts.map(
                  (acct) => Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap:
                          auth.isLoading ? null : () => _quickDemoSignIn(acct),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: VoltareColors.fieldFill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: VoltareColors.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: VoltareColors.maroonSoft,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(
                                _iconForRole(acct.user.role),
                                size: 17,
                                color: VoltareColors.maroon,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    acct.user.role.displayName,
                                    style: VoltareTheme.bodySans(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    acct.user.email,
                                    style: VoltareTheme.bodySans(
                                      fontSize: 11.5,
                                      color: VoltareColors.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 13,
                              color: VoltareColors.maroon,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------
  // CANDIDATE SIGNUP VIEW
  // ---------------------------------------------------------

  Widget _buildCandidateSignupView(AuthSessionState auth) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            onPressed: () {
              setState(() {
                _subScreen = _AuthSubScreen.login;
              });
            },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        Column(
          children: [
            const VoltareWingedLogo(
              width: 50,
              height: 46,
            ),
            const SizedBox(height: 6),
            Text(
              'Create Candidate Account',
              style: VoltareTheme.bodySans(
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'Start applying to top campus & entry-level roles',
              style: VoltareTheme.bodySans(
                fontSize: 12.5,
                color: VoltareColors.inkSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _buildErrorBanner(auth),
        TextField(
          controller: _candNameCtrl,
          decoration: const InputDecoration(
            hintText: 'Full Name',
            prefixIcon: Icon(
              Icons.person_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _candEmailCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            hintText: 'Email Address',
            prefixIcon: Icon(
              Icons.mail_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _candPhoneCtrl,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            hintText: 'Phone Number',
            prefixIcon: Icon(
              Icons.phone_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _candCollegeCtrl,
          decoration: const InputDecoration(
            hintText: 'College Name',
            prefixIcon: Icon(
              Icons.account_balance_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _candDeptCtrl,
                decoration: const InputDecoration(
                  hintText: 'Department',
                  fillColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _candGradCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  hintText: 'Grad Year',
                  fillColor: Colors.white,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _candLinkedinCtrl,
          decoration: const InputDecoration(
            hintText: 'LinkedIn ID (optional)',
            prefixIcon: Icon(
              Icons.link_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _candPasswordCtrl,
          obscureText: _obscureSignupPw,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Create Password (min 8 chars, 15+ recommended)',
            prefixIcon: const Icon(
              Icons.lock_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
            suffixIcon: IconButton(
              onPressed: () {
                setState(() {
                  _obscureSignupPw = !_obscureSignupPw;
                });
              },
              icon: Icon(
                _obscureSignupPw
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
              ),
            ),
          ),
        ),
        if (_candPasswordCtrl.text.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            _candPasswordCtrl.text.length >= 15
                ? 'Password strength: Strong'
                : _candPasswordCtrl.text.length >= 8
                    ? 'Password strength: Fair (15+ chars recommended)'
                    : 'Password strength: Too short (min 8 chars)',
            style: VoltareTheme.bodySans(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: _candPasswordCtrl.text.length >= 15
                  ? VoltareColors.success
                  : _candPasswordCtrl.text.length >= 8
                      ? VoltareColors.warning
                      : VoltareColors.maroon,
            ),
          ),
        ],
        const SizedBox(height: 10),
        TextField(
          controller: _candConfirmPwCtrl,
          obscureText: _obscureConfirmPw,
          decoration: InputDecoration(
            hintText: 'Confirm Password',
            prefixIcon: const Icon(
              Icons.lock_outline_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
            suffixIcon: IconButton(
              onPressed: () {
                setState(() {
                  _obscureConfirmPw = !_obscureConfirmPw;
                });
              },
              icon: Icon(
                _obscureConfirmPw
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          value: _acceptedPrivacyPolicy,
          onChanged: (val) {
            setState(() {
              _acceptedPrivacyPolicy = val ?? false;
            });
          },
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
          activeColor: VoltareColors.maroon,
          title: Text(
            'I accept the Voltare Terms of Service and Privacy Policy.',
            style: VoltareTheme.bodySans(
              fontSize: 12,
              color: VoltareColors.inkSecondary,
            ),
          ),
        ),
        const PolicyLinks(),
        const SizedBox(height: 10),
        ElevatedButton(
          onPressed: auth.isLoading ? null : _submitCandidateSignup,
          child: const Text('Create Account & Verify'),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Already have an account? ',
              style: VoltareTheme.bodySans(
                fontSize: 13,
                color: VoltareColors.inkSecondary,
              ),
            ),
            GestureDetector(
              onTap: () {
                setState(() {
                  _subScreen = _AuthSubScreen.login;
                });
              },
              child: Text(
                'Login',
                style: VoltareTheme.bodySans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: VoltareColors.maroon,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------
  // COLLEGE PARTNER VIEW
  // ---------------------------------------------------------

  Widget _buildCollegePartnerView(AuthSessionState auth) {
    final pending = auth.pendingCollegeAuth;
    final signedIn = pending != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            onPressed: () => unawaited(
              _returnToLogin(cancelPendingCollege: pending != null),
            ),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 11,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: VoltareColors.maroonSoft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'INSTITUTIONAL PARTNERSHIP',
              style: VoltareTheme.bodySans(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: VoltareColors.maroon,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Partner with Voltare',
          style: VoltareTheme.bodySans(
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          signedIn
              ? 'You are signed in. Complete your Placement Cell details to send the request.'
              : 'Use your college or personal email. We verify it, and the Voltare administrator reviews every institution before access opens.',
          style: VoltareTheme.bodySans(
            fontSize: 12.5,
            color: VoltareColors.inkSecondary,
          ),
        ),
        const SizedBox(height: 14),
        _buildErrorBanner(auth),
        if (signedIn) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: VoltareColors.border,
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.mail_rounded,
                  size: 18,
                  color: VoltareColors.maroon,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    pending.email,
                    style: VoltareTheme.bodySans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        TextField(
          controller: _colInstCtrl,
          decoration: const InputDecoration(
            hintText: 'College / Institution Name',
            prefixIcon: Icon(
              Icons.account_balance_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _colRepCtrl,
          decoration: const InputDecoration(
            hintText: 'Placement Coordinator Name',
            prefixIcon: Icon(
              Icons.person_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _colDesigCtrl,
          decoration: const InputDecoration(
            hintText: 'Designation',
            prefixIcon: Icon(
              Icons.work_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        if (!signedIn) ...[
          TextField(
            controller: _colEmailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              hintText: 'Email ID',
              prefixIcon: Icon(
                Icons.mail_rounded,
                size: 18,
                color: VoltareColors.maroon,
              ),
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _colPhoneCtrl,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            hintText: 'Coordinator Phone Number',
            prefixIcon: Icon(
              Icons.phone_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _colCityCtrl,
                decoration: const InputDecoration(
                  hintText: 'City & State',
                  fillColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _colAicteCtrl,
                decoration: const InputDecoration(
                  hintText: 'AICTE Code',
                  fillColor: Colors.white,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _batchSize,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Graduating Batch Size',
            fillColor: Colors.white,
          ),
          items: const [
            DropdownMenuItem(
              value: '< 200 Students',
              child: Text('Batch Size: < 200 Students'),
            ),
            DropdownMenuItem(
              value: '200 – 500 Students',
              child: Text('Batch Size: 200 – 500 Students'),
            ),
            DropdownMenuItem(
              value: '500 – 1000 Students',
              child: Text('Batch Size: 500 – 1000 Students'),
            ),
            DropdownMenuItem(
              value: '1000+ Students',
              child: Text('Batch Size: 1000+ Students'),
            ),
          ],
          onChanged: (v) {
            setState(() {
              _batchSize = v ?? _batchSize;
            });
          },
        ),
        if (!signedIn) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _colPasswordCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              hintText: 'Create Password (min 8 characters)',
              prefixIcon: Icon(
                Icons.lock_rounded,
                size: 18,
                color: VoltareColors.maroon,
              ),
              fillColor: Colors.white,
            ),
          ),
        ],
        const SizedBox(height: 16),
        ElevatedButton(
          onPressed: auth.isLoading ? null : _submitCollegePartner,
          child: auth.isLoading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Submit Partner Request'),
        ),
      ],
    );
  }

  // ---------------------------------------------------------
  // FORGOT PASSWORD VIEW
  // ---------------------------------------------------------

  Widget _buildForgotPasswordView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            onPressed: () {
              setState(() {
                _subScreen = _AuthSubScreen.login;
              });
            },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Container(
            width: 68,
            height: 68,
            decoration: const BoxDecoration(
              color: VoltareColors.maroonSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.lock_reset_rounded,
              size: 32,
              color: VoltareColors.maroon,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Reset Password',
          textAlign: TextAlign.center,
          style: VoltareTheme.bodySans(
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Enter your registered email ID to receive a password reset link or OTP.',
          textAlign: TextAlign.center,
          style: VoltareTheme.bodySans(
            fontSize: 13.5,
            color: VoltareColors.inkSecondary,
          ),
        ),
        const SizedBox(height: 22),
        TextField(
          controller: _forgotEmailCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            hintText: 'Registered Email ID',
            prefixIcon: Icon(
              Icons.mail_rounded,
              size: 18,
              color: VoltareColors.maroon,
            ),
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton(
          onPressed: _submitForgotPassword,
          child: const Text('Send Reset Code'),
        ),
      ],
    );
  }

  // ---------------------------------------------------------
  // OTP VERIFICATION VIEW
  // ---------------------------------------------------------

  Widget _buildOtpVerificationView(AuthSessionState auth) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            onPressed: () {
              _otpTimer?.cancel();

              setState(() {
                _subScreen = _AuthSubScreen.login;
              });
            },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        Column(
          children: [
            const VoltareWingedLogo(
              width: 62,
              height: 56,
            ),
            const SizedBox(height: 4),
            Text(
              'VOLTARE',
              style: VoltareTheme.brandSerif(
                fontSize: 24,
                letterSpacing: 3.0,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Verify Your Account',
          textAlign: TextAlign.center,
          style: VoltareTheme.bodySans(
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Enter the OTP sent to your email or phone number',
          textAlign: TextAlign.center,
          style: VoltareTheme.bodySans(
            fontSize: 13.5,
            color: VoltareColors.inkSecondary,
          ),
        ),
        if (_otpHintBanner != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: VoltareColors.maroonSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _otpHintBanner!,
              textAlign: TextAlign.center,
              style: VoltareTheme.bodySans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: VoltareColors.maroon,
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        _buildErrorBanner(auth),
        Row(
          children: List.generate(
            6,
            (i) {
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: i == 0 ? 0 : 4,
                    right: i == 5 ? 0 : 4,
                  ),
                  child: SizedBox(
                    height: 54,
                    child: TextField(
                      controller: _otpBoxCtrls[i],
                      focusNode: _otpNodes[i],
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      maxLength: 1,
                      style: VoltareTheme.bodySans(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: VoltareColors.maroon,
                      ),
                      decoration: const InputDecoration(
                        counterText: '',
                        contentPadding: EdgeInsets.zero,
                        fillColor: Colors.white,
                      ),
                      onChanged: (v) {
                        if (v.isNotEmpty && i < 5) {
                          _otpNodes[i + 1].requestFocus();
                        } else if (v.isEmpty && i > 0) {
                          _otpNodes[i - 1].requestFocus();
                        }
                      },
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: TextButton(
            onPressed: _otpSeconds > 0 ? null : _sendPhoneOtpAndOpenScreen,
            child: Text(
              _otpSeconds > 0
                  ? 'Resend OTP in 00:${_otpSeconds.toString().padLeft(2, '0')}'
                  : 'Resend OTP Now',
              style: VoltareTheme.bodySans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _otpSeconds > 0
                    ? VoltareColors.inkSecondary
                    : VoltareColors.maroon,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        ElevatedButton(
          onPressed: auth.isLoading ? null : _verifyOtp,
          child: const Text('Verify'),
        ),
      ],
    );
  }

  // ---------------------------------------------------------
  // ROLE ICONS
  // ---------------------------------------------------------

  IconData _iconForRole(UserRole role) {
    switch (role) {
      case UserRole.superAdmin:
        return Icons.admin_panel_settings_outlined;

      case UserRole.recruiter:
        return Icons.work_outline_rounded;

      case UserRole.candidate:
        return Icons.person_outline_rounded;

      case UserRole.college:
        return Icons.school_outlined;
    }
  }
}

// ---------------------------------------------------------
// LOGIN ROLE SEGMENT
// ---------------------------------------------------------

class _PillSegment extends StatelessWidget {
  const _PillSegment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 38,
        decoration: BoxDecoration(
          color: selected ? VoltareColors.maroon : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Center(
          child: Text(
            label,
            style: VoltareTheme.bodySans(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : VoltareColors.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------
// DESKTOP EDITORIAL PANEL
// ---------------------------------------------------------

class _EditorialWidePanel extends StatelessWidget {
  const _EditorialWidePanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: double.infinity,
      padding: const EdgeInsets.all(46),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            VoltareColors.maroonHighlight,
            VoltareColors.maroon,
            VoltareColors.maroonDeep,
          ],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const VoltareWingedLogo(
                width: 48,
                height: 44,
                lightOnMaroon: true,
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'VOLTARE',
                    style: VoltareTheme.brandSerif(
                      fontSize: 26,
                      color: Colors.white,
                      letterSpacing: 3.4,
                    ),
                  ),
                  Text(
                    'Your Career. Our Priority.',
                    style: VoltareTheme.brandSerif(
                      fontSize: 14,
                      fontStyle: FontStyle.italic,
                      color: const Color(0xFFF3DCDF),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 30),
          Text(
            'Campus & early-career hiring, built for clarity.',
            style: VoltareTheme.brandSerif(
              fontSize: 38,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Unified mobile & web portals for Candidates (with VCI Competency Reports & Voltare Vitae), Colleges, Recruiters, and Administrators.',
            style: VoltareTheme.bodySans(
              fontSize: 14,
              height: 1.55,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown when the College tab is used with an email that has a candidate
/// account. Nothing is changed from here: an administrator corrects it.
class _CandidateAccountDialog extends ConsumerStatefulWidget {
  const _CandidateAccountDialog();

  @override
  ConsumerState<_CandidateAccountDialog> createState() =>
      _CandidateAccountDialogState();
}

class _CandidateAccountDialogState
    extends ConsumerState<_CandidateAccountDialog> {
  final _institution = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _institution.dispose();
    super.dispose();
  }

  Future<void> _request() async {
    if (_institution.text.trim().length < 2) {
      setState(() => _error = 'Enter the name of your institution.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await ref
        .read(authProvider.notifier)
        .requestCollegeAccount(_institution.text);
    if (!mounted) return;
    if (error == null) return Navigator.of(context).pop('requested');
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('This email has a candidate account'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'If you meant to register a college, enter its name and the administrator will correct the account. Nothing saved in it is lost.',
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _institution,
              enabled: !_busy,
              maxLength: 180,
              decoration: const InputDecoration(
                labelText: 'College / Institution Name',
                counterText: '',
              ),
            ),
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
          ],
        ),
        actionsOverflowButtonSpacing: 8,
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop('open'),
            child: const Text('Open candidate account'),
          ),
          FilledButton(
            onPressed: _busy ? null : _request,
            child: const Text('Ask for correction'),
          ),
        ],
      );
}
