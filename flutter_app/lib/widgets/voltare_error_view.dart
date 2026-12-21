import 'package:material_ui/material_ui.dart';
import '../core/theme/voltare_theme.dart';

class VoltareErrorView extends StatelessWidget {
  const VoltareErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFFFCFAF9),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/images/voltare_error_404.png',
                    fit: BoxFit.contain,
                    height: 300,
                    semanticLabel: 'Illustration of a broken bridge',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '404',
                    style: VoltareTheme.brandSerif(
                      fontSize: 46,
                      fontWeight: FontWeight.w800,
                      color: VoltareColors.maroon,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'We hit a roadblock',
                    textAlign: TextAlign.center,
                    style: VoltareTheme.bodySans(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: VoltareTheme.bodySans(
                      fontSize: 14,
                      color: VoltareColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: onRetry,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
