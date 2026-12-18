import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/services/entity_service.dart';
import '../../retailer_shop_links/model/retailer_shop_link_model.dart';
import '../model/user_model.dart';

class UserListTile extends StatelessWidget {
  final ModelUser entity;
  final EntityAdapter<ModelUser> adapter;
  final VoidCallback? onTap;
  final List<ModelRetailerShopLink> linkedShops;
  final bool isFocused;

  const UserListTile({
    super.key,
    required this.entity,
    required this.adapter,
    this.onTap,
    this.linkedShops = const [],
    this.isFocused = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final fullName =
        adapter.getFieldValue(entity, ModelUserFields.fullName)?.toString() ??
        'Unnamed User';
    final role =
        adapter.getLabelValue(entity, ModelUserFields.roleId)?.toString() ??
        'Role not set';
    final preferredRoute =
        adapter
            .getLabelValue(entity, ModelUserFields.preferredRouteId)
            ?.toString() ??
        'Route not set';
    final email = adapter
        .getFieldValue(entity, ModelUserFields.email)
        ?.toString();
    final phone = adapter
        .getFieldValue(entity, ModelUserFields.phone)
        ?.toString();
    final avatarUrl = adapter
        .getFieldValue(entity, ModelUserFields.avatarUrl)
        ?.toString();

    final isActive =
        adapter.getFieldValue(entity, ModelUserFields.isActive) as bool? ??
        true;
    final isAvailable =
        adapter.getFieldValue(entity, ModelUserFields.isAvailable) as bool? ??
        true;

    Color statusColor;
    String statusText;
    if (!isActive) {
      statusColor = Colors.red;
      statusText = 'INACTIVE';
    } else if (!isAvailable) {
      statusColor = Colors.orange;
      statusText = 'UNAVAILABLE';
    } else {
      statusColor = Colors.green;
      statusText = 'AVAILABLE';
    }

    final initials = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: isFocused ? 4 : 1,
      color: isFocused
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.25)
          : null,
      shadowColor: Colors.black.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isFocused
              ? theme.colorScheme.primary
              : theme.dividerColor.withValues(alpha: 0.35),
          width: isFocused ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundImage: avatarUrl != null && avatarUrl.isNotEmpty
                    ? NetworkImage(avatarUrl)
                    : null,
                child: Text(
                  initials.isEmpty ? 'U' : initials,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: statusColor, width: 1),
                          ),
                          child: Text(
                            statusText,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w800,
                              fontSize: 9,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (email != null && email.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Icon(
                            Icons.mail_outline,
                            size: 15,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (phone != null && phone.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.phone_outlined,
                            size: 15,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            phone,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 12,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.badge_outlined,
                              size: 15,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              role,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.alt_route_outlined,
                              size: 15,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Preferred Route: $preferredRoute',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (role.trim().toLowerCase() == 'retailer' &&
                        linkedShops.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final link in linkedShops)
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer
                                .withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: theme.colorScheme.primary.withValues(
                                alpha: 0.25,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.storefront_outlined,
                                size: 15,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  link.resolvedLabels['shop_id_label']
                                          ?.toString() ??
                                      link.shopId,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.store, size: 20),
                                color: theme.colorScheme.primary,
                                tooltip: 'View Shop',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 32,
                                  minHeight: 32,
                                ),
                                onPressed: () => context.pushNamed(
                                  'viewShop',
                                  pathParameters: {'id': link.shopId},
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
