import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

Future<pw.Document> createPdfDocument() async {
  final fonts = await Future.wait([
    rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    rootBundle.load('assets/fonts/Roboto-Bold.ttf'),
  ]);
  return pw.Document(
    theme: pw.ThemeData.withFont(
      base: pw.Font.ttf(fonts[0]),
      bold: pw.Font.ttf(fonts[1]),
    ),
  );
}
