import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/widgets/shared_widget_barrel.dart';
import '../purchase_orders/purchase_order_barrel.dart';

class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  List<Map<String, dynamic>> _notifications = [];
  Map<String, Map<String, dynamic>> _purchaseOrderDetailsById = {};
  bool _isLoading = true;
  bool _showUnreadOnly = false;
  String? _loadError;

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  Future<void> _loadNotifications() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      setState(() {
        _isLoading = false;
        _loadError = 'Sign in to view notifications.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final rows = await _client
          .from('user_notifications')
          .select('notification_id, po_id, title, body, created_at, read_at')
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(100);

      final notifications = List<Map<String, dynamic>>.from(rows);
      final deletedUnreadNotifications = notifications
          .where(
            (notification) =>
                notification['po_id'] == null &&
                notification['read_at'] == null,
          )
          .toList();

      if (deletedUnreadNotifications.isNotEmpty) {
        final readAt = DateTime.now().toUtc().toIso8601String();
        final notificationIds = deletedUnreadNotifications
            .map((notification) => notification['notification_id'] as String)
            .toList();

        await _client
            .from('user_notifications')
            .update({'read_at': readAt})
            .eq('user_id', userId)
            .inFilter('notification_id', notificationIds)
            .isFilter('read_at', null);

        for (final notification in deletedUnreadNotifications) {
          notification['read_at'] = readAt;
        }
      }

      final legacyPoIds = notifications
          .where((notification) {
            final body = notification['body']?.toString();
            return notification['po_id'] != null &&
                (body == 'A new purchase order is ready to review.' ||
                    body?.startsWith('PO ID: ') == true);
          })
          .map((notification) => notification['po_id'].toString())
          .toSet()
          .toList();
      var purchaseOrderDetailsById = <String, Map<String, dynamic>>{};
      String? detailsLoadWarning;

      if (legacyPoIds.isNotEmpty) {
        try {
          final orderRows = await _client
              .from('view_purchase_orders')
              .select('po_id, po_shop_id_label, po_route_id_label')
              .inFilter('po_id', legacyPoIds);

          purchaseOrderDetailsById = {
            for (final order in orderRows)
              order['po_id'].toString(): Map<String, dynamic>.from(order),
          };
        } catch (error) {
          detailsLoadWarning =
              'Could not load shop and route details for older notifications: $error';
        }
      }

      if (!mounted) return;
      setState(() {
        _notifications = notifications;
        _purchaseOrderDetailsById = purchaseOrderDetailsById;
        _isLoading = false;
      });
      if (detailsLoadWarning != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(detailsLoadWarning)));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load notifications: $error';
        _isLoading = false;
      });
    }
  }

  void _openNotification(Map<String, dynamic> notification) {
    final poId = notification['po_id']?.toString();
    if (poId != null && poId.isNotEmpty) {
      context.goNamed(
        PurchaseOrdersRoutesJson.listRouteName,
        queryParameters: {'openPoId': poId},
      );
    }
  }

  String _formatTimestamp(dynamic value, {bool timeOnly = false}) {
    final timestamp = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (timestamp == null) return '';
    return DateFormat(
      timeOnly ? 'h:mm a' : 'd MMM yyyy, h:mm a',
    ).format(timestamp);
  }

  String _dayGroupLabel(dynamic value) {
    final timestamp = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (timestamp == null) return 'Earlier';

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final date = DateTime(timestamp.year, timestamp.month, timestamp.day);

    if (date == today) return 'Today';
    if (date == yesterday) return 'Yesterday';
    return DateFormat('d MMM yyyy').format(date);
  }

  List<_NotificationGroup> _groupNotificationsByDay(
    List<Map<String, dynamic>> notifications,
  ) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final notification in notifications) {
      final label = _dayGroupLabel(notification['created_at']);
      groups.putIfAbsent(label, () => []).add(notification);
    }
    return groups.entries
        .map((entry) => _NotificationGroup(label: entry.key, items: entry.value))
        .toList();
  }

  String _notificationTitle(Map<String, dynamic> notification) {
    final title = notification['title']?.toString() ?? 'New purchase order';
    final poId = notification['po_id']?.toString();
    if (poId != null && title == 'New purchase order') {
      return 'New purchase order #${poId.substring(0, 8).toUpperCase()}';
    }
    return title;
  }

  String _notificationBody(Map<String, dynamic> notification) {
    if (notification['po_id'] == null) {
      return 'This purchase order was deleted.';
    }

    final body =
        notification['body']?.toString() ??
        'A new purchase order is ready to review.';
    if (body == 'A new purchase order is ready to review.' ||
        body.startsWith('PO ID: ')) {
      final poId = notification['po_id'].toString();
      final order = _purchaseOrderDetailsById[poId];
      final shopName = order?['po_shop_id_label']?.toString();
      final routeName = order?['po_route_id_label']?.toString();
      final details = <String>[
        if (shopName != null && shopName.isNotEmpty) 'Shop: $shopName',
        if (routeName != null && routeName.isNotEmpty) 'Route: $routeName',
      ];
      if (details.isNotEmpty) return details.join(' • ');
      if (body.startsWith('PO ID: ')) return body;
      return 'PO ID: $poId';
    }
    return body;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: const CustomAppBar(title: 'Notifications', showBack: false),
      drawer: const CustomDrawer(),
      body: _buildBody(theme),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _loadNotifications,
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }

    if (_notifications.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadNotifications,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 140),
            Icon(Icons.notifications_none, size: 56),
            SizedBox(height: 12),
            Center(child: Text('No notifications yet')),
          ],
        ),
      );
    }

    final unreadCount = _notifications
        .where((notification) => notification['read_at'] == null)
        .length;
    final visibleNotifications = _showUnreadOnly
        ? _notifications
              .where((notification) => notification['read_at'] == null)
              .toList()
        : _notifications;
    final groups = _groupNotificationsByDay(visibleNotifications);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              ChoiceChip(
                label: Text('All (${_notifications.length})'),
                selected: !_showUnreadOnly,
                onSelected: (_) => setState(() => _showUnreadOnly = false),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text('Unread ($unreadCount)'),
                selected: _showUnreadOnly,
                onSelected: (_) => setState(() => _showUnreadOnly = true),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadNotifications,
            child: visibleNotifications.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: 140),
                      Icon(Icons.mark_email_read_outlined, size: 56),
                      SizedBox(height: 12),
                      Center(child: Text('No unread notifications')),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: groups.length,
                    itemBuilder: (context, groupIndex) {
                      final group = groups[groupIndex];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            color: theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  group.label,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  '${group.items.length}',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ...List.generate(group.items.length, (itemIndex) {
                            final notification = group.items[itemIndex];
                            final isUnread = notification['read_at'] == null;
                            final isPurchaseOrderDeleted =
                                notification['po_id'] == null;
                            final showTimeOnly = group.label != 'Earlier';

                            return Column(
                              children: [
                                ListTile(
                                  leading: Icon(
                                    isUnread
                                        ? Icons.notifications_active
                                        : Icons.notifications_none,
                                    color: isUnread
                                        ? theme.colorScheme.primary
                                        : null,
                                  ),
                                  title: Text(
                                    _notificationTitle(notification),
                                    style: TextStyle(
                                      fontWeight: isUnread
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                    ),
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(_notificationBody(notification)),
                                      const SizedBox(height: 4),
                                      Text(
                                        _formatTimestamp(
                                          notification['created_at'],
                                          timeOnly: showTimeOnly,
                                        ),
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                  trailing: isUnread
                                      ? Icon(
                                          Icons.circle,
                                          size: 10,
                                          color: theme.colorScheme.primary,
                                        )
                                      : null,
                                  onTap: isPurchaseOrderDeleted
                                      ? null
                                      : () => _openNotification(notification),
                                ),
                                if (itemIndex < group.items.length - 1)
                                  const Divider(height: 1),
                              ],
                            );
                          }),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _NotificationGroup {
  final String label;
  final List<Map<String, dynamic>> items;

  const _NotificationGroup({required this.label, required this.items});
}
