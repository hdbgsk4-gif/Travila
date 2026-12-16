import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'main.dart' show Rec, currencyName, typeName, sums;

const kPhone = '772866289';
final _df = DateFormat('yyyy-MM-dd');
final _nf = NumberFormat('#,##0.##');

const _maroon = PdfColor.fromInt(0xFF7B1230);
const _gold = PdfColor.fromInt(0xFFD4A017);
const _cream = PdfColor.fromInt(0xFFFBF3E4);
const _line = PdfColor.fromInt(0xFFE5D3B3);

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

  // الترويسة: الاسم العربي يميناً، الشعار في الوسط، الإنجليزي يساراً
  static pw.Widget _header(pw.MemoryImage logo) => pw.Column(children: [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
          pw.Expanded(
              child: pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Column(
                      mainAxisSize: pw.MainAxisSize.min,
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text('ترافيلا',
                            textDirection: pw.TextDirection.rtl,
                            style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold)),
                        pw.Text('للسياحة والسفريات',
                            textDirection: pw.TextDirection.rtl,
                            style: const pw.TextStyle(fontSize: 14, color: _gold)),
                      ]))),
          pw.Image(logo, width: 110, height: 110),
          pw.Expanded(
              child: pw.Align(
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Column(
                      mainAxisSize: pw.MainAxisSize.min,
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('Travila',
                            textDirection: pw.TextDirection.ltr,
                            style: pw.TextStyle(
                                fontSize: 22, fontWeight: pw.FontWeight.bold, color: _maroon)),
                        pw.Text('Tourism & Travel',
                            textDirection: pw.TextDirection.ltr,
                            style: const pw.TextStyle(fontSize: 13, color: _gold)),
                      ]))),
        ]),
        pw.SizedBox(height: 4),
        pw.Center(
            child: pw.Text(kPhone,
                textDirection: pw.TextDirection.ltr,
                style: pw.TextStyle(
                    fontSize: 15, fontWeight: pw.FontWeight.bold, color: _maroon))),
        pw.SizedBox(height: 6),
        pw.Container(height: 3, color: _gold),
        pw.SizedBox(height: 2),
        pw.Container(height: 1.5, color: _maroon),
      ]);

  static pw.Widget _row(String label, String value, int i, {bool strong = false}) =>
      pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 6),
          padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: pw.BoxDecoration(
              color: i.isEven ? _cream : PdfColors.white,
              border: pw.Border.all(color: _line)),
          child: pw.Row(children: [
            pw.SizedBox(
                width: 110,
                child: pw.Text(label,
                    textDirection: pw.TextDirection.rtl,
                    style: pw.TextStyle(
                        fontSize: 15, fontWeight: pw.FontWeight.bold, color: _gold))),
            pw.Expanded(
                child: pw.Align(
                    alignment: pw.Alignment.centerRight,
                    child: pw.Text(value,
                        textDirection: pw.TextDirection.rtl,
                        style: pw.TextStyle(
                            fontSize: 16,
                            fontWeight: strong ? pw.FontWeight.bold : pw.FontWeight.normal)))),
          ]));

  static pw.Widget _stampFooter(pw.MemoryImage logo) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text('تاريخ الإصدار: ${_df.format(DateTime.now())}',
                textDirection: pw.TextDirection.rtl,
                style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700)),
            pw.Container(
                width: 82,
                height: 82,
                padding: const pw.EdgeInsets.all(6),
                decoration: pw.BoxDecoration(
                    shape: pw.BoxShape.circle,
                    border: pw.Border.all(color: _maroon, width: 2)),
                child: pw.ClipOval(child: pw.Image(logo, fit: pw.BoxFit.contain))),
          ]);

  static pw.Widget _footer(pw.MemoryImage logo) => pw.Column(children: [
        pw.Divider(color: _maroon),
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
        margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 30),
        build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              _header(logo),
              pw.SizedBox(height: 18),
              pw.Center(
                  child: pw.Text('بيانات الزبون',
                      style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold))),
              pw.SizedBox(height: 14),
              _row('الاسم', r.name, 0, strong: true),
              _row('رقم الهاتف', r.phone, 1),
              _row('التاريخ', _df.format(r.date), 2, strong: true),
              _row('الحالة', typeName(r.type), 3, strong: true),
              _row('المبلغ', '${_nf.format(r.amount)} ${currencyName(r.currency)}', 4,
                  strong: true),
              pw.SizedBox(height: 14),
              pw.Container(
                  decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: _maroon, width: 1.5)),
                  child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                      children: [
                        pw.Container(
                            color: _maroon,
                            padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            alignment: pw.Alignment.centerRight,
                            child: pw.Text('التفاصيل',
                                textDirection: pw.TextDirection.rtl,
                                style: pw.TextStyle(
                                    fontSize: 16,
                                    fontWeight: pw.FontWeight.bold,
                                    color: PdfColors.white))),
                        pw.Container(
                            height: 220,
                            padding: const pw.EdgeInsets.all(14),
                            alignment: pw.Alignment.topRight,
                            child: pw.Text(r.details,
                                textDirection: pw.TextDirection.rtl,
                                style: const pw.TextStyle(fontSize: 15))),
                      ])),
              pw.Spacer(),
              _stampFooter(logo),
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
          pw.SizedBox(height: 10),
          pw.Center(
              child: pw.Text(title,
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold))),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: ['العملة', 'المبلغ', 'النوع', 'التاريخ', 'الهاتف', 'الاسم', '#'],
            cellAlignment: pw.Alignment.center,
            headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: _maroon),
            data: [
              for (var i = 0; i < list.length; i++)
                [
                  currencyName(list[i].currency),
                  _nf.format(list[i].amount),
                  typeName(list[i].type),
                  _df.format(list[i].date),
                  list[i].phone,
                  list[i].name,
                  '${i + 1}',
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
