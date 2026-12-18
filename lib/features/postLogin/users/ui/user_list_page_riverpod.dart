import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/config/field_config.dart';
import '../../../../core/config/module_config.dart';
import '../../../../core/models/entity_meta.dart';
import '../../../../core/services/entity_service.dart';
import '../../../../shared/widgets/shared_widget_barrel.dart';
import '../../entity_page/providers/generic_list_controller.dart';
import '../../entity_page/providers/generic_list_logic.dart';
import '../../retailer_shop_links/model/retailer_shop_link_model.dart';
import '../../retailer_shop_links/providers/retailer_shop_link_providers.dart';
import '../../roles/model/role_model.dart';
import '../../roles/providers/role_providers.dart';
import '../model/user_model.dart';

/// Custom Users list page matching All Shops layout:
/// - "Select Role" dropdown (defaults to 'retailer')
/// - Collapsible search bar
/// - Filtered item count badge on the right
/// Supports selection mode for Retailer Shop Link form without changing normal Users behavior.
class UserListPageRiverpod extends ConsumerStatefulWidget {
  final EntityMeta entityMeta;
  final String idField;
  final List<FieldConfig> fieldConfigs;
  final String? timestampField;
  final String viewRouteName;
  final String newRouteName;
  final String rbacModule;
  final bool isSelectionMode;
  final String? initialRoleFilter;
  final String? focusUserId;
  final SortingConfig? initialSorting;

  // Riverpod providers
  final ProviderListenable<AsyncValue<List<ModelUser>>> streamProvider;
  final Provider<EntityAdapter<ModelUser>> adapterProvider;
  final Provider<EntityService<ModelUser>> serviceProvider;

  // Search settings
  final bool Function(ModelUser entity, String query)? searchMatcher;
  final List<String>? searchFields;

  // Custom Item Builder
  final Widget Function(
    BuildContext context,
    ModelUser entity,
    EntityAdapter<ModelUser> adapter,
    VoidCallback onTap, {
    List<ModelRetailerShopLink> linkedShops,
    bool isFocused,
  })
  customItemBuilder;

  const UserListPageRiverpod({
    super.key,
    required this.entityMeta,
    required this.idField,
    required this.viewRouteName,
    required this.fieldConfigs,
    required this.streamProvider,
    required this.adapterProvider,
    required this.serviceProvider,
    required this.newRouteName,
    required this.rbacModule,
    required this.customItemBuilder,
    this.searchMatcher,
    this.searchFields,
    this.timestampField,
    this.isSelectionMode = false,
    this.initialRoleFilter,
    this.focusUserId,
    this.initialSorting,
  });

  @override
  ConsumerState<UserListPageRiverpod> createState() =>
      _UserListPageRiverpodState();
}

