import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'main.dart' show Rec, currencyName, typeName, sums;

const kPhone = '772866289';
const kAr = 'ترافيلا للسياحة والسفريات';
const kEn = 'Travila Tourism & Travel';
final _df = DateFormat('yyyy-MM-dd');
final _nf = NumberFormat('#,##0.##');

class PdfService {
  static Future<pw.Document> _base(
      void Function(pw.Document, pw.ThemeData, pw.MemoryImage) build) async {
    final reg = pw.Font.ttf(await rootBundle.load('assets/fonts/Amiri-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    final logo = pw.MemoryImage(
        (await rootBundle.load('assets/logo.png')).buffer.asUint8List());
    final doc = pw.Document();
    build(doc, pw.ThemeData.withFont(base: reg, bold: bold), logo);
    return doc;
  }

  static pw.Widget _header(pw.MemoryImage logo) => pw.Column(children: [
        pw.Center(child: pw.Image(logo, width: 130, height: 130)),
        pw.SizedBox(height: 6),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text(kEn,
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.Text(kAr,
              textDirection: pw.TextDirection.rtl,
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        ]),
        pw.Divider(color: PdfColor.fromInt(0xFFD4A017), thickness: 2),
      ]);

  static pw.Widget _footer(pw.MemoryImage logo) => pw.Column(children: [
        pw.Divider(color: PdfColor.fromInt(0xFF7B1230)),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('Tel: $kPhone', textDirection: pw.TextDirection.ltr),
          pw.Opacity(opacity: 0.7, child: pw.Image(logo, width: 36, height: 36)),
        ]),
      ]);

  static Future<Uint8List> receipt(Rec r) async {
    final doc = await _base((doc, theme, logo) {
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        theme: theme,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(32),
        build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              _header(logo),
              pw.SizedBox(height: 16),
              pw.Center(
                  child: pw.Text('سند / بيانات عميل',
                      style: pw.TextStyle(
                          fontSize: 20, fontWeight: pw.FontWeight.bold))),
              pw.SizedBox(height: 16),
              pw.TableHelper.fromTextArray(
                  cellAlignment: pw.Alignment.centerRight,
                  headerCount: 0,
                  cellStyle: const pw.TextStyle(fontSize: 14),
                  cellPadding: const pw.EdgeInsets.all(8),
                  data: [
                    ['الاسم', r.name],
                    ['رقم الهاتف', r.phone],
                    ['التاريخ', _df.format(r.date)],
                    ['نوع العملية', typeName(r.type)],
                    ['المبلغ', '${_nf.format(r.amount)} ${currencyName(r.currency)}'],
                    ['التفاصيل', r.details],
                  ]),
              pw.Spacer(),
              _footer(logo),
            ]),
      ));
    });
    return doc.save();
  }

  static Future<Uint8List> report(String title, List<Rec> list) async {
    final totals = sums(list);
    final doc = await _base((doc, theme, logo) {
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        theme: theme,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _header(logo),
        footer: (_) => _footer(logo),
        build: (_) => [
          pw.Center(
              child: pw.Text(title,
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold))),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: ['#', 'الاسم', 'الهاتف', 'التاريخ', 'النوع', 'المبلغ', 'العملة'],
            cellAlignment: pw.Alignment.center,
            headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration:
                const pw.BoxDecoration(color: PdfColor.fromInt(0xFF7B1230)),
            data: [
              for (var i = 0; i < list.length; i++)
                [
                  '${i + 1}',
                  list[i].name,
                  list[i].phone,
                  _df.format(list[i].date),
                  typeName(list[i].type),
                  _nf.format(list[i].amount),
                  currencyName(list[i].currency)
                ]
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Text('الإجماليات:',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
          for (final e in totals.entries)
            for (final t in e.value.entries)
              pw.Text('${currencyName(e.key)} - ${typeName(t.key)}: ${_nf.format(t.value)}',
                  style: const pw.TextStyle(fontSize: 14)),
        ],
      ));
    });
    return doc.save();
  }

  static Future<void> print(Uint8List bytes) =>
      Printing.layoutPdf(onLayout: (_) async => bytes);

  static Future<void> share(Uint8List bytes, String name) =>
      Printing.sharePdf(bytes: bytes, filename: name);
}
