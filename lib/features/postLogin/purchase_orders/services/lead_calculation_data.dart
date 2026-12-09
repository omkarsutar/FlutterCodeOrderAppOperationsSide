class LeadCalculationRow {
  final String productName;
  final double? unitMrp;
  final double soldUnits;
  final double totalMrp;

  const LeadCalculationRow({
    required this.productName,
    required this.unitMrp,
    required this.soldUnits,
    required this.totalMrp,
  });

  String get mrpLabel {
    return unitMrp == null ? '-' : _formatNumber(unitMrp!);
  }

  static String _formatNumber(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(2);
}

class LeadCalculationSection {
  final String title;
  final bool calculateMrp;
  final List<LeadCalculationRow> rows;

  const LeadCalculationSection({
    required this.title,
    required this.calculateMrp,
    required this.rows,
  });

  double get totalSoldUnits =>
      rows.fold(0, (total, row) => total + row.soldUnits);

  double get totalMrp => rows.fold(0, (total, row) => total + row.totalMrp);
}

class LeadCalculationData {
  static const box = 'BOX';
  static const essence = 'ESSENCE';
  static const aata = 'AATA';
  static const goliBiscuit = 'GOLI - BISCUIT';

  final List<LeadCalculationSection> sections;

  const LeadCalculationData(this.sections);

  factory LeadCalculationData.fromRows({
    required List<Map<String, dynamic>> products,
    required List<Map<String, dynamic>> poItems,
  }) {
    final rowsBySection = <String, Map<String, _MutableLeadRow>>{
      box: {},
      essence: {},
      aata: {},
      goliBiscuit: {},
    };
    final productById = <String, Map<String, dynamic>>{};

    for (final product in products) {
      final id = product['product_id']?.toString();
      if (id == null || id.isEmpty) continue;
      productById[id] = product;
    }

    for (final item in poItems) {
      final productId = item['product_id']?.toString();
      final product = productById[productId];
      final itemName = item['item_name']?.toString().trim();
      final productName = itemName?.isNotEmpty == true
          ? itemName!
          : product?['product_name']?.toString().trim();
      if (productName == null || productName.isEmpty) continue;

      final productType =
          item['product_type_label']?.toString() ??
          product?['product_type']?.toString();
      final section = sectionForType(productType);
      final quantity = _number(item['item_qty']) ?? 0;
      if (quantity == 0) continue;

      final calculateMrp = section != essence && section != goliBiscuit;
      final unitMrp = calculateMrp
          ? _number(item['item_unit_mrp']) ?? _number(product?['mrp'])
          : null;
      final key =
          '${productName.toLowerCase()}:'
          '${calculateMrp ? unitMrp?.toString() ?? 'unknown-mrp' : ''}';
      final row = rowsBySection[section]!.putIfAbsent(
        key,
        () => _MutableLeadRow(productName: productName, unitMrp: unitMrp),
      );
      row.soldUnits += quantity;
      if (unitMrp != null) {
        row.totalMrp += quantity * unitMrp;
      }
    }

    const sectionOptions = [
      (title: box, calculateMrp: true),
      (title: essence, calculateMrp: false),
      (title: aata, calculateMrp: true),
      (title: goliBiscuit, calculateMrp: false),
    ];
    return LeadCalculationData([
      for (final option in sectionOptions)
        LeadCalculationSection(
          title: option.title,
          calculateMrp: option.calculateMrp,
          rows:
              rowsBySection[option.title]!.values
                  .map((row) => row.freeze())
                  .where((row) => row.soldUnits != 0)
                  .toList()
                ..sort((a, b) {
                  final nameComparison = a.productName.toLowerCase().compareTo(
                    b.productName.toLowerCase(),
                  );
                  if (nameComparison != 0) return nameComparison;
                  return (a.unitMrp ?? -1).compareTo(b.unitMrp ?? -1);
                }),
        ),
    ]);
  }

  static String sectionForType(String? type) {
    switch (type?.trim().toLowerCase()) {
      case 'essence':
        return essence;
      case 'aata':
        return aata;
      case 'goli':
      case 'biscuit':
        return goliBiscuit;
      default:
        return box;
    }
  }

  static double? _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }
}

class _MutableLeadRow {
  final String productName;
  final double? unitMrp;
  double soldUnits = 0;
  double totalMrp = 0;

  _MutableLeadRow({required this.productName, required this.unitMrp});

  LeadCalculationRow freeze() => LeadCalculationRow(
    productName: productName,
    unitMrp: unitMrp,
    soldUnits: soldUnits,
    totalMrp: totalMrp,
  );
}