class _UserListPageRiverpodState extends ConsumerState<UserListPageRiverpod> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _focusedTileKey = GlobalKey();

  /// Selected role ID; `null` means "All Roles" once initialized.
  String? _selectedRoleId;
  bool _hasInitializedRole = false;
  bool _hasMatchedFocusRole = false;
  bool _hasScrolledToFocus = false;
  int _scrollAttempts = 0;

  String get _defaultRoleName =>
      (widget.initialRoleFilter != null &&
          widget.initialRoleFilter!.trim().isNotEmpty)
      ? widget.initialRoleFilter!.trim().toLowerCase()
      : 'retailer';

  @override
  void initState() {
    super.initState();

    if (widget.initialSorting != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final service = ref.read(widget.serviceProvider);
        service.setSortingConfig(
          widget.initialSorting!.field,
          widget.initialSorting!.sortAscending,
        );
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Ensures the role filter includes [widget.focusUserId] if provided.
  void _ensureFocusUserRole(List<ModelUser> users) {
    if (widget.focusUserId == null || _hasMatchedFocusRole) return;

    final target = users
        .where((u) => u.userId == widget.focusUserId)
        .firstOrNull;
    if (target == null) return;

    _selectedRoleId = target.roleId;
    _hasInitializedRole = true;
    _hasMatchedFocusRole = true;
  }

  void _scrollToFocusedUser(int targetIndex, int totalCount) {
    if (!mounted || _hasScrolledToFocus) return;

    final targetContext = _focusedTileKey.currentContext;
    if (targetContext != null) {
      _hasScrolledToFocus = true;
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
        alignment: 0.25,
      );
      return;
    }

    if (!_scrollController.hasClients || _scrollAttempts >= 6) {
      _hasScrolledToFocus = true;
      return;
    }

    _scrollAttempts++;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final estimatedOffset = totalCount > 1
        ? (targetIndex / (totalCount - 1)) * maxExtent
        : 0.0;
    _scrollController.jumpTo(estimatedOffset.clamp(0.0, maxExtent));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_hasScrolledToFocus) {
        _scrollToFocusedUser(targetIndex, totalCount);
      }
    });
  }

  /// Resolves default role ID ('retailer' or `initialRoleFilter`) once roles are loaded.
  void _ensureDefaultRole(List<ModelRole> roles) {
    if (_hasInitializedRole || roles.isEmpty) return;

    final match = roles
        .where((r) => r.roleName.trim().toLowerCase() == _defaultRoleName)
        .firstOrNull;
    _selectedRoleId = match?.roleId;
    _hasInitializedRole = true;
  }

  List<ModelUser> _filterByRole(
    List<ModelUser> users,
    AsyncValue<List<ModelRole>> rolesAsync,
  ) {
    // Before roles finish loading, filter by role label to avoid flashing wrong users.
    if (!_hasInitializedRole) {
      if (rolesAsync.isLoading) {
        return users
            .where(
              (u) =>
                  u.resolvedLabels['${ModelUserFields.roleId}_label']
                      ?.toString()
                      .trim()
                      .toLowerCase() ==
                  _defaultRoleName,
            )
            .toList();
      }
      return users;
    }

    if (_selectedRoleId == null) {
      return users;
    }

    return users.where((u) => u.roleId == _selectedRoleId).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entityAdapter = ref.watch(widget.adapterProvider);
    final entitiesAsync = ref.watch(widget.streamProvider);
    final rolesAsync = ref.watch(rolesStreamProvider);
    final retailerShopLinksAsync = ref.watch(retailerShopLinksStreamProvider);

    final Map<String, List<ModelRetailerShopLink>> linksByUserId = {};
    retailerShopLinksAsync.whenData((links) {
      for (final link in links) {
        linksByUserId.putIfAbsent(link.userId, () => []).add(link);
      }
    });

    rolesAsync.whenData(_ensureDefaultRole);
    entitiesAsync.whenData(_ensureFocusUserRole);

    final controllerKey = widget.entityMeta.entityName;
    final listState = ref.watch(genericListControllerProvider(controllerKey));
    final controller = ref.read(
      genericListControllerProvider(controllerKey).notifier,
    );

    // Compute filtered list (for both count badge and ListView)
    final List<ModelUser>? filteredUsers = entitiesAsync.whenOrNull(
      data: (entities) {
        final roleFiltered = _filterByRole(entities, rolesAsync);
        final searched = ref.watch(
          genericListViewLogicProvider((
            controllerKey: controllerKey,
            allEntities: roleFiltered,
            adapter: entityAdapter,
            searchFields: widget.searchFields,
            customMatcher: widget.searchMatcher,
          )),
        );
        return searched.whereType<ModelUser>().toList();
      },
    );

    final showBack =
        widget.isSelectionMode ||
        widget.focusUserId != null ||
        context.canPop();

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: CustomAppBar(
        title: widget.isSelectionMode
            ? 'Select ${widget.entityMeta.entityNamePlural}'
            : widget.entityMeta.entityNamePlural,
        showBack: showBack,
      ),
      drawer: showBack ? null : const CustomDrawer(),
      floatingActionButton: widget.isSelectionMode
          ? null
          : CreateEntityButton(
              moduleName: widget.rbacModule,
              newRouteName: widget.newRouteName,
              entityLabel: widget.entityMeta.entityName,
            ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              theme.colorScheme.surface,
              theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Column(
          children: [
            // Search Bar, Role Dropdown & Count Badge
            Row(
              children: [
                Expanded(
                  child: CollapsibleSearchBar(
                    dropdown: _buildRoleDropdown(theme, rolesAsync),
                    controller: _searchController,
                    onChanged: (value) {
                      if (!mounted) return;
                      controller.setSearchQuery(value);
                    },
                  ),
                ),
                if (filteredUsers != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${filteredUsers.length}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),

            // Entity List
            Expanded(
              child: entitiesAsync.when(
                data: (_) {
                  final users = filteredUsers ?? const <ModelUser>[];

                  if (users.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.inbox_outlined,
                            size: 64,
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.3,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            listState.searchQuery.isEmpty
                                ? 'No ${widget.entityMeta.entityNamePluralLower} found'
                                : 'No matching ${widget.entityMeta.entityNamePluralLower}',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  if (widget.focusUserId != null && !_hasScrolledToFocus) {
                    final targetIndex = users.indexWhere(
                      (u) => u.userId == widget.focusUserId,
                    );
                    if (targetIndex != -1) {
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => _scrollToFocusedUser(targetIndex, users.length),
                      );
                    }
                  }

                  return ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: users.length,
                    itemBuilder: (context, index) {
                      final entity = users[index];
                      final isFocused =
                          widget.focusUserId != null &&
                          entity.userId == widget.focusUserId;
                      final tile = widget.customItemBuilder(
                        context,
                        entity,
                        entityAdapter,
                        widget.isSelectionMode
                            ? () => context.pop(entity)
                            : () => context.pushNamed(
                                widget.viewRouteName,
                                pathParameters: {
                                  'id': entityAdapter
                                      .getId(entity, widget.idField)
                                      .toString(),
                                },
                              ),
                        linkedShops: linksByUserId[entity.userId] ?? const [],
                        isFocused: isFocused,
                      );
                      if (isFocused) {
                        return KeyedSubtree(key: _focusedTileKey, child: tile);
                      }
                      return tile;
                    },
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (err, stack) => Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 64,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Error loading ${widget.entityMeta.entityNamePluralLower}',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        err.toString(),
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoleDropdown(
    ThemeData theme,
    AsyncValue<List<ModelRole>> rolesAsync,
  ) {
    return rolesAsync.when(
      data: (roles) {
        if (roles.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: null,
              decoration: _buildRoleDecoration(theme),
              items: const [],
              onChanged: null,
              hint: const Text('No roles available'),
            ),
          );
        }

        final items = roles
            .where((role) => role.roleId != null)
            .map(
              (role) => DropdownMenuItem<String>(
                value: role.roleId,
                child: Text(role.roleName),
              ),
            )
            .toList();

        items.insert(
          0,
          const DropdownMenuItem<String>(
            value: null,
            child: Text('All Roles'),
          ),
        );

        final validValues = items.map((item) => item.value).toSet();
        final safeValue = validValues.contains(_selectedRoleId)
            ? _selectedRoleId
            : null;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: DropdownButtonFormField<String>(
            key: ValueKey(safeValue),
            isExpanded: true,
            initialValue: safeValue,
            decoration: _buildRoleDecoration(theme),
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w500,
            ),
            dropdownColor: theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
            items: items,
            onChanged: (value) {
              setState(() {
                _hasInitializedRole = true;
                _selectedRoleId = value;
              });
            },
          ),
        );
      },
      loading: () => const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (err, stack) => Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          'Error loading roles',
          style: TextStyle(color: theme.colorScheme.error),
        ),
      ),
    );
  }

  InputDecoration _buildRoleDecoration(ThemeData theme) {
    return InputDecoration(
      labelText: 'Select Role',
      labelStyle: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
      prefixIcon: Icon(
        Icons.badge_outlined,
        color: theme.colorScheme.primary,
      ),
      filled: true,
      fillColor: theme.colorScheme.surfaceContainerLow,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: theme.colorScheme.primary, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    );
  }
}
