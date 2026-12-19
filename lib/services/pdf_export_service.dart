import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class PdfExportService {
  static const _channel = MethodChannel('pe.gob.iiap.attendance/pdf_export');

  static bool get usesDocumentPicker =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Returns the saved filename only when the platform confirms the write.
  static Future<String?> export(pw.Document document, String fileName) async {
    final bytes = await document.save();
    return exportBytes(bytes, fileName);
  }

  static Future<String?> exportBytes(Uint8List bytes, String fileName) async {
    if (usesDocumentPicker) {
      return _channel.invokeMethod<String>('savePdf', {
        'bytes': bytes,
        'fileName': fileName,
      });
    }

    await Printing.layoutPdf(onLayout: (_) => bytes, name: fileName);
    return null;
  }
}
