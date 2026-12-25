import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/widgets/shared_widget_barrel.dart';

class NotificationAnalyticsPage extends StatefulWidget {
  const NotificationAnalyticsPage({super.key});

  @override
  State<NotificationAnalyticsPage> createState() =>
      _NotificationAnalyticsPageState();
}

class _NotificationAnalyticsPageState extends State<NotificationAnalyticsPage> {
  final _client = Supabase.instance.client;
  List<Map<String, dynamic>> _routes = [];
  Map<String, dynamic> _data = {};
  String? _routeId;
  String _campaignType = 'all';
  String _campaignStatus = 'all';
  String _campaignSearch = '';
  String? _error;
  bool _loading = true;
  int _request = 0;
  late DateTimeRange _range;

  @override
  void initState() {
    super.initState();
    _range = _lastDays(30);
    _load();
  }

  DateTimeRange _lastDays(int days) {
    final now = DateTime.now();
    return DateTimeRange(
      start: DateTime(now.year, now.month, now.day - days + 1),
      end: DateTime(now.year, now.month, now.day),
    );
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final end = DateTime(
        _range.end.year,
        _range.end.month,
        _range.end.day + 1,
      );
      final result = await _client.rpc(
        'notification_analytics',
        params: {
          'p_from': _range.start.toUtc().toIso8601String(),
          'p_to': end.toUtc().toIso8601String(),
          'p_route_id': _routeId,
        },
      );
      final routes = await _client
          .from('routes')
          .select('route_id, route_name')
          .order('route_name');
      if (!mounted || request != _request) return;
      setState(() {
        _data = Map<String, dynamic>.from(result as Map);
        _routes = List<Map<String, dynamic>>.from(routes);
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : [];
  int _number(dynamic value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  String _rate(dynamic part, dynamic total) => _number(total) == 0
      ? '—'
      : '${(100 * _number(part) / _number(total)).toStringAsFixed(1)}%';
  String _date(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    return date == null
        ? '—'
        : DateFormat('d MMM yyyy, h:mm a').format(date.toLocal());
  }

  String _label(dynamic value) =>
      (value?.toString() ?? 'Unknown').replaceAll('_', ' ');

  Future<void> _chooseDates() async {
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _range,
    );
    if (selected == null || !mounted) return;
    setState(() => _range = selected);
    await _load();
  }

  Future<void> _details(String kind, String id, String title) async {
    final future = _client.rpc(
      'notification_analytics_details',
      params: {'p_kind': kind, 'p_id': id},
    );
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 520,
          child: FutureBuilder<dynamic>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const SizedBox(
                  height: 100,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError)
                return Text('Could not load details: ${snapshot.error}');
              final data = _map(snapshot.data);
              final recipients = _rows(data['recipients']);
              final shops = _rows(data['shops']);
              return ListView(
                shrinkWrap: true,
                children: [
                  if (shops.isNotEmpty) ...[
                    Text(
                      'Selected shops',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    for (final shop in shops)
                      ListTile(
                        dense: true,
                        title: Text('${shop['shop_name']}'),
                      ),
                  ],
                  Text(
                    'Recipient records',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (recipients.isEmpty)
                    const Text('No recipient records available.'),
                  for (final row in recipients)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        row['user_name']?.toString() ?? 'Unknown user',
                      ),
                      subtitle: Text(
                        '${row['role_name'] ?? 'Unknown role'} • ${_label(row['status'])} • ${_number(row['attempt_count'])} attempts\n'
                        'FCM accepted: ${_date(row['accepted_at'])}\nRead: ${_date(row['read_at'])}'
                        '${row['last_error'] == null ? '' : '\n${row['last_error']}'}',
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: Theme.of(context).textTheme.headlineSmall),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    ),
  );

  Widget _metrics(Map<String, dynamic> values, List<(String, String)> fields) =>
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final field in fields)
            _metric(field.$1, '${_number(values[field.$2])}'),
        ],
      );

  Widget _overview() {
    final c = _map(_data['campaign_totals']);
    final p = _map(_data['po_totals']);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(
          'Retailer campaigns',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        _metrics(c, [
          ('Campaigns', 'campaigns'),
          ('Sent campaigns', 'sent_campaigns'),
          ('Partial campaigns', 'partial_campaigns'),
          ('Failed campaigns', 'failed_campaigns'),
          ('Scheduled', 'scheduled_campaigns'),
          ('FCM accepted', 'sent'),
          ('Failed devices', 'failed'),
          ('Pending devices', 'pending'),
          ('Read records', 'read_count'),
        ]),
        Text(
          'Read rate of accepted device records: ${_rate(c['read_count'], c['sent'])}',
        ),
        Text(
          'Campaign device acceptance rate: ${_rate(c['sent'], c['devices'])}',
        ),
        const SizedBox(height: 20),
        Text(
          'Purchase order alerts',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        _metrics(p, [
          ('Events', 'events'),
          ('Tracked events', 'tracked_events'),
          ('FCM accepted', 'sent'),
          ('Failed devices', 'failed'),
          ('Pending events', 'pending_events'),
          ('Failed events', 'failed_events'),
          ('Inbox records', 'inbox_count'),
          ('Read records', 'read_count'),
        ]),
        Text('Inbox read rate: ${_rate(p['read_count'], p['inbox_count'])}'),
        Text(
          'Tracked PO device acceptance rate: ${_rate(p['sent'], p['devices'])}',
        ),
        for (final row in _rows(_data['po_role_reads']))
          ListTile(
            dense: true,
            title: Text('${row['role_name']} inbox'),
            subtitle: Text(
              '${row['read_count']} of ${row['inbox_count']} read',
            ),
            trailing: Text(_rate(row['read_count'], row['inbox_count'])),
          ),
        const SizedBox(height: 16),
        const Text(
          'FCM acceptance confirms the send request was accepted. Read times come from the app. '
          'PO device tracking begins after the new Edge Function is deployed.',
        ),
      ],
    );
  }

  Widget _campaigns() {
    final rows = _rows(_data['campaigns'])
        .where(
          (row) =>
              (_campaignType == 'all' ||
                  row['campaign_type'] == _campaignType) &&
              (_campaignStatus == 'all' || row['status'] == _campaignStatus) &&
              ('${row['title']} ${row['route_name']}'.toLowerCase().contains(
                _campaignSearch,
              )),
        )
        .toList();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('Latest 200 campaigns in the selected range'),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search campaign or route',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (value) =>
              setState(() => _campaignSearch = value.trim().toLowerCase()),
        ),
        Wrap(
          spacing: 16,
          children: [
            DropdownButton<String>(
              value: _campaignType,
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All types')),
                DropdownMenuItem(
                  value: 'delivery_reminder',
                  child: Text('Delivery reminder'),
                ),
                DropdownMenuItem(value: 'offer', child: Text('Offer')),
              ],
              onChanged: (value) =>
                  setState(() => _campaignType = value ?? 'all'),
            ),
            DropdownButton<String>(
              value: _campaignStatus,
              items: [
                for (final status in [
                  'all',
                  'scheduled',
                  'processing',
                  'sent',
                  'partially_sent',
                  'failed',
                  'cancelled',
                ])
                  DropdownMenuItem(value: status, child: Text(_label(status))),
              ],
              onChanged: (value) =>
                  setState(() => _campaignStatus = value ?? 'all'),
            ),
          ],
        ),
        if (rows.isEmpty) const Text('No campaigns found.'),
        for (final row in rows)
          Card(
            child: ListTile(
              title: Text(row['title']?.toString() ?? 'Campaign'),
              subtitle: Text(
                '${row['route_name'] ?? 'Unknown route'} • ${_label(row['campaign_type'])} • '
                '${_label(row['status'])}\nCreated ${_date(row['created_at'])} • Scheduled ${_date(row['scheduled_at'])}\n'
                '${row['created_by_name'] ?? 'Unknown creator'} • ${_number(row['shop_count'])} shops\n'
                'Accepted ${row['sent']} • Failed ${row['failed']} • Pending ${row['pending']} • '
                'Read ${row['read_count']} (${_rate(row['read_count'], row['sent'])})'
                '\nAttempts ${row['attempts']} • First accepted ${_date(row['first_sent_at'])} • Last ${_date(row['last_sent_at'])}'
                '${row['last_error'] == null ? '' : '\n${row['last_error']}'}',
              ),
              onTap: () => _details(
                'campaign',
                row['campaign_id'].toString(),
                'Campaign details',
              ),
            ),
          ),
      ],
    );
  }

  Widget _po() {
    final rows = _rows(_data['po_events']);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('Latest 200 PO notification events in the selected range'),
        if (rows.isEmpty) const Text('No PO events found.'),
        for (final row in rows)
          Card(
            child: ListTile(
              title: Text(
                '${row['shop_name'] ?? 'Unknown shop'} • ${row['route_name'] ?? 'Unknown route'}',
              ),
              subtitle: Text(
                '${_date(row['created_at'])} • ${_label(row['delivery_status'])}\n'
                '${row['push_snapshot_at'] == null ? 'No device snapshot recorded' : 'Accepted ${row['sent']} • Failed ${row['failed']} • Pending ${row['pending']}'}\n'
                'Inbox ${row['inbox_count']} • Read ${row['read_count']}'
                '${row['last_error'] == null ? '' : '\n${row['last_error']}'}',
              ),
              onTap: () => _details(
                'po',
                row['event_id'].toString(),
                'PO notification details',
              ),
            ),
          ),
      ],
    );
  }

  Widget _coverage() {
    final rows = _rows(_data['coverage']);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('Current retailer device coverage by active route'),
        if (rows.isEmpty) const Text('No routes found.'),
        for (final row in rows)
          Card(
            child: ListTile(
              title: Text('${row['route_name']}'),
              subtitle: Text(
                '${row['with_device']} of ${row['shops']} shops have a registered retailer device\n'
                'Campaigns ${row['campaigns']} • Accepted ${row['campaign_sent']} • Read ${row['campaign_read']}',
              ),
              trailing: Text(_rate(row['with_device'], row['shops'])),
              onTap: () => _routeShops(
                row['route_id'].toString(),
                row['route_name'].toString(),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _routeShops(String id, String name) async {
    final future = _client.rpc(
      'notification_analytics_route_shops',
      params: {'p_route_id': id},
    );
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Shop coverage · $name'),
        content: SizedBox(
          width: 480,
          child: FutureBuilder<dynamic>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const SizedBox(
                  height: 100,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError)
                return Text('Could not load shops: ${snapshot.error}');
              final shops = _rows(snapshot.data);
              if (shops.isEmpty) return const Text('No active shops found.');
              return ListView(
                shrinkWrap: true,
                children: [
                  for (final shop in shops)
                    ListTile(
                      title: Text(shop['shop_name'].toString()),
                      subtitle: Text(
                        shop['has_device'] == true
                            ? 'Device registered'
                            : 'No retailer device registered',
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Notification Analytics'),
        actions: [
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      drawer: const CustomDrawer(),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _chooseDates,
                  icon: const Icon(Icons.date_range),
                  label: Text(
                    '${DateFormat('d MMM yyyy').format(_range.start)} – ${DateFormat('d MMM yyyy').format(_range.end)}',
                  ),
                ),
                DropdownButton<String>(
                  value: _routeId,
                  hint: const Text('All routes'),
                  items: [
                    const DropdownMenuItem<String>(
                      value: null,
                      child: Text('All routes'),
                    ),
                    for (final route in _routes)
                      DropdownMenuItem<String>(
                        value: route['route_id'].toString(),
                        child: Text(route['route_name'].toString()),
                      ),
                  ],
                  onChanged: (value) {
                    setState(() => _routeId = value);
                    _load();
                  },
                ),
              ],
            ),
          ),
          const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Campaigns'),
              Tab(text: 'PO alerts'),
              Tab(text: 'Coverage'),
            ],
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('Could not load analytics: $_error'),
                    ),
                  )
                : TabBarView(
                    children: [_overview(), _campaigns(), _po(), _coverage()],
                  ),
          ),
        ],
      ),
    ),
  );
}
