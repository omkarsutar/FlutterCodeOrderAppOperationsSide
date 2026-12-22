import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:flutter_supabase_order_app_mobile/core/services/entity_service.dart';
import 'package:flutter_supabase_order_app_mobile/core/utils/snackbar_utils.dart';
import '../../model/purchase_order_model.dart';
import '../../providers/purchase_order_tile_logic.dart';
import '../../../shops/model/shop_model.dart';
import '../../../shops/providers/shop_providers.dart';
import '../purchase_order_share_preview_page.dart';

class PoActions extends ConsumerStatefulWidget {
  final ModelPurchaseOrder entity;
  final EntityAdapter<ModelPurchaseOrder> adapter;
  final bool showShare;
  final bool canDelete;
  final String status;
  final bool isUpdating;
  final ValueChanged<bool> onUpdating;

  const PoActions({
    super.key,
    required this.entity,
    required this.adapter,
    this.showShare = true,
    this.canDelete = true,
    required this.status,
    required this.isUpdating,
    required this.onUpdating,
  });

  @override
  ConsumerState<PoActions> createState() => _PoActionsState();
}

class _PoActionsState extends ConsumerState<PoActions> {
  bool _isSharing = false;

  Future<void> _shareShopToWhatsApp() async {
    final shopId = widget.entity.poShopId;
    if (shopId == null || shopId.isEmpty) {
      SnackbarUtils.showError('Shop information not available');
      return;
    }

    if (_isSharing) return;
    setState(() => _isSharing = true);

    try {
      ModelShop? shop;
      try {
        shop = await ref.read(shopServiceProvider).fetchById(shopId);
      } catch (e) {
        debugPrint('[PoActions] Error fetching shop by id: $e');
      }

      // Shop name and landmark
      String shopName =
          shop?.shopName.trim() ??
          widget.adapter
              .getLabelValue(widget.entity, ModelPurchaseOrderFields.poShopId)
              ?.toString()
              .trim() ??
          '';
      if (shopName.isEmpty) {
        shopName = 'Shop';
      }

      final landmark = shop?.shopLandmark?.trim();
      if (landmark != null &&
          landmark.isNotEmpty &&
          !shopName.toLowerCase().contains(landmark.toLowerCase())) {
        shopName = '$shopName, $landmark';
      }

      // Clickable map location URL
      String mapUrl = '';
      final shortLocationUrl = shop?.shortShopLocationUrl?.trim();
      final locationUrl = shop?.shopLocationUrl?.trim();
      if (shortLocationUrl != null && shortLocationUrl.isNotEmpty) {
        mapUrl = shortLocationUrl;
      } else if (locationUrl != null && locationUrl.isNotEmpty) {
        mapUrl = locationUrl;
      } else if (shop?.shopLat != null && shop?.shopLong != null) {
        mapUrl =
            'https://www.google.com/maps/place/${shop!.shopLat},${shop.shopLong}';
      } else if (widget.entity.poLat != null && widget.entity.poLong != null) {
        mapUrl =
            'https://www.google.com/maps/place/${widget.entity.poLat},${widget.entity.poLong}';
      } else if (shop?.shopAddress != null &&
          shop!.shopAddress!.trim().isNotEmpty) {
        mapUrl =
            'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('$shopName, ${shop.shopAddress}')}';
      } else {
        mapUrl =
            'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(shopName)}';
      }

      final shareText = '$shopName\n$mapUrl';

      // Download shop photo if available
      final photoUrl = shop?.shopPhotoUrl?.trim();
      File? tempImageFile;

      if (!kIsWeb && photoUrl != null && photoUrl.isNotEmpty) {
        try {
          final uri = Uri.parse(photoUrl);
          final client = HttpClient();
          final request = await client.getUrl(uri);
          final response = await request.close();
          if (response.statusCode == 200) {
            final bytes = await consolidateHttpClientResponseBytes(response);
            if (bytes.isNotEmpty) {
              final tempDir = await getTemporaryDirectory();
              final safeName = shopName.replaceAll(
                RegExp(r'[^a-zA-Z0-9]'),
                '_',
              );
              final filePath =
                  '${tempDir.path}/shop_${safeName}_${DateTime.now().millisecondsSinceEpoch}.jpg';
              final file = File(filePath);
              await file.writeAsBytes(bytes);
              tempImageFile = file;
            }
          }
        } catch (e) {
          debugPrint('[PoActions] Error downloading shop photo: $e');
        }
      }

      if (tempImageFile != null && await tempImageFile.exists()) {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile(
                tempImageFile.path,
                mimeType: 'image/jpeg',
                name: '$shopName.jpg',
              ),
            ],
            text: shareText,
          ),
        );
      } else {
        // Fallback: If no image, launch directly to WhatsApp or share
        final whatsappUri = Uri.parse(
          'whatsapp://send?text=${Uri.encodeComponent(shareText)}',
        );
        if (await canLaunchUrl(whatsappUri)) {
          await launchUrl(whatsappUri, mode: LaunchMode.externalApplication);
        } else {
          await SharePlus.instance.share(ShareParams(text: shareText));
        }
      }
    } catch (e) {
      if (mounted) {
        SnackbarUtils.showError('Could not share shop info: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // View Shop Button
        if (widget.entity.poShopId != null)
          _IconButton(
            icon: Icons.store,
            color: theme.colorScheme.primary,
            onPressed: () => context.pushNamed(
              'viewShop',
              pathParameters: {'id': widget.entity.poShopId!},
            ),
          ),

        // WhatsApp Share Shop Info Button
        if (widget.entity.poShopId != null)
          _IconButton(
            onPressed: _isSharing ? null : _shareShopToWhatsApp,
            child: _isSharing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Color(0xFF25D366),
                      ),
                    ),
                  )
                : const WhatsAppIcon(size: 20),
          ),

        // Share Button for billed and delivered purchase orders
        if (widget.showShare &&
            const {'billed', 'delivered'}.contains(widget.status.toLowerCase()))
          _IconButton(
            icon: Icons.share,
            color: theme.colorScheme.secondary,
            onPressed: () => showDialog(
              context: context,
              useSafeArea: false,
              builder: (context) => PurchaseOrderSharePreviewPage(
                entity: widget.entity,
                adapter: widget.adapter,
              ),
            ),
          ),

        // Payment Collection Button
        if (widget.status.toLowerCase() == 'delivered')
          _IconButton(
            icon: Icons.payment,
            color: Colors.green,
            onPressed: () => context.pushNamed(
              'purchase_order_collection',
              pathParameters: {'poId': widget.entity.poId!},
            ),
          ),

        // Delete Button
        if (widget.canDelete &&
            widget.status.toLowerCase() == 'cancelled' &&
            widget.entity.poId != null)
          _IconButton(
            icon: Icons.delete_forever,
            color: Colors.red,
            onPressed: widget.isUpdating
                ? null
                : () => PurchaseOrderTileLogic.deleteOrder(
                    context: context,
                    ref: ref,
                    poId: widget.entity.poId!,
                    setUpdating: widget.onUpdating,
                  ),
          ),
      ],
    );
  }
}

class WhatsAppIcon extends StatelessWidget {
  final double size;
  const WhatsAppIcon({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: Color(0xFF25D366),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Transform.rotate(
          angle: -0.2,
          child: Icon(Icons.phone, color: Colors.white, size: size * 0.62),
        ),
      ),
    );
  }
}

class _IconButton extends StatelessWidget {
  final IconData? icon;
  final Widget? child;
  final Color? color;
  final VoidCallback? onPressed;

  const _IconButton({this.icon, this.child, this.color, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: child ?? Icon(icon!, size: 20, color: color),
      ),
    );
  }
}
