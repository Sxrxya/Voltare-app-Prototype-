import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../providers/voltare_providers.dart';

final candidateIdentityProvider = FutureProvider.autoDispose.family<Map, String>((ref, uid) async {
  final response = await ref.watch(dioClientProvider).raw.get<Map>('/api/candidate-id');
  return response.data!;
});

/// The candidate ID as a card: easy to read, copy and question.
class CandidateIdCard extends StatelessWidget {
  const CandidateIdCard({
    super.key,
    this.data,
    this.failed = false,
    required this.onRetry,
    required this.onVerifyEmail,
    required this.onCorrection,
  });

  /// The server's answer; null while it is loading.
  final Map? data;
  final bool failed;
  final VoidCallback onRetry;
  final VoidCallback onVerifyEmail;
  final VoidCallback onCorrection;

  @override
  Widget build(BuildContext context) {
    final id = '${data?['id'] ?? ''}';
    final review = data?['review'] == true;
    final state = data?['state'];
    final note = failed
        ? 'Your ID could not be loaded.'
        : data == null
            ? 'Loading your ID…'
            : review
                ? 'Recruitment is checking your details. You can still apply for jobs.'
                : id.isNotEmpty
                    ? 'Use this ID for applications, interviews and your VCI report.'
                    : state == 'verify_email'
                        ? 'Confirm your email address to get your ID.'
                        : 'Your ID appears here once your details are complete.';
    final (String, VoidCallback)? action = failed
        ? ('Try again', onRetry)
        : data == null
            ? null
            : state == 'verify_email' && id.isEmpty
                ? ('Confirm email', onVerifyEmail)
                : id.isNotEmpty || review
                    ? ('Request a correction', onCorrection)
                    : ('Check again', onRetry);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 10, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [VoltareColors.maroonHighlight, VoltareColors.maroonDeep],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.badge_outlined, size: 17, color: Color(0xFFF3DCDF)),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Candidate ID',
                style: VoltareTheme.bodySans(fontSize: 12.5, fontWeight: FontWeight.w600, color: const Color(0xFFF3DCDF)),
              ),
            ),
            if (review)
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: VoltareColors.warningBg, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  'Under review',
                  style: VoltareTheme.bodySans(fontSize: 11.5, fontWeight: FontWeight.w700, color: VoltareColors.warning),
                ),
              ),
          ]),
          if (id.isNotEmpty)
            Row(children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SelectableText(
                    id,
                    style: VoltareTheme.bodySans(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)
                        .copyWith(letterSpacing: .3, height: 1.35),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Copy candidate ID',
                icon: const Icon(Icons.copy_rounded, size: 19, color: Colors.white),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: id));
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(const SnackBar(content: Text('Candidate ID copied')));
                },
              ),
            ])
          else
            const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(note, style: VoltareTheme.bodySans(fontSize: 12.5, height: 1.4, color: const Color(0xFFF9EDEF))),
          ),
          if (action != null)
            Transform.translate(
              offset: const Offset(-12, 0),
              child: TextButton(
                onPressed: action.$2,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: Text(action.$1, style: const TextStyle(decoration: TextDecoration.underline, decorationColor: Colors.white)),
              ),
            )
          else
            const SizedBox(height: 10),
        ],
      ),
    );
  }
}
