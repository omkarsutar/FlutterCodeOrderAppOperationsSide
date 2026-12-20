import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/services/entity_service.dart';
import '../../../../core/utils/snackbar_utils.dart';
import '../shop_barrel.dart';

class ShopListTile<T> extends ConsumerWidget {
  final T entity;
  final EntityAdapter<T> adapter;
  final String idField;
  final String entityLabel;
  final String entityLabelLower;
  final String viewRouteName;
  final String rbacModule;
  final VoidCallback? onTap;

  const ShopListTile({
    super.key,
    required this.entity,
    required this.adapter,
    required this.idField,
    required this.entityLabel,
    required this.entityLabelLower,
    required this.viewRouteName,
    required this.rbacModule,
    this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef _) {
    final theme = Theme.of(context);
    final retailerAppSaved =
        adapter.getFieldValue(entity, ModelShopFields.retailerAppSaved) == true;
    final hasFcmToken =
        adapter.getFieldValue(entity, ModelShopFields.hasFcmToken) == true;
    final shopName =
        adapter.getFieldValue(entity, ModelShopFields.shopName) ??
        'Unnamed Shop';
    final visitOrder = adapter.getFieldValue(
      entity,
      ModelShopFields.visitOrder,
    );
    final displayName = visitOrder != null
        ? '$visitOrder. $shopName'
        : shopName.toString();

    final shopNote =
        adapter.getFieldValue(entity, ModelShopFields.shopNote)?.toString() ??
        '';
    final hiddenNote =
        adapter.getFieldValue(entity, ModelShopFields.hiddenNote)?.toString() ??
        '';
    final photoUrl =
        adapter.getFieldValue(entity, ModelShopFields.shopPhotoUrl) as String?;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        // onTap: () => _handleCreatePurchaseOrder(context),
        // onTap: onTap ?? () => _handleCreatePurchaseOrder(context),
        onTap: onTap ?? () => onTap,
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Left Side: Image
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 80,
                      height: 80,
                      color: theme.colorScheme.surfaceContainerHighest,
                      child: photoUrl != null
                          ? Image.network(
                              photoUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) {
                                return Icon(
                                  Icons.store,
                                  color: theme.colorScheme.onSurfaceVariant,
                                  size: 40,
                                );
                              },
                            )
                          : Icon(
                              Icons.store,
                              color: theme.colorScheme.onSurfaceVariant,
                              size: 40,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Right Side: Details
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Shop Name + WhatsApp-Business-style verified badge
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Text(
                                displayName,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (retailerAppSaved) ...[
                              const SizedBox(width: 6),
                              const Tooltip(
                                message: 'Retailer app saved',
                                child: Icon(
                                  Icons.verified,
                                  size: 18,
                                  color: Color(0xFF25D366),
                                ),
                              ),
                            ],
                          ],
                        ),

                        const SizedBox(height: 4),

                        // Shop Note under name
                        if (shopNote.isNotEmpty)
                          Text(
                            shopNote,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),

                        const SizedBox(height: 4),

                        // Hidden Note under shop note
                        if (hiddenNote.isNotEmpty)
                          Text(
                            hiddenNote,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontStyle: FontStyle.italic,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),

                        const SizedBox(height: 4),

                        // Mobiles + Person name
                        Builder(
                          builder: (_) {
                            final mobile1 = adapter.getFieldValue(
                              entity,
                              ModelShopFields.shopMobile1,
                            );
                            final mobile2 = adapter.getFieldValue(
                              entity,
                              ModelShopFields.shopMobile2,
                            );
                            final personName = adapter.getFieldValue(
                              entity,
                              ModelShopFields.shopPersonName,
                            );

                            final contactLine = [
                              if (mobile1 != null &&
                                  mobile1.toString().isNotEmpty)
                                mobile1.toString(),
                              if (mobile2 != null &&
                                  mobile2.toString().isNotEmpty)
                                mobile2.toString(),
                            ].join(", ");

                            final displayLine =
                                personName != null &&
                                    personName.toString().isNotEmpty
                                ? "$contactLine (${personName.toString()})"
                                : contactLine;

                            return Text(
                              displayLine,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurface,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Full-width bottom row: App & FCM status pills + Actions
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _buildStatusPill(
                          theme: theme,
                          isPositive: retailerAppSaved,
                          positiveIcon: Icons.verified,
                          negativeIcon: Icons.install_mobile_outlined,
                          positiveLabel: 'App Saved',
                          negativeLabel: 'App Not Saved',
                          positiveColor: const Color(0xFF25D366),
                          positiveTextColor: const Color(0xFF075E54),
                        ),
                        _buildStatusPill(
                          theme: theme,
                          isPositive: hasFcmToken,
                          positiveIcon: Icons.notifications_active,
                          negativeIcon: Icons.notifications_off_outlined,
                          positiveLabel: 'FCM Active',
                          negativeLabel: 'No FCM',
                          positiveColor: theme.colorScheme.primary,
                          positiveTextColor: theme.colorScheme.primary,
                        ),
                      ],
                    ),
                  ),
                  // if (canCopyLink &&
                  //     (_isValidMobile(
                  //           adapter.getFieldValue(
                  //             entity,
                  //             ModelShopFields.shopMobile1,
                  //           ),
                  //         ) ||
                  //         _isValidMobile(
                  //           adapter.getFieldValue(
                  //             entity,
                  //             ModelShopFields.shopMobile2,
                  //           ),
                  //         )))
                  //   InkWell(
                  //     onTap: () => _copyUtmLink(context),
                  //     borderRadius: BorderRadius.circular(20),
                  //     child: Padding(
                  //       padding: const EdgeInsets.all(8.0),
                  //       child: Icon(
                  //         Icons.link,
                  //         size: 20,
                  //         color: theme.colorScheme.primary,
                  //       ),
                  //     ),
                  //   ),
                  InkWell(
                    onTap: () => _openMap(context),
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Icon(
                        Icons.location_on,
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => context.pushNamed(
                      viewRouteName,
                      pathParameters: {
                        'id': adapter.getId(entity, idField).toString(),
                      },
                    ),
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Icon(
                        Icons.visibility,
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusPill({
    required ThemeData theme,
    required bool isPositive,
    required IconData positiveIcon,
    required IconData negativeIcon,
    required String positiveLabel,
    required String negativeLabel,
    required Color positiveColor,
    required Color positiveTextColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isPositive
            ? positiveColor.withValues(alpha: 0.14)
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isPositive
              ? positiveColor.withValues(alpha: 0.6)
              : theme.colorScheme.outline.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isPositive ? positiveIcon : negativeIcon,
            size: 14,
            color: isPositive
                ? positiveTextColor
                : theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Text(
            isPositive ? positiveLabel : negativeLabel,
            style: theme.textTheme.labelSmall?.copyWith(
              color: isPositive
                  ? positiveTextColor
                  : theme.colorScheme.onSurfaceVariant,
              fontWeight: isPositive ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openMap(BuildContext context) async {
    final lat = adapter.getFieldValue(entity, ModelShopFields.shopLat);
    final long = adapter.getFieldValue(entity, ModelShopFields.shopLong);
    if (lat == null || long == null) {
      SnackbarUtils.showError('Shop location not available');
      return;
    }

    final url = 'https://www.google.com/maps/search/?api=1&query=$lat,$long';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

}
