import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../services/pdf_export_service.dart';
import '../services/theme_service.dart';

class PdfPreviewScreen extends StatefulWidget {
  const PdfPreviewScreen({
    super.key,
    required this.bytes,
    required this.fileName,
    this.title = 'Vista previa del PDF',
  });

  final Uint8List bytes;
  final String fileName;
  final String title;

  static Future<String?> show(
    BuildContext context, {
    required pw.Document document,
    required String fileName,
    String title = 'Vista previa del PDF',
  }) async {
    final bytes = await document.save();
    if (!context.mounted) return null;
    return Navigator.of(context).push<String?>(
      MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(
          bytes: bytes,
          fileName: fileName,
          title: title,
        ),
      ),
    );
  }

  @override
  State<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<PdfPreviewScreen> {
  bool _isSaving = false;

  Future<void> _download() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final savedName =
          await PdfExportService.exportBytes(widget.bytes, widget.fileName);
      if (!mounted) return;
      if (savedName != null) {
        Navigator.of(context).pop(savedName);
      } else if (!PdfExportService.usesDocumentPicker) {
        Navigator.of(context).pop(widget.fileName);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error al guardar PDF: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = ThemeService.primaryColor(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Compartir PDF',
            icon: const Icon(Icons.share_rounded),
            onPressed: () => Printing.sharePdf(
              bytes: widget.bytes,
              filename: widget.fileName,
            ),
          ),
        ],
      ),
      body: PdfPreview(
        build: (_) async => widget.bytes,
        useActions: false,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        pdfFileName: widget.fileName,
        scrollViewDecoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: _isSaving ? null : _download,
              style: FilledButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: ThemeService.onColor(primary),
                shape: const StadiumBorder(),
              ),
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.download_rounded),
              label: Text(
                _isSaving ? 'Guardando...' : 'Descargar PDF',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
