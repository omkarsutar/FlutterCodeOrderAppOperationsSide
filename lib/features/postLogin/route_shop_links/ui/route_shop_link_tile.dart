import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/services/entity_service.dart';
import '../../shops/shop_routes_json.dart';
import '../model/route_shop_link_model.dart';

class RouteShopLinkListTile extends StatelessWidget {
  final ModelRouteShopLink entity;
  final EntityAdapter<ModelRouteShopLink> adapter;
  const RouteShopLinkListTile({
    super.key,
    required this.entity,
    required this.adapter,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final shopLabel =
        adapter
            .getLabelValue(entity, ModelRouteShopLinkFields.shopId)
            ?.toString() ??
        'Shop not set';
    final shopsPrimaryRouteLabel =
        entity.resolvedLabels['shops_primary_route_label']?.toString() ?? '';
    final visitOrder =
        adapter
            .getFieldValue(entity, ModelRouteShopLinkFields.visitOrder)
            ?.toString() ??
        '-';

    final photoUrl = entity.resolvedLabels['shop_photo_url'] as String?;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: entity.shopId == null
            ? null
            : () => context.pushNamed(
                ShopsRoutesJson.viewRouteName,
                pathParameters: {'id': entity.shopId!},
              ),
        child: Padding(
          // ReorderableListView places its drag handle on the trailing edge.
          padding: const EdgeInsets.fromLTRB(8, 8, 44, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 80,
                  height: 80,
                  color: theme.colorScheme.surfaceContainerHighest,
                  child: photoUrl != null && photoUrl.isNotEmpty
                      ? Image.network(
                          photoUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Icon(
                            Icons.store,
                            color: theme.colorScheme.onSurfaceVariant,
                            size: 40,
                          ),
                        )
                      : Icon(
                          Icons.store,
                          color: theme.colorScheme.onSurfaceVariant,
                          size: 40,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shopLabel,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    if (shopsPrimaryRouteLabel.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        'P Route: $shopsPrimaryRouteLabel',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'Visit Order: $visitOrder',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSecondaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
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
