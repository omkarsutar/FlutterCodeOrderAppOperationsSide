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
  bool _isLoading = true;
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

      if (!mounted) return;
      setState(() {
        _notifications = List<Map<String, dynamic>>.from(rows);
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load notifications: $error';
        _isLoading = false;
      });
    }
  }

  Future<void> _openNotification(Map<String, dynamic> notification) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return;

    final notificationId = notification['notification_id'] as String;
    if (notification['read_at'] == null) {
      try {
        final readAt = DateTime.now().toUtc().toIso8601String();
        await _client
            .from('user_notifications')
            .update({'read_at': readAt})
            .eq('notification_id', notificationId)
            .eq('user_id', userId);

        if (!mounted) return;
        setState(() {
          notification['read_at'] = readAt;
        });
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not mark notification as read: $error'),
          ),
        );
        return;
      }
    }

    final poId = notification['po_id']?.toString();
    if (poId != null && poId.isNotEmpty) {
      context.go(PurchaseOrdersRoutesJson.viewPurchaseOrderRoute(poId));
    }
  }

  String _formatTimestamp(dynamic value) {
    final timestamp = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (timestamp == null) return '';
    return DateFormat('d MMM yyyy, h:mm a').format(timestamp);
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

    return RefreshIndicator(
      onRefresh: _loadNotifications,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _notifications.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final notification = _notifications[index];
          final isUnread = notification['read_at'] == null;

          return ListTile(
            leading: Icon(
              isUnread ? Icons.notifications_active : Icons.notifications_none,
              color: isUnread ? theme.colorScheme.primary : null,
            ),
            title: Text(
              notification['title']?.toString() ?? 'New purchase order',
              style: TextStyle(
                fontWeight: isUnread ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(notification['body']?.toString() ?? ''),
                const SizedBox(height: 4),
                Text(
                  _formatTimestamp(notification['created_at']),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            trailing: isUnread
                ? Icon(Icons.circle, size: 10, color: theme.colorScheme.primary)
                : null,
            onTap: () => _openNotification(notification),
          );
        },
      ),
    );
  }
}
