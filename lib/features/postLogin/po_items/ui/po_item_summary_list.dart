import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/po_item_providers.dart';
import 'po_item_summary_tile.dart';
import '../providers/po_item_summary_controller.dart';

class PoItemSummaryList extends ConsumerWidget {
  final String poId;
  final String status;

  const PoItemSummaryList({
    super.key,
    required this.poId,
    required this.status,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final poItemsAsync = ref.watch(processedPoSummaryItemsProvider(poId));
    final isGrouped = ref.watch(poItemSummaryGroupedProvider);

    return poItemsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Text('Error loading items: $error'),
      data: (items) {
        if (items.isEmpty) {
          return Text(
            'No items found for this PO yet.',
            style: Theme.of(context).textTheme.bodySmall,
          );
        }

        final canGroup = status.toLowerCase() == 'confirmed' ||
            status.toLowerCase() == 'billed';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: canGroup
                      ? InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            ref
                                .read(poItemSummaryGroupedProvider.notifier)
                                .update((state) => !state);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 6.0,
                              horizontal: 2.0,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'Item Name',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(width: 8),
                                Tooltip(
                                  message: isGrouped
                                      ? 'Grouped by product type'
                                      : 'Group by product type',
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: isGrouped
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: 0.15)
                                          : Colors.grey.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: isGrouped
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                                .withValues(alpha: 0.4)
                                            : Colors.grey.withValues(alpha: 0.3),
                                        width: 1,
                                      ),
                                    ),
                                    child: Icon(
                                      isGrouped
                                          ? Icons.layers
                                          : Icons.layers_outlined,
                                      size: 18,
                                      color: isGrouped
                                          ? Theme.of(context).colorScheme.primary
                                          : Colors.grey[700],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : const Padding(
                          padding: EdgeInsets.symmetric(vertical: 6.0),
                          child: Text(
                            'Item Name',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                ),
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 6.0),
                    child: Text(
                      'Qty',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 6.0),
                    child: Text(
                      'Rate',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 6.0),
                    child: Text(
                      'Amt',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
            const Divider(),
            ...items.map((item) => PoItemSummaryTile(item: item)),
          ],
        );
      },
    );
  }
}
