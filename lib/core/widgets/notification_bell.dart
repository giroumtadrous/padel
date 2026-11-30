import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/services/notifications_repository.dart';

/// Bell with an unread badge. Tapping a notification opens the screen it is
/// about (its `route`, or the booking it refers to).
class NotificationBell extends StatelessWidget {
  final String userId;
  final Color iconColor;
  const NotificationBell({super.key, required this.userId, this.iconColor = AppColors.textOnDark});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AppNotification>>(
      stream: context.read<NotificationsRepository>().userNotifications(userId),
      builder: (context, snap) {
        final notifications = snap.data ?? const <AppNotification>[];
        final unreadCount = notifications.where((n) => !n.read).length;

        return IconButton(
          tooltip: unreadCount > 0 ? '$unreadCount unread notifications' : 'Notifications',
          onPressed: () => _showNotifications(context),
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(
                unreadCount > 0 ? Icons.notifications_active_rounded : Icons.notifications_outlined,
                size: 24,
                color: iconColor,
              ),
              if (unreadCount > 0)
                Positioned(
                  top: -5,
                  right: -6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Text(
                      unreadCount > 9 ? '9+' : '$unreadCount',
                      style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _showNotifications(BuildContext context) {
    final repo = context.read<NotificationsRepository>();
    showModalBottomSheet(
      useRootNavigator: true, // draw above the floating tab bar
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (_, scrollCtrl) => StreamBuilder<List<AppNotification>>(
          stream: repo.userNotifications(userId),
          builder: (_, snap) {
            final notifications = snap.data ?? const <AppNotification>[];
            final unread = notifications.where((n) => !n.read).toList();
            return Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.divider, borderRadius: BorderRadius.circular(2)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
                  child: Row(
                    children: [
                      Expanded(child: Text('Notifications', style: Theme.of(context).textTheme.headlineMedium)),
                      if (unread.isNotEmpty)
                        TextButton(
                          onPressed: () {
                            for (final n in unread) {
                              repo.markRead(n.id);
                            }
                          },
                          child: const Text('Mark all read'),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: notifications.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(32),
                            child: Text('No notifications yet', style: TextStyle(color: AppColors.textSecondary)),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.only(bottom: 24),
                          itemCount: notifications.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
                          itemBuilder: (_, i) {
                            final n = notifications[i];
                            final (icon, color) = _iconFor(n);
                            final target = n.target;
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                              tileColor: n.read ? null : AppColors.primary.withValues(alpha: 0.04),
                              leading: CircleAvatar(
                                backgroundColor: color.withValues(alpha: 0.12),
                                child: Icon(icon, color: color, size: 21),
                              ),
                              title: Text(
                                n.title,
                                style: TextStyle(
                                  fontWeight: n.read ? FontWeight.w500 : FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              subtitle: Text(n.message),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(_ago(n.createdAt), style: const TextStyle(fontSize: 11, color: AppColors.textHint)),
                                  if (target != null)
                                    const Icon(Icons.chevron_right_rounded, color: AppColors.textHint),
                                ],
                              ),
                              onTap: () {
                                if (!n.read) repo.markRead(n.id);
                                Navigator.pop(sheetContext);
                                if (target != null) context.go(target);
                              },
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static (IconData, Color) _iconFor(AppNotification n) {
    switch (n.type) {
      case 'payment_approved':
        return (Icons.verified_rounded, AppColors.success);
      case 'payment_rejected':
      case 'booking_cancelled':
        return (Icons.cancel_rounded, AppColors.error);
      case 'booking_reminder':
        return (Icons.alarm_rounded, AppColors.secondary);
      case 'payment_review':
        return (Icons.fact_check_rounded, AppColors.primary);
      case 'new_booking':
        return (Icons.event_available_rounded, AppColors.secondary);
      case 'payout':
        return (Icons.payments_rounded, AppColors.success);
      case 'slot_free':
        return (Icons.notifications_active_rounded, AppColors.success);
      case 'payout_request':
        return (Icons.front_hand_rounded, AppColors.warning);
      default:
        return (Icons.notifications_rounded, AppColors.navy);
    }
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'now';
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) return '${d.inHours}h';
    if (d.inDays < 7) return '${d.inDays}d';
    return DateFormat('d MMM').format(t);
  }
}
