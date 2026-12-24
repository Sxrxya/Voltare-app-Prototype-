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
    this.useLuxuryCandidateChrome = false,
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
  final bool useLuxuryCandidateChrome;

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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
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
                                                  color: VoltareColors
                                                      .inkSecondary,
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
                                    onPressed: () => ref
                                        .read(authProvider.notifier)
                                        .signOut(),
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

          if (useLuxuryCandidateChrome) {
            return Scaffold(
              backgroundColor: const Color(0xFFF7F3EF),
              floatingActionButton: floatingActionButton,
              body: Column(
                children: [
                  _LuxuryCandidateHeader(
                    title: safeIndex == 0 ? null : mobileTitle,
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
              bottomNavigationBar: _FloatingLuxuryNavBar(
                navItems: navItems,
                selectedIndex: safeIndex,
                onSelectIndex: onSelectIndex,
              ),
            );
          }

          return Scaffold(
            appBar: AppBar(
              toolbarHeight:
                  (safeIndex == 0 || mobileTitle == null) ? 72.0 : 56.0,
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

class _LuxuryCandidateHeader extends StatelessWidget {
  const _LuxuryCandidateHeader({
    this.title,
    required this.unreadCount,
    required this.onOpenNotifications,
    this.onOpenProfile,
  });

  static const Color _burgundy = Color(0xFF7D1128);
  static const Color _ivory = Color(0xFFF7F3EF);

  /// Page title beside the symbol. Null on Home, which shows only the symbol.
  final String? title;
  final int unreadCount;
  final VoidCallback onOpenNotifications;
  final VoidCallback? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    return ClipPath(
      clipper: _CurvedHeaderClipper(),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(18, topPad + 10, 18, 22),
        decoration: const BoxDecoration(
          color: _burgundy,
        ),
        child: CustomPaint(
          painter: _HeaderWavePainter(),
          child: Row(
            children: [
              const VoltareSymbol(height: 36, color: _ivory),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VoltareTheme.bodySans(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: _ivory,
                  ),
                ),
              ),
              Stack(
                children: [
                  InkWell(
                    onTap: onOpenNotifications,
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _ivory.withValues(alpha: 0.14),
                      ),
                      child: const Icon(
                        Icons.notifications_rounded,
                        size: 20,
                        color: _ivory,
                      ),
                    ),
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _ivory,
                          shape: BoxShape.circle,
                          border: Border.all(color: _burgundy, width: 1.5),
                        ),
                      ),
                    ),
                ],
              ),
              if (onOpenProfile != null) ...[
                const SizedBox(width: 10),
                InkWell(
                  onTap: onOpenProfile,
                  borderRadius: BorderRadius.circular(99),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _ivory.withValues(alpha: 0.14),
                      border: Border.all(
                        color: _ivory.withValues(alpha: 0.38),
                        width: 1.2,
                      ),
                    ),
                    child: const Icon(
                      Icons.person_rounded,
                      size: 20,
                      color: _ivory,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CurvedHeaderClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path()
      ..lineTo(0, size.height - 14)
      ..cubicTo(
        size.width * 0.25,
        size.height + 2,
        size.width * 0.55,
        size.height - 20,
        size.width,
        size.height - 6,
      )
      ..lineTo(size.width, 0)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _HeaderWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;
    final path = Path()
      ..moveTo(size.width * 0.35, 0)
      ..quadraticBezierTo(
        size.width * 0.62,
        size.height * 0.65,
        size.width,
        size.height * 0.2,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * 0.2, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FloatingLuxuryNavBar extends StatelessWidget {
  const _FloatingLuxuryNavBar({
    required this.navItems,
    required this.selectedIndex,
    required this.onSelectIndex,
  });

  static const Color _burgundy = Color(0xFF7D1128);

  final List<VoltareNavItem> navItems;
  final int selectedIndex;
  final ValueChanged<int> onSelectIndex;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(32),
            border: Border.all(
              color: _burgundy.withValues(alpha: 0.08),
            ),
            boxShadow: [
              BoxShadow(
                color: _burgundy.withValues(alpha: 0.10),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: List.generate(navItems.length, (idx) {
              final item = navItems[idx];
              final selected = idx == selectedIndex;
              return Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => onSelectIndex(idx),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? _burgundy.withValues(alpha: 0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Icon(
                          selected ? item.selectedIcon : item.icon,
                          size: 21,
                          color: selected
                              ? _burgundy
                              : _burgundy.withValues(alpha: 0.68),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          item.label,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VoltareTheme.bodySans(
                            fontSize: 11.5,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w600,
                            color: selected
                                ? _burgundy
                                : _burgundy.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
