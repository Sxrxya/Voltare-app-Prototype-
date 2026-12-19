import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/app_config.dart';
import '../core/theme/voltare_theme.dart';
import '../providers/voltare_providers.dart';
import '../services/fcm_notification_service.dart';
import '../widgets/voltare_ui.dart';

Future<void> showNotificationsSheet(
  BuildContext context,
  WidgetRef ref, {
  void Function(String route)? onNavigate,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: VoltareColors.cream,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => _NotificationsSheetBody(onNavigate: onNavigate),
  );
}

class _NotificationsSheetBody extends ConsumerWidget {
  const _NotificationsSheetBody({this.onNavigate});

  final void Function(String route)? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(voltareDataProvider);
    final items = data.notifications;
    final permissionStatus = ref.watch(fcmNotificationPermissionProvider);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      builder: (ctx, scrollController) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: VoltareColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Notifications',
                      style: VoltareTheme.brandSerif(fontSize: 26),
                    ),
                  ),
                  if (data.unreadNotificationsCount > 0)
                    TextButton(
                      onPressed: () => ref
                          .read(voltareDataProvider.notifier)
                          .markAllNotificationsRead(),
                      child: const Text('Mark all read'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (!AppConfig.demoMode && AppConfig.isAndroid)
                permissionStatus.when(
                  data: (status) => status == FcmPermissionStatus.denied ||
                          status == FcmPermissionStatus.notDetermined
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            'Notifications are not enabled. Allow them when prompted, or open Android Settings > Apps > Voltare > Notifications. If Android no longer shows a permission prompt, turn them on there.',
                            style: VoltareTheme.bodySans(
                              fontSize: 12,
                              color: VoltareColors.inkSecondary,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                  loading: () => const SizedBox.shrink(),
                  error: (error, _) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Could not check notification permission: $error',
                      style: VoltareTheme.bodySans(
                        fontSize: 12,
                        color: VoltareColors.danger,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: items.isEmpty
                    ? const EmptyStateCard(
                        icon: Icons.notifications_none_rounded,
                        title: 'You are all caught up',
                        subtitle:
                            'Stage updates, campus drives, and verification alerts will appear here.',
                      )
                    : ListView.separated(
                        controller: scrollController,
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (ctx, idx) {
                          final n = items[idx];
                          return VoltareCard(
                            padding: const EdgeInsets.all(14),
                            onTap: () async {
                              await ref
                                  .read(voltareDataProvider.notifier)
                                  .markNotificationRead(n.id);
                              if (n.relatedRoute != null &&
                                  onNavigate != null &&
                                  ctx.mounted) {
                                Navigator.of(ctx).pop();
                                onNavigate!(n.relatedRoute!);
                              }
                            },
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  margin: const EdgeInsets.only(top: 5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: n.read
                                        ? VoltareColors.border
                                        : VoltareColors.maroon,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        n.title,
                                        style: VoltareTheme.bodySans(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        n.message,
                                        style: VoltareTheme.bodySans(
                                          fontSize: 12.5,
                                          color: VoltareColors.inkSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        formatShortDate(n.createdAt),
                                        style: VoltareTheme.bodySans(
                                          fontSize: 11,
                                          color: VoltareColors.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
