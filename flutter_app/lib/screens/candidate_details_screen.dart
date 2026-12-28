import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../providers/voltare_providers.dart';
import '../widgets/account_actions.dart';
import '../widgets/candidate_details_form.dart';
import '../widgets/voltare_logo.dart';

/// Asked once, before anything else, when a candidate account lacks what its
/// ID is made of: after Google, and for accounts made before these questions.
class CandidateDetailsScreen extends ConsumerStatefulWidget {
  const CandidateDetailsScreen({super.key});

  @override
  ConsumerState<CandidateDetailsScreen> createState() => _CandidateDetailsScreenState();
}

class _CandidateDetailsScreenState extends ConsumerState<CandidateDetailsScreen> {
  final _form = GlobalKey<FormState>();
  final _details = CandidateDetailsController();
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _prefill() async {
    final saved = await ref.read(authProvider.notifier).loadCandidateDetails();
    if (!mounted) return;
    setState(() {
      _details.fill(saved);
      _loading = false;
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) {
      setState(() => _error = 'Complete the fields marked in red.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    // Once saved, the router opens the home page.
    final error = await ref.read(authProvider.notifier).saveCandidateDetails(_details.value);
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = ref.watch(authProvider).user?.email ?? '';
    return Scaffold(
      backgroundColor: VoltareColors.cream,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: VoltareWingedLogo(width: 50, height: 46)),
                  const SizedBox(height: 10),
                  Text(
                    'Tell us about your studies',
                    textAlign: TextAlign.center,
                    style: VoltareTheme.bodySans(fontSize: 21, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Your candidate ID is made from these details. You need it for applications and your VCI report.',
                    textAlign: TextAlign.center,
                    style: VoltareTheme.bodySans(
                      fontSize: 13,
                      height: 1.45,
                      color: VoltareColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 60),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else ...[
                    Form(
                      key: _form,
                      child: CandidateDetailsFields(controller: _details, enabled: !_busy),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Text(
                          _error!,
                          style: VoltareTheme.bodySans(fontSize: 13, color: VoltareColors.danger),
                        ),
                      ),
                    const SizedBox(height: 18),
                    ElevatedButton(
                      onPressed: _busy ? null : _save,
                      child: Text(_busy ? 'Creating your ID…' : 'Save and continue'),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: _busy ? null : () => ref.read(authProvider.notifier).signOut(),
                    child: Text('Not $email? Sign out', textAlign: TextAlign.center),
                  ),
                  const PolicyLinks(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
