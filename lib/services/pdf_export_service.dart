import 'dart:typed_data';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/logger.dart';
import '../models/message_model.dart';
import '../services/firebase_service.dart';

final pdfExportServiceProvider = Provider<PdfExportService>((ref) {
  return PdfExportService(ref.watch(realtimeDbProvider));
});

class PdfExportService {
  PdfExportService(this._rtdb);

  final FirebaseDatabase _rtdb;
  static const _tag = 'PdfExportService';

  /// Fetch all messages for the room and generate a PDF to share.
  Future<void> exportAndShareChat({
    required String roomId,
    required String currentUserId,
    required String partnerName,
  }) async {
    try {
      Log.i(_tag, 'Fetching messages for room $roomId for export');
      final snapshot = await _rtdb.ref('${AppConstants.rtdbMessages}/$roomId').get();

      if (!snapshot.exists) {
        Log.w(_tag, 'No messages found to export.');
        return;
      }

      final dataMap = snapshot.value as Map<dynamic, dynamic>;
      final messages = dataMap.entries.map((e) {
        final data = Map<String, dynamic>.from(e.value as Map);
        data['id'] = e.key;
        return MessageModel.fromJson(data);
      }).toList();

      // Sort by creation time (ascending)
      messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));

      final pdfBytes = await _generatePdf(messages, currentUserId, partnerName);
      
      // Share PDF natively
      await Printing.sharePdf(
        bytes: pdfBytes,
        filename: 'chat_export_$roomId.pdf',
      );
      
    } catch (e, stack) {
      Log.e(_tag, 'exportAndShareChat failed', e, stack);
      throw Exception('Failed to generate PDF export.');
    }
  }

  Future<Uint8List> _generatePdf(
    List<MessageModel> messages,
    String currentUserId,
    String partnerName,
  ) async {
    final pdf = pw.Document();

    // Use a google font with Unicode support
    final font = await PdfGoogleFonts.robotoRegular();
    final fontBold = await PdfGoogleFonts.robotoBold();
    final theme = pw.ThemeData.withFont(
      base: font,
      bold: fontBold,
    );

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          theme: theme,
          margin: const pw.EdgeInsets.all(32),
          buildBackground: (context) {
            return pw.FullPage(
              ignoreMargins: true,
              child: pw.Container(
                color: PdfColor.fromHex('#F8F9FA'),
              ),
            );
          },
        ),
        header: (context) {
          return pw.Container(
            padding: const pw.EdgeInsets.only(bottom: 20),
            decoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 1)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Chat with $partnerName',
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey800),
                ),
                pw.Text(
                  _formatDate(DateTime.now()),
                  style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey600),
                ),
              ],
            ),
          );
        },
        build: (context) {
          final List<pw.Widget> messageWidgets = [];
          
          DateTime? lastDate;

          for (final msg in messages) {
            if (msg.type != AppConstants.messageTypeText) continue;

            final isMe = msg.senderId == currentUserId;
            
            // Add Date Separator if needed
            if (lastDate == null || !_isSameDay(lastDate, msg.createdAt)) {
              messageWidgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 16),
                  child: pw.Center(
                    child: pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: pw.BoxDecoration(
                        color: PdfColors.grey200,
                        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(12)),
                      ),
                      child: pw.Text(
                        _formatDate(msg.createdAt),
                        style: pw.TextStyle(fontSize: 10, color: PdfColors.grey600, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                  ),
                ),
              );
              lastDate = msg.createdAt;
            }

            // Message Bubble
            messageWidgets.add(
              pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 12),
                child: pw.Row(
                  mainAxisAlignment: isMe ? pw.MainAxisAlignment.end : pw.MainAxisAlignment.start,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    if (!isMe) pw.SizedBox(width: 40), // Margin for receiver
                    pw.Flexible(
                      child: pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: pw.BoxDecoration(
                          color: isMe ? PdfColor.fromHex('#6366F1') : PdfColors.white,
                          borderRadius: pw.BorderRadius.only(
                            topLeft: const pw.Radius.circular(12),
                            topRight: const pw.Radius.circular(12),
                            bottomLeft: pw.Radius.circular(isMe ? 12 : 0),
                            bottomRight: pw.Radius.circular(isMe ? 0 : 12),
                          ),
                          border: isMe ? null : pw.Border.all(color: PdfColors.grey200),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: isMe ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
                          children: [
                            if (!isMe)
                              pw.Text(
                                partnerName,
                                style: pw.TextStyle(
                                  fontSize: 10,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.blueGrey400,
                                ),
                              ),
                            if (!isMe) pw.SizedBox(height: 4),
                            pw.Text(
                              msg.content,
                              style: pw.TextStyle(
                                fontSize: 12,
                                color: isMe ? PdfColors.white : PdfColors.grey800,
                              ),
                            ),
                            pw.SizedBox(height: 4),
                            pw.Text(
                              _formatTime(msg.createdAt),
                              style: pw.TextStyle(
                                fontSize: 8,
                                color: isMe ? PdfColor.fromHex('#E0E7FF') : PdfColors.grey500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (isMe) pw.SizedBox(width: 40), // Margin for sender
                  ],
                ),
              ),
            );
          }

          return messageWidgets;
        },
      ),
    );

    return pdf.save();
  }

  bool _isSameDay(DateTime d1, DateTime d2) {
    return d1.year == d2.year && d1.month == d2.month && d1.day == d2.day;
  }

  String _formatDate(DateTime dt) {
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}
