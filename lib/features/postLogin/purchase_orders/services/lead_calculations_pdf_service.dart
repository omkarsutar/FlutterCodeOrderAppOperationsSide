import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'pdf_asset_loader.dart';
import 'lead_calculation_data.dart';

class LeadCalculationsPdfService {
  static Future<Uint8List> generate({
    required DateTime fromDate,
    required DateTime toDate,
    required LeadCalculationData data,
  }) async {
    final assets = await PdfAssetLoader.load();
    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(base: assets.regular, bold: assets.bold),
    );
    final box = data.sections.firstWhere(
      (section) => section.title == LeadCalculationData.box,
    );
    final essence = data.sections.firstWhere(
      (section) => section.title == LeadCalculationData.essence,
    );
    final aata = data.sections.firstWhere(
      (section) => section.title == LeadCalculationData.aata,
    );
    final goliBiscuit = data.sections.firstWhere(
      (section) => section.title == LeadCalculationData.goliBiscuit,
    );
    final boxSplitAt = (box.rows.length / 2).ceil();
    final leftBox = _sectionWithRows(box, box.rows.take(boxSplitAt).toList());
    final rightBox = _sectionWithRows(box, box.rows.skip(boxSplitAt).toList());

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(16, 18, 16, 18),
        build: (context) => pw.Column(
          children: [
            pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Text(
                    'From Date: ${DateFormat('dd-MMM-yyyy').format(fromDate)}',
                    style: pw.TextStyle(font: assets.bold, fontSize: 10),
                  ),
                ),
                pw.Expanded(
                  child: pw.Text(
                    'To Date: ${DateFormat('dd-MMM-yyyy').format(toDate)}',
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(font: assets.bold, fontSize: 10),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Expanded(
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      children: [
                        _sectionTable(leftBox, assets),
                        pw.SizedBox(height: 8),
                        _sectionTable(essence, assets),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Expanded(
                    child: pw.Column(
                      children: [
                        _sectionTable(rightBox, assets),
                        pw.SizedBox(height: 8),
                        _sectionTable(aata, assets),
                        pw.SizedBox(height: 8),
                        _sectionTable(goliBiscuit, assets),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return pdf.save();
  }

  static pw.Widget _sectionTable(
    LeadCalculationSection section,
    PdfAssets assets,
  ) {
    final displayedRows = section.rows;
    final isMrpSection = section.calculateMrp;
    final headers = isMrpSection
        ? ['Item Name', 'MRP', 'Sold Units', 'Total MRP']
        : ['Item Name', 'Sold Units'];
    final cells = <List<String>>[
      headers,
      for (final row in displayedRows)
        isMrpSection
            ? [
                row.productName,
                row.mrpLabel,
                _formatNumber(row.soldUnits),
                _formatNumber(row.totalMrp),
              ]
            : [row.productName, _formatNumber(row.soldUnits)],
      if (isMrpSection)
        [
          'TOTAL:',
          '',
          _formatNumber(section.totalSoldUnits),
          _formatNumber(section.totalMrp),
        ]
      else
        ['TOTAL:', _formatNumber(section.totalSoldUnits)],
    ];

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.45),
      columnWidths: isMrpSection
          ? const {
              0: pw.FlexColumnWidth(2.35),
              1: pw.FlexColumnWidth(0.55),
              2: pw.FlexColumnWidth(0.85),
              3: pw.FlexColumnWidth(0.95),
            }
          : const {0: pw.FlexColumnWidth(2), 1: pw.FlexColumnWidth(1)},
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey200),
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              alignment: pw.Alignment.center,
              child: pw.Text(
                section.title,
                style: pw.TextStyle(font: assets.bold, fontSize: 10),
              ),
            ),
            if (isMrpSection) ...[
              pw.Container(),
              pw.Container(),
              pw.Container(),
            ] else
              pw.Container(),
          ],
        ),
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey100),
          children: [
            for (var index = 0; index < headers.length; index++)
              _cell(headers[index], assets.bold, alignRight: index > 0),
          ],
        ),
        for (final values in cells.skip(1))
          pw.TableRow(
            children: [
              for (var index = 0; index < values.length; index++)
                _cell(
                  values[index],
                  values.first == 'TOTAL:' ? assets.bold : assets.regular,
                  alignRight: index > 0,
                ),
            ],
          ),
      ],
    );
  }

  static pw.Widget _cell(
    String value,
    pw.Font font, {
    bool alignRight = false,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 1.5),
      alignment: alignRight
          ? pw.Alignment.centerRight
          : pw.Alignment.centerLeft,
      child: pw.Text(
        value,
        maxLines: 1,
        overflow: pw.TextOverflow.clip,
        style: pw.TextStyle(font: font, fontSize: 7),
      ),
    );
  }

  static String _formatNumber(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);

  static LeadCalculationSection _sectionWithRows(
    LeadCalculationSection source,
    List<LeadCalculationRow> rows,
  ) => LeadCalculationSection(
    title: source.title,
    calculateMrp: source.calculateMrp,
    rows: rows,
  );
}
