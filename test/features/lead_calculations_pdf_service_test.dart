import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_supabase_order_app_mobile/features/postLogin/purchase_orders/services/lead_calculation_data.dart';
import 'package:flutter_supabase_order_app_mobile/features/postLogin/purchase_orders/services/lead_calculations_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('generates a printable PDF for the selected date range', () async {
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
      ],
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
