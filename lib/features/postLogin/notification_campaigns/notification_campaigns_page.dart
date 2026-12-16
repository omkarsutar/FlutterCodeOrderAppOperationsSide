import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/widgets/shared_widget_barrel.dart';

class NotificationCampaignsPage extends StatefulWidget {
  const NotificationCampaignsPage({super.key});

  @override
  State<NotificationCampaignsPage> createState() =>
      _NotificationCampaignsPageState();
}

class _NotificationCampaignsPageState extends State<NotificationCampaignsPage> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  final _client = Supabase.instance.client;

  List<Map<String, dynamic>> _routes = [];
  List<Map<String, dynamic>> _shops = [];
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _campaigns = [];
  final Set<String> _selectedShopIds = {};
  String? _selectedRouteId;
  String _campaignType = 'delivery_reminder';
  String _destinationType = 'default';
  String? _destinationValue;
  DateTime _scheduledAt = DateTime.now().add(const Duration(minutes: 5));
  bool _isLoading = true;
  bool _isSaving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _titleController.text = 'Truck delivery reminder';
    _bodyController.text =
        'The delivery truck is coming to your route today. Please place your order using the app.';
    _loadData();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final routes = await _client
          .from('routes')
          .select('route_id, route_name')
          .eq('is_active', true)
          .order('route_name');
      final campaigns = await _client
          .from('notification_campaigns')
          .select(
            'campaign_id, campaign_type, title, body, route_id, scheduled_at, status, last_error, created_at, destination_type, destination_value',
          )
          .order('created_at', ascending: false)
          .limit(50);
      final products = await _client
          .from('product')
          .select('product_id, product_name, product_type')
          .eq('is_active', true)
          .eq('is_available', true)
          .order('product_name');

      if (!mounted) return;
      setState(() {
        _routes = List<Map<String, dynamic>>.from(routes);
        _campaigns = List<Map<String, dynamic>>.from(campaigns);
        _products = List<Map<String, dynamic>>.from(products);
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load notification campaigns: $error';
        _isLoading = false;
      });
    }
  }

  Future<void> _loadShopsForRoute(String? routeId) async {
    setState(() {
      _selectedRouteId = routeId;
      _shops = [];
      _selectedShopIds.clear();
    });
    if (routeId == null) return;

    try {
      final rows = await _client
          .from('view_route_shop_links')
          .select('shop_id, shop_id_label, visit_order')
          .eq('route_id', routeId)
          .eq('has_fcm_token', true)
          .order('visit_order');

      if (!mounted || _selectedRouteId != routeId) return;
      setState(() {
        _shops = List<Map<String, dynamic>>.from(rows);
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not load eligible shops for this route: $error'),
        ),
      );
    }
  }

  void _updateCampaignType(String? campaignType) {
    if (campaignType == null || campaignType == _campaignType) return;
    setState(() {
      _campaignType = campaignType;
      if (campaignType == 'delivery_reminder') {
        _titleController.text = 'Truck delivery reminder';
        _bodyController.text =
            'The delivery truck is coming to your route today. Please place your order using the app.';
      } else {
        _titleController.text = 'Special offer';
        _bodyController.clear();
      }
    });
  }

  void _updateDestinationType(String? destinationType) {
    if (destinationType == null || destinationType == _destinationType) return;
    setState(() {
      _destinationType = destinationType;
      _destinationValue = null;
    });
  }

  Future<void> _chooseSchedule() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledAt.isBefore(now) ? now : _scheduledAt,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledAt),
    );
    if (time == null || !mounted) return;

    setState(() {
      _scheduledAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _createCampaign() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedRouteId == null || _selectedShopIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a route and at least one shop.')),
      );
      return;
    }
    if (!_scheduledAt.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a future send date and time.')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      await _client.rpc(
        'create_notification_campaign',
        params: {
          'p_campaign_type': _campaignType,
          'p_title': _titleController.text.trim(),
          'p_body': _bodyController.text.trim(),
          'p_route_id': _selectedRouteId,
          'p_shop_ids': _selectedShopIds.toList(),
          'p_scheduled_at': _scheduledAt.toUtc().toIso8601String(),
          'p_destination_type': _destinationType,
          'p_destination_value': _destinationValue,
        },
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notification campaign scheduled.')),
      );
      _selectedShopIds.clear();
      await _loadData();
      if (mounted && _selectedRouteId != null) {
        await _loadShopsForRoute(_selectedRouteId);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not schedule campaign: $error')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _cancelCampaign(String campaignId) async {
    final shouldCancel = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel scheduled notification?'),
        content: const Text('This campaign will not be sent.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep scheduled'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel campaign'),
          ),
        ],
      ),
    );
    if (shouldCancel != true) return;

    try {
      await _client.rpc(
        'cancel_notification_campaign',
        params: {'p_campaign_id': campaignId},
      );
      await _loadData();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not cancel campaign: $error')),
      );
    }
  }

  String _routeName(String? routeId) {
    for (final route in _routes) {
      if (route['route_id'] == routeId) {
        return route['route_name']?.toString() ?? 'Route';
      }
    }
    return 'Route';
  }

  String _formatDateTime(dynamic value) {
    final dateTime = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (dateTime == null) return 'Unknown time';
    return DateFormat('d MMM yyyy, h:mm a').format(dateTime);
  }

  String _statusLabel(String status) {
    return status.replaceAll('_', ' ').toUpperCase();
  }

  String _destinationLabel(String? destinationType, String? destinationValue) {
    switch (destinationType) {
      case 'products':
        return 'Products';
      case 'category':
        return 'Product category: ${destinationValue ?? 'Unknown'}';
      case 'product':
        final product = _products.cast<Map<String, dynamic>?>().firstWhere(
          (item) => item?['product_id']?.toString() == destinationValue,
          orElse: () => null,
        );
        return product == null
            ? 'Specific product'
            : 'Product: ${product['product_name']}';
      case 'notification_history':
        return 'Notification history';
      case 'default':
      default:
        return 'Default for notification type';
    }
  }

  List<String> get _productTypes =>
      _products
          .map((product) => product['product_type']?.toString())
          .whereType<String>()
          .toSet()
          .toList()
        ..sort();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: const CustomAppBar(
        title: 'Retailer Notifications',
        showBack: false,
      ),
      drawer: const CustomDrawer(),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? _buildLoadError()
          : RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _buildCampaignForm(theme),
                  const SizedBox(height: 20),
                  Text('Recent campaigns', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  if (_campaigns.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No notification campaigns yet.'),
                      ),
                    )
                  else
                    ..._campaigns.map(_buildCampaignCard),
                ],
              ),
            ),
    );
  }

  Widget _buildLoadError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_loadError!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: _loadData, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }

  Widget _buildCampaignForm(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Create notification', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _campaignType,
                decoration: const InputDecoration(
                  labelText: 'Notification type',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'delivery_reminder',
                    child: Text('Delivery reminder'),
                  ),
                  DropdownMenuItem(value: 'offer', child: Text('Offer')),
                ],
                onChanged: _isSaving ? null : _updateCampaignType,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _destinationType,
                decoration: const InputDecoration(
                  labelText: 'Open in app when tapped',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'default',
                    child: Text('Default for notification type'),
                  ),
                  DropdownMenuItem(
                    value: 'products',
                    child: Text('Products catalog'),
                  ),
                  DropdownMenuItem(
                    value: 'category',
                    child: Text('Product category'),
                  ),
                  DropdownMenuItem(
                    value: 'product',
                    child: Text('Specific product'),
                  ),
                  DropdownMenuItem(
                    value: 'notification_history',
                    child: Text('Notification history'),
                  ),
                ],
                onChanged: _isSaving ? null : _updateDestinationType,
              ),
              if (_destinationType == 'category') ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _destinationValue,
                  decoration: const InputDecoration(
                    labelText: 'Product category',
                  ),
                  items: _productTypes
                      .map(
                        (type) =>
                            DropdownMenuItem(value: type, child: Text(type)),
                      )
                      .toList(),
                  onChanged: _isSaving
                      ? null
                      : (value) => setState(() => _destinationValue = value),
                  validator: (value) =>
                      _destinationType == 'category' && value == null
                      ? 'Select a category'
                      : null,
                ),
              ],
              if (_destinationType == 'product') ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _destinationValue,
                  decoration: const InputDecoration(
                    labelText: 'Product to open',
                  ),
                  items: _products
                      .map(
                        (product) => DropdownMenuItem(
                          value: product['product_id'].toString(),
                          child: Text(
                            '${product['product_name']} '
                            '(${product['product_type']})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: _isSaving
                      ? null
                      : (value) => setState(() => _destinationValue = value),
                  validator: (value) =>
                      _destinationType == 'product' && value == null
                      ? 'Select a product'
                      : null,
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _titleController,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Title'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a title'
                    : null,
              ),
              TextFormField(
                controller: _bodyController,
                maxLength: 1000,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: _campaignType == 'offer'
                      ? 'Offer details (include brand/product and terms)'
                      : 'Message',
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a message'
                    : null,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _selectedRouteId,
                decoration: const InputDecoration(labelText: 'Active route'),
                items: _routes
                    .map(
                      (route) => DropdownMenuItem<String>(
                        value: route['route_id'].toString(),
                        child: Text(route['route_name'].toString()),
                      ),
                    )
                    .toList(),
                onChanged: _isSaving ? null : _loadShopsForRoute,
                validator: (value) => value == null ? 'Select a route' : null,
              ),
              if (_selectedRouteId != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Active shops with FCM token on ${_routeName(_selectedRouteId)}',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    TextButton(
                      onPressed: _shops.isEmpty
                          ? null
                          : () {
                              setState(() {
                                if (_selectedShopIds.length == _shops.length) {
                                  _selectedShopIds.clear();
                                } else {
                                  _selectedShopIds
                                    ..clear()
                                    ..addAll(
                                      _shops.map(
                                        (shop) => shop['shop_id'].toString(),
                                      ),
                                    );
                                }
                              });
                            },
                      child: Text(
                        _selectedShopIds.length == _shops.length
                            ? 'Clear all'
                            : 'Select all',
                      ),
                    ),
                  ],
                ),
                if (_shops.isEmpty)
                  const Text(
                    'No active shops with an active retailer FCM token are linked to this route.',
                  )
                else
                  ..._shops.map((shop) {
                    final shopId = shop['shop_id'].toString();
                    return CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(shop['shop_id_label']?.toString() ?? 'Shop'),
                      value: _selectedShopIds.contains(shopId),
                      onChanged: _isSaving
                          ? null
                          : (selected) {
                              setState(() {
                                if (selected == true) {
                                  _selectedShopIds.add(shopId);
                                } else {
                                  _selectedShopIds.remove(shopId);
                                }
                              });
                            },
                    );
                  }),
              ],
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _isSaving ? null : _chooseSchedule,
                icon: const Icon(Icons.schedule),
                label: Text(
                  'Send at ${DateFormat('d MMM yyyy, h:mm a').format(_scheduledAt)}',
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isSaving ? null : _createCampaign,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                  label: Text(
                    _isSaving ? 'Scheduling...' : 'Schedule notification',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCampaignCard(Map<String, dynamic> campaign) {
    final status = campaign['status']?.toString() ?? 'unknown';
    final campaignId = campaign['campaign_id']?.toString();
    return Card(
      child: ListTile(
        title: Text(campaign['title']?.toString() ?? 'Notification'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(campaign['body']?.toString() ?? ''),
            const SizedBox(height: 4),
            Text(
              '${_routeName(campaign['route_id']?.toString())} • '
              '${_formatDateTime(campaign['scheduled_at'])} • '
              '${_statusLabel(status)}',
            ),
            Text(
              'Opens: ${_destinationLabel(campaign['destination_type']?.toString(), campaign['destination_value']?.toString())}',
            ),
            if (campaign['last_error'] != null)
              Text(
                campaign['last_error'].toString(),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        trailing: status == 'scheduled' && campaignId != null
            ? IconButton(
                tooltip: 'Cancel scheduled campaign',
                onPressed: () => _cancelCampaign(campaignId),
                icon: const Icon(Icons.cancel_outlined),
              )
            : null,
      ),
    );
  }
}
