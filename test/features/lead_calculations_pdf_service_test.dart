import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_supabase_order_app_mobile/features/postLogin/purchase_orders/services/lead_calculation_data.dart';
import 'package:flutter_supabase_order_app_mobile/features/postLogin/purchase_orders/services/lead_calculations_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('generates a printable PDF with a full BOX column', () async {
    final products = [
      for (var index = 0; index < 30; index++)
        {
          'product_id': 'box-$index',
          'product_type': 'Color',
          'product_name': 'Color Product $index',
          'mrp': 12,
        },
      {
        'product_id': 'aata-1',
        'product_type': 'Aata',
        'product_name': 'Aata Product',
        'mrp': 20,
      },
      {
        'product_id': 'biscuit-1',
        'product_type': 'Biscuit',
        'product_name': 'Biscuit Product',
        'mrp': 5,
      },
      {
        'product_id': 'essence-1',
        'product_type': 'Essence',
        'product_name': 'Essence Product',
        'mrp': 8,
      },
    ];
    final poItems = [
      for (var index = 0; index < 30; index++)
        {
          'product_id': 'box-$index',
          'item_name': 'Color Product $index',
          'product_type_label': 'Color',
          'item_qty': 2,
          'item_unit_mrp': 12,
        },
      {
        'product_id': 'aata-1',
        'item_name': 'Aata Product',
        'product_type_label': 'Aata',
        'item_qty': 3,
        'item_unit_mrp': 20,
      },
      {
        'product_id': 'biscuit-1',
        'item_name': 'Biscuit Product',
        'product_type_label': 'Biscuit',
        'item_qty': 4,
        'item_unit_mrp': 5,
      },
      {
        'product_id': 'essence-1',
        'item_name': 'Essence Product',
        'product_type_label': 'Essence',
        'item_qty': 5,
        'item_unit_mrp': 8,
      },
    ];
    final data = LeadCalculationData.fromRows(
      products: products,
      poItems: poItems,
    );

    final bytes = await LeadCalculationsPdfService.generate(
      fromDate: DateTime(2026, 12, 1),
      toDate: DateTime(2026, 12, 8),
      data: data,
    );

    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
