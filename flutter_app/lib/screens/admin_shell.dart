import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../providers/voltare_providers.dart';
import 'admin_dashboard_screen.dart';
import 'admin_setup_screen.dart';

class AdminShell extends ConsumerWidget {
  const AdminShell({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authProvider.select((auth) => auth.user?.adminAccess?.state));
    return state == null || state == 'active'
        ? const AdminDashboardScreen()
        : AdminSetupScreen(key: ValueKey(state));
  }
}
