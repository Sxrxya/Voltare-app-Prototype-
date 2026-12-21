import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../providers/voltare_providers.dart';
import '../screens/notifications_sheet.dart';
import 'voltare_logo.dart';

class VoltareNavItem {
  const VoltareNavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class VoltareShellScaffold extends ConsumerWidget {
  const VoltareShellScaffold({
    super.key,
    required this.portalTitle,
    required this.userName,
    required this.userSubtitle,
    required this.navItems,
    required this.currentIndex,
    required this.onSelectIndex,
    required this.body,
    this.pageTitles,
    this.onOpenProfile,
    this.floatingActionButton,
    this.onNavigateRoute,
  });

  final String portalTitle;
  final String userName;
  final String userSubtitle;
  final List<VoltareNavItem> navItems;
  final int currentIndex;
  final ValueChanged<int> onSelectIndex;
  final Widget body;
  final List<String>? pageTitles;
  final VoidCallback? onOpenProfile;
  final Widget? floatingActionButton;
  final void Function(String route)? onNavigateRoute;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(voltareDataProvider).unreadNotificationsCount;
    final safeIndex =
        currentIndex.clamp(0, navItems.isEmpty ? 0 : navItems.length - 1);
    final mobileTitle = (pageTitles != null && safeIndex < pageTitles!.length)
        ? pageTitles![safeIndex]
        : null;

    return PopScope(
      canPop: safeIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && safeIndex != 0) {
          onSelectIndex(0);
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 860;

        if (isWide) {
          return Scaffold(
            floatingActionButton: floatingActionButton,
            body: Row(
              children: [
                Container(
                  width: 256,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      right: BorderSide(color: VoltareColors.border),
                    ),
                  ),
                  child: SafeArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0xFF7A1A2D),
                                VoltareColors.maroon,
                              ],
                            ),
                          ),
                          child: Row(
                            children: [
                              const VoltareWingedLogo(
                                width: 32,
                                height: 29,
                                lightOnMaroon: true,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'VOLTARE',
                                      style: VoltareTheme.brandSerif(
                                        fontSize: 21,
                                        color: Colors.white,
                                        letterSpacing: 2.2,
                                      ),
                                    ),
                                    Text(
                                      portalTitle,
                                      style: VoltareTheme.bodySans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFFF3DCDF),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            itemCount: navItems.length,
                            itemBuilder: (ctx, idx) {
                              final item = navItems[idx];
                              final selected = idx == safeIndex;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: ListTile(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  selected: selected,
                                  selectedTileColor: VoltareColors.maroonSoft,
                                  leading: Icon(
                                    selected ? item.selectedIcon : item.icon,
                                    color: selected
                                        ? VoltareColors.maroon
                                        : VoltareColors.inkSecondary,
                                  ),
                                  title: Text(
                                    item.label,
                                    style: VoltareTheme.bodySans(
                                      fontSize: 13.5,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? VoltareColors.maroon
                                          : VoltareColors.ink,
                                    ),
                                  ),
                                  onTap: () => onSelectIndex(idx),
                                ),
                              );
                            },
                          ),
                        ),
                        const Divider(),
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              InkWell(
                                onTap: onOpenProfile,
                                borderRadius: BorderRadius.circular(10),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Row(
                                    children: [
                                      const CircleAvatar(
                                        radius: 16,
                                        backgroundColor:
                                            VoltareColors.maroonSoft,
                                        child: Icon(
                                          Icons.person_rounded,
                                          size: 18,
                                          color: VoltareColors.maroon,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              userName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: VoltareTheme.bodySans(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              userSubtitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: VoltareTheme.bodySans(
                                                fontSize: 11.5,
                                                color:
                                                    VoltareColors.inkSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      ref.read(authProvider.notifier).signOut(),
                                  icon: const Icon(
                                    Icons.logout_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Sign Out'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      _DesktopTopBar(
                        title: mobileTitle ?? navItems[safeIndex].label,
                        unreadCount: unread,
                        onOpenNotifications: () => showNotificationsSheet(
                          context,
                          ref,
                          onNavigate: onNavigateRoute,
                        ),
                        onOpenProfile: onOpenProfile,
                      ),
                      Expanded(child: body),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(
            toolbarHeight: (safeIndex == 0 || mobileTitle == null) ? 72.0 : 56.0,
            flexibleSpace: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF7A1A2D),
                    VoltareColors.maroon,
                  ],
                ),
              ),
            ),
            title: (safeIndex == 0 || mobileTitle == null)
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Image.asset(
                        'assets/images/voltare_app_icon.png',
                        height: 32,
                        color: Colors.white,
                        colorBlendMode: BlendMode.srcIn,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'voltare',
                        style: GoogleFonts.cormorantSc(
                          fontSize: 17,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                        ),
                      ),
                      Text(
                        'talent elevated',
                        style: GoogleFonts.cormorantSc(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.85),
                          letterSpacing: 1.0,
                        ),
                      ),
                    ],
                  )
                : Text(mobileTitle),
            actions: [
              Stack(
                children: [
                  IconButton(
                    tooltip: 'Notifications',
                    onPressed: () => showNotificationsSheet(
                      context,
                      ref,
                      onNavigate: onNavigateRoute,
                    ),
                    icon: const Icon(Icons.notifications_rounded),
                  ),
                  if (unread > 0)
                    Positioned(
                      right: 10,
                      top: 10,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: VoltareColors.notifPinkDot,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: VoltareColors.maroon,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (onOpenProfile != null)
                Padding(
                  padding: const EdgeInsets.only(right: 12, left: 2),
                  child: InkWell(
                    onTap: onOpenProfile,
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.45),
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.person_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                  ),
                )
              else
                IconButton(
                  tooltip: 'Sign Out',
                  onPressed: () => ref.read(authProvider.notifier).signOut(),
                  icon: const Icon(Icons.logout_rounded, size: 20),
                ),
            ],
          ),
          floatingActionButton: floatingActionButton,
          body: body,
          bottomNavigationBar: NavigationBar(
            selectedIndex: safeIndex,
            onDestinationSelected: onSelectIndex,
            backgroundColor: Colors.white,
            indicatorColor: VoltareColors.maroonSoft,
            destinations: navItems
                .map(
                  (item) => NavigationDestination(
                    icon: Icon(item.icon),
                    selectedIcon: Icon(
                      item.selectedIcon,
                      color: VoltareColors.maroon,
                    ),
                    label: item.label,
                  ),
                )
                .toList(),
          ),
        );
      },
      ),
    );
  }
}

class _DesktopTopBar extends StatelessWidget {
  const _DesktopTopBar({
    required this.title,
    required this.unreadCount,
    required this.onOpenNotifications,
    this.onOpenProfile,
  });

  final String title;
  final int unreadCount;
  final VoidCallback onOpenNotifications;
  final VoidCallback? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: VoltareColors.border)),
      ),
      child: Row(
        children: [
          Text(
            title,
            style: VoltareTheme.brandSerif(fontSize: 24),
          ),
          const Spacer(),
          if (AppConfig.demoMode)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                color: VoltareColors.warningBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'DEMO MODE',
                style: VoltareTheme.bodySans(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: VoltareColors.warning,
                ),
              ),
            ),
          IconButton(
            onPressed: onOpenNotifications,
            icon: Badge(
              isLabelVisible: unreadCount > 0,
              label: Text('$unreadCount'),
              child: const Icon(Icons.notifications_none_rounded),
            ),
          ),
          if (onOpenProfile != null)
            IconButton(
              tooltip: 'My Profile',
              onPressed: onOpenProfile,
              icon: const Icon(Icons.account_circle_outlined),
            ),
        ],
      ),
    );
  }
}
