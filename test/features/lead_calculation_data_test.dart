import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_supabase_order_app_mobile/features/postLogin/purchase_orders/services/lead_calculation_data.dart';

void main() {
  group('LeadCalculationData.fromRows', () {
    test('separates sold rows when the historical MRP differs', () {
      final data = LeadCalculationData.fromRows(
        products: [
          {
            'product_id': 'box-1',
            'product_type': 'Color',
            'product_name': 'Color Box',
            'mrp': 12,
          },
        ],
        poItems: [
          {
            'product_id': 'box-1',
            'item_name': 'Color Box',
            'product_type_label': 'Color',
            'item_qty': 2,
            'item_unit_mrp': 10,
          },
          {
            'product_id': 'box-1',
            'item_name': 'Color Box',
            'product_type_label': 'Color',
            'item_qty': 3,
            'item_unit_mrp': 11,
          },
        ],
      );

      final box = data.sections.firstWhere(
        (section) => section.title == LeadCalculationData.box,
      );
      expect(box.totalSoldUnits, 5);
      expect(box.totalMrp, 53);
      expect(box.rows, hasLength(2));
      expect(
        box.rows.map((row) => (row.mrpLabel, row.soldUnits, row.totalMrp)),
        [('10', 2, 20), ('11', 3, 33)],
      );
    });

    test('preserves historical names and omits products with zero sales', () {
      final data = LeadCalculationData.fromRows(
        products: [
          {
            'product_id': 'cocoa',
            'product_type': 'Powder',
            'product_name': 'Cocoa 060M Powder',
            'mrp': 25,
          },
          {
            'product_id': 'no-sales',
            'product_type': 'Powder',
            'product_name': 'Unsold Product',
            'mrp': 15,
          },
        ],
        poItems: [
          {
            'product_id': 'cocoa',
            'item_name': 'Cocoa 070M Powder',
            'product_type_label': 'Powder',
            'item_qty': 2,
            'item_unit_mrp': 25,
          },
          {
            'product_id': 'cocoa',
            'item_name': 'Cocoa 060M Powder',
            'product_type_label': 'Powder',
            'item_qty': 3,
            'item_unit_mrp': 25,
          },
          {
            'product_id': 'no-sales',
            'item_name': 'Unsold Product',
            'product_type_label': 'Powder',
            'item_qty': 0,
            'item_unit_mrp': 15,
          },
        ],
      );

      final box = data.sections.firstWhere(
        (section) => section.title == LeadCalculationData.box,
      );
      expect(box.rows.map((row) => (row.productName, row.soldUnits)), [
        ('Cocoa 060M Powder', 3),
        ('Cocoa 070M Powder', 2),
      ]);
    });

    test('does not calculate MRP for Essence or Goli-Biscuit', () {
      final data = LeadCalculationData.fromRows(
        products: [
          {
            'product_id': 'essence-1',
            'product_type': 'Essence',
            'product_name': 'Vanilla Essence',
            'mrp': 20,
          },
          {
            'product_id': 'biscuit-1',
            'product_type': 'Biscuit',
            'product_name': 'Goli Biscuit',
            'mrp': 5,
          },
        ],
        poItems: [
          {
            'product_id': 'essence-1',
            'item_name': 'Vanilla Essence',
            'product_type_label': 'Essence',
            'item_qty': 4,
            'item_unit_mrp': 20,
          },
          {
            'product_id': 'biscuit-1',
            'item_name': 'Goli Biscuit',
            'product_type_label': 'Biscuit',
            'item_qty': 6,
            'item_unit_mrp': 5,
          },
        ],
      );

      final essence = data.sections.firstWhere(
        (section) => section.title == LeadCalculationData.essence,
      );
      final goliBiscuit = data.sections.firstWhere(
        (section) => section.title == LeadCalculationData.goliBiscuit,
      );

      expect(essence.calculateMrp, isFalse);
      expect(essence.totalSoldUnits, 4);
      expect(essence.totalMrp, 0);
      expect(goliBiscuit.calculateMrp, isFalse);
      expect(goliBiscuit.totalSoldUnits, 6);
      expect(goliBiscuit.totalMrp, 0);
    });
  });
}
