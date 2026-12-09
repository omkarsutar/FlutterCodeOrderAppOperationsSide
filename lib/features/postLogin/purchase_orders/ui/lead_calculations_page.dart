import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../../../core/providers/core_providers.dart';
import '../../po_items/ui/po_item_summary_list.dart';
import '../adapter/purchase_order_adapter.dart';
import '../model/purchase_order_model.dart';
import '../providers/purchase_order_providers.dart';
import '../services/lead_calculation_data.dart';
import '../services/lead_calculations_pdf_service.dart';

class LeadCalculationsPage extends ConsumerStatefulWidget {
  const LeadCalculationsPage({super.key});

  @override
  ConsumerState<LeadCalculationsPage> createState() =>
      _LeadCalculationsPageState();
}

class _LeadCalculationsPageState extends ConsumerState<LeadCalculationsPage> {
  DateTime? _fromDate;
  DateTime? _toDate;
  final Set<String> _selectedPoIds = {};
  final Set<String> _expandedPoIds = {};
  String? _selectionRangeKey;
  bool _isGenerating = false;

  Future<void> _selectFromDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _fromDate ?? _toDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected == null || !mounted) return;

    setState(() {
      _fromDate = DateTime(selected.year, selected.month, selected.day);
      if (_toDate != null && _toDate!.isBefore(_fromDate!)) {
        _toDate = null;
      }
      _selectionRangeKey = null;
      _selectedPoIds.clear();
    });
  }

  Future<void> _selectToDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _toDate ?? _fromDate ?? DateTime.now(),
      firstDate: _fromDate ?? DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected == null || !mounted) return;

    setState(() {
      _toDate = DateTime(selected.year, selected.month, selected.day);
      _selectionRangeKey = null;
      _selectedPoIds.clear();
    });
  }

  String _dateLabel(DateTime? date) =>
      date == null ? 'Select date' : DateFormat('d MMM yyyy').format(date);

  List<ModelPurchaseOrder> _ordersInRange(List<ModelPurchaseOrder> orders) {
    final fromDate = _fromDate;
    final toDate = _toDate;
    if (fromDate == null || toDate == null) return [];

    final endExclusive = toDate.add(const Duration(days: 1));
    return orders.where((order) {
      final createdAt = order.createdAt?.toLocal();
      final status = order.status?.trim().toLowerCase();
      return createdAt != null &&
          !createdAt.isBefore(fromDate) &&
          createdAt.isBefore(endExclusive) &&
          status != 'cancelled' &&
          status != 'pending';
    }).toList();
  }

  void _initializeSelection(List<ModelPurchaseOrder> orders) {
    final fromDate = _fromDate;
    final toDate = _toDate;
    if (fromDate == null || toDate == null) return;

    final key =
        '${DateFormat('yyyy-MM-dd').format(fromDate)}:'
        '${DateFormat('yyyy-MM-dd').format(toDate)}';
    if (_selectionRangeKey == key) return;

    final ids = orders.map((order) => order.poId).whereType<String>().toSet();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _selectionRangeKey == key) return;
      setState(() {
        _selectionRangeKey = key;
        _selectedPoIds
          ..clear()
          ..addAll(ids);
      });
    });
  }

  Future<void> _printPdf(List<ModelPurchaseOrder> selectedOrders) async {
    final fromDate = _fromDate;
    final toDate = _toDate;
    if (_isGenerating ||
        fromDate == null ||
        toDate == null ||
        selectedOrders.isEmpty) {
      return;
    }

    setState(() => _isGenerating = true);
    try {
      final poIds = selectedOrders
          .map((order) => order.poId)
          .whereType<String>()
          .toSet()
          .toList();
      if (poIds.isEmpty) {
        throw StateError('The selected purchase orders have no IDs.');
      }

      final client = ref.read(supabaseClientProvider);
      final itemRows = await client
          .from('view_po_items')
          .select()
          .inFilter('po_id', poIds);
      final products = await client
          .from('view_products')
          .select('product_id, product_type, product_name, mrp')
          .order('product_name');

      final leadData = LeadCalculationData.fromRows(
        products: List<Map<String, dynamic>>.from(products),
        poItems: List<Map<String, dynamic>>.from(itemRows),
      );
      final bytes = await LeadCalculationsPdfService.generate(
        fromDate: fromDate,
        toDate: toDate,
        data: leadData,
      );
      if (!mounted) return;

      await Printing.layoutPdf(
        name:
            'lead_calculations_${DateFormat('yyyyMMdd').format(fromDate)}_'
            '${DateFormat('yyyyMMdd').format(toDate)}.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not generate Lead Calculations PDF: $error'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ordersAsync = ref.watch(purchaseOrdersStreamProvider);
    final adapter = ref.watch(purchaseOrderAdapterProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Lead Calculations')),
      body: ordersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Could not load purchase orders: $error'),
          ),
        ),
        data: (allOrders) {
          final eligibleOrders = _ordersInRange(allOrders);
          _initializeSelection(eligibleOrders);
          final ordersByRoute = <String, List<ModelPurchaseOrder>>{};
          for (final order in eligibleOrders) {
            final routeName =
                adapter
                    .getLabelValue(order, ModelPurchaseOrderFields.poRouteId)
                    ?.toString() ??
                'Unknown Route';
            ordersByRoute.putIfAbsent(routeName, () => []).add(order);
          }
          final routeNames = ordersByRoute.keys.toList()..sort();

          return Column(
            children: [
              _buildDateSelectors(theme),
              if (_fromDate == null || _toDate == null)
                const Expanded(
                  child: Center(
                    child: Text('Select both dates to load purchase orders.'),
                  ),
                )
              else if (eligibleOrders.isEmpty)
                const Expanded(
                  child: Center(
                    child: Text(
                      'No eligible purchase orders were found for this date range.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${eligibleOrders.length} eligible orders',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                if (_selectedPoIds.length ==
                                    eligibleOrders.length) {
                                  _selectedPoIds.clear();
                                } else {
                                  _selectedPoIds
                                    ..clear()
                                    ..addAll(
                                      eligibleOrders
                                          .map((order) => order.poId)
                                          .whereType<String>(),
                                    );
                                }
                              });
                            },
                            child: Text(
                              _selectedPoIds.length == eligibleOrders.length
                                  ? 'Deselect all'
                                  : 'Select all',
                            ),
                          ),
                        ],
                      ),
                      for (final routeName in routeNames) ...[
                        _buildRouteHeader(theme, routeName),
                        for (final order in ordersByRoute[routeName]!)
                          _buildOrderTile(order, adapter, theme),
                      ],
                    ],
                  ),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: _isGenerating || _selectedPoIds.isEmpty
              ? null
              : () {
                  final orders = ordersAsync.valueOrNull;
                  if (orders == null) return;
                  _printPdf(
                    _ordersInRange(orders)
                        .where((order) => _selectedPoIds.contains(order.poId))
                        .toList(),
                  );
                },
          icon: _isGenerating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.print),
          label: Text(
            _isGenerating
                ? 'Preparing PDF...'
                : 'Print PDF (${_selectedPoIds.length})',
          ),
        ),
      ),
    );
  }

  Widget _buildDateSelectors(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _selectFromDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text('From: ${_dateLabel(_fromDate)}'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _selectToDate,
              icon: const Icon(Icons.event_outlined),
              label: Text('To: ${_dateLabel(_toDate)}'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRouteHeader(ThemeData theme, String routeName) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Row(
        children: [
          Icon(
            Icons.route_outlined,
            size: 20,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Text(
            routeName,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Divider(
              color: theme.colorScheme.primary.withValues(alpha: 0.25),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderTile(
    ModelPurchaseOrder order,
    PurchaseOrderAdapter adapter,
    ThemeData theme,
  ) {
    final poId = order.poId;
    final selected = poId != null && _selectedPoIds.contains(poId);
    final expanded = poId != null && _expandedPoIds.contains(poId);
    final shopName =
        adapter
            .getLabelValue(order, ModelPurchaseOrderFields.poShopId)
            ?.toString() ??
        'Unknown Shop';
    final createdAt = order.createdAt?.toLocal();
    final createdDate = createdAt == null
        ? 'Unknown date'
        : DateFormat('d MMM yyyy, h:mm a').format(createdAt);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          Row(
            children: [
              Checkbox(
                value: selected,
                onChanged: poId == null
                    ? null
                    : (value) {
                        setState(() {
                          if (value == true) {
                            _selectedPoIds.add(poId);
                          } else {
                            _selectedPoIds.remove(poId);
                          }
                        });
                      },
              ),
              Expanded(
                child: InkWell(
                  onTap: poId == null
                      ? null
                      : () {
                          setState(() {
                            if (expanded) {
                              _expandedPoIds.remove(poId);
                            } else {
                              _expandedPoIds.add(poId);
                            }
                          });
                        },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          shopName,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          createdDate,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: expanded ? 'Hide PO items' : 'Show PO items',
                onPressed: poId == null
                    ? null
                    : () {
                        setState(() {
                          if (expanded) {
                            _expandedPoIds.remove(poId);
                          } else {
                            _expandedPoIds.add(poId);
                          }
                        });
                      },
                icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
              ),
            ],
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: PoItemSummaryList(poId: poId, status: order.status ?? ''),
            ),
        ],
      ),
    );
  }
}
