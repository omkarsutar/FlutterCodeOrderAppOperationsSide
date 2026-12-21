import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_supabase_order_app_mobile/features/postLogin/routes/route_barrel.dart';
import 'package:flutter_supabase_order_app_mobile/features/postLogin/shops/shop_barrel.dart';

import '../../../../core/config/field_config.dart';
import '../../../../core/services/core_services_barrel.dart';
import '../../../../core/config/module_config.dart';
import '../model/route_shop_link_model.dart';

abstract class RouteFilteredEntityService<T> {
  Stream<List<T>> streamEntitiesByRoute(String routeId);
}

class RouteShopLinkServiceImpl
    extends ForeignKeyAwareService<ModelRouteShopLink>
    implements RouteFilteredEntityService<ModelRouteShopLink> {
  final EntityMapper<ModelRouteShopLink> _mapper;

  RouteShopLinkServiceImpl(
    this._mapper,
    SupabaseClient client,
    LoggerService logger, {
    SortingConfig? initialSorting,
  }) : super(client, logger) {
    // This module's list is a persisted visit sequence; its order must not
    // depend on config initialization timing or creation timestamps.
    sortField = ModelRouteShopLinkFields.visitOrder;
    sortAscending = true;
  }

  @override
  EntityMapper<ModelRouteShopLink> get mapper => _mapper;

  @override
  String get tableName => ModelRouteShopLinkFields.table;

  @override
  String get idColumn => ModelRouteShopLinkFields.linkId;

  @override
  String get createdAt => ModelRouteShopLinkFields.createdAt;

  @override
  Map<String, ForeignKeyConfig> get foreignKeys => {
    ModelRouteShopLinkFields.routeId: ForeignKeyConfig(
      table: ModelRouteFields.table,
      idColumn: ModelRouteFields.routeId,
      labelColumn: ModelRouteFields.routeName,
    ),
    ModelRouteShopLinkFields.shopId: ForeignKeyConfig(
      table: ModelShopFields.table,
      idColumn: ModelShopFields.shopId,
      labelColumn: ModelShopFields.shopName,
      // Add this to use the optimized dropdown method
      fetchDropdownItems: (service) =>
          (service as ShopServiceImpl).getShopsForDropdown(),
    ),
  };

  @override
  Future<List<ModelRouteShopLink>> fetchAll() async {
    final List<dynamic> data = await client
        .from(ModelRouteShopLinkFields.tableViewWithForeignKeyLabels)
        .select()
        .order(sortField ?? createdAt, ascending: sortAscending);

    return data.map((e) => mapper.fromMap(e)).toList();
  }

  @override
  Future<ModelRouteShopLink?> fetchById(String id) async {
    try {
      // Use the view that includes foreign key labels
      final raw = await client
          .from(ModelRouteShopLinkFields.tableViewWithForeignKeyLabels)
          .select()
          .eq(idColumn, id)
          .maybeSingle();

      if (raw == null) {
        return null;
      }

      // The view already contains the labels, so we don't need resolveForeignLabelsForSingle
      return mapper.fromMap(raw);
    } catch (e) {
      rethrow;
    }
  }

  @override
  Stream<List<ModelRouteShopLink>> streamEntities() {
    final controller = StreamController<List<ModelRouteShopLink>>();
    RealtimeChannel? channel;

    Future<void> fetch() async {
      try {
        final List<dynamic> data = await client
            .from(ModelRouteShopLinkFields.tableViewWithForeignKeyLabels)
            .select()
            .order(sortField ?? createdAt, ascending: sortAscending);

        if (!controller.isClosed) {
          controller.add(data.map((e) => mapper.fromMap(e)).toList());
        }
      } catch (e) {
        if (!controller.isClosed) controller.addError(e);
      }
    }

    void startSubscription() {
      fetch();
      channel = client.channel('public:$tableName')
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: tableName,
          callback: (_) => fetch(),
        )
        ..subscribe();
    }

    controller.onListen = startSubscription;
    controller.onCancel = () => channel?.unsubscribe();

    return controller.stream;
  }

  // --- Custom helper: stream links filtered by route ---
  @override
  Stream<List<ModelRouteShopLink>> streamEntitiesByRoute(String routeId) {
    final controller = StreamController<List<ModelRouteShopLink>>();
    RealtimeChannel? channel;
    Timer? debounceTimer;

    Future<void> fetch() async {
      try {
        final List<dynamic> data = await client
            .from(ModelRouteShopLinkFields.tableViewWithForeignKeyLabels)
            .select()
            .eq(ModelRouteShopLinkFields.routeId, routeId)
            .order(ModelRouteShopLinkFields.visitOrder, ascending: true)
            .order(ModelRouteShopLinkFields.linkId, ascending: true);

        if (!controller.isClosed) {
          controller.add(data.map((e) => mapper.fromMap(e)).toList());
        }
      } catch (e) {
        if (!controller.isClosed) controller.addError(e);
      }
    }

    void debouncedFetch() {
      debounceTimer?.cancel();
      debounceTimer = Timer(const Duration(milliseconds: 500), () {
        fetch();
      });
    }

    void startSubscription() {
      fetch();
      channel = client.channel('public:$tableName')
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: tableName,
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: ModelRouteShopLinkFields.routeId,
            value: routeId,
          ),
          callback: (_) => debouncedFetch(),
        )
        ..subscribe();
    }

    controller.onListen = startSubscription;
    controller.onCancel = () => channel?.unsubscribe();

    return controller.stream;
  }

  /// Loads one route in the canonical visit order after a reorder save.
  Future<List<ModelRouteShopLink>> fetchByRouteId(String routeId) async {
    final List<dynamic> data = await client
        .from(ModelRouteShopLinkFields.tableViewWithForeignKeyLabels)
        .select()
        .eq(ModelRouteShopLinkFields.routeId, routeId)
        .order(ModelRouteShopLinkFields.visitOrder, ascending: true)
        .order(ModelRouteShopLinkFields.linkId, ascending: true);

    return data.map((row) => mapper.fromMap(row)).toList();
  }

  /// Saves the complete visible sequence as one server-side operation.
  Future<void> saveRouteShopLinkOrder(
    String routeId,
    List<String> orderedLinkIds,
  ) async {
    await client.rpc(
      'save_route_shop_link_order',
      params: {'p_route_id': routeId, 'p_link_ids': orderedLinkIds},
    );
  }
}
