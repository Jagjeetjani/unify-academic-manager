import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:portal_engine/portal_engine.dart';
import 'package:printing/printing.dart';

/// Generates clean printable/shareable PDF reports without Syncfusion bloat.
class PdfExportService {
  const PdfExportService._();

  static Future<void> shareSubjectReport({
    required StudentProfile profile,
    required SubjectAttendance subject,
    required List<LectureEntry> lectures,
    required double targetPercent,
  }) async {
    final doc = pw.Document();
    final safeSkip = AttendancePredictor.safeToSkip(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: targetPercent,
    );
    final need = AttendancePredictor.mustAttend(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: targetPercent,
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'CU Pulse • Attendance Report',
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text('${profile.name} (${profile.uid}) • ${profile.section}'),
                  ],
                ),
                pw.Text(DateFormat('dd MMM yyyy').format(DateTime.now())),
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            '${subject.subjectName} (${subject.subjectCode})',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Current: ${subject.percentage.toStringAsFixed(1)}%  |  '
            'Attended: ${subject.attended}  |  DL: ${subject.dutyLeave}  |  '
            'ML: ${subject.medicalLeave}  |  Delivered: ${subject.delivered}',
          ),
          pw.Text(
            subject.percentage >= targetPercent
                ? 'Status: Safe — you can skip $safeSkip upcoming class(es) at ${targetPercent.toInt()}%.'
                : 'Status: Short — attend $need consecutive class(es) to reach ${targetPercent.toInt()}%.',
          ),
          pw.SizedBox(height: 16),
          if (lectures.isNotEmpty)
            pw.TableHelper.fromTextArray(
              headers: ['Date', 'Time', 'Status', 'Room', 'Topic'],
              data: lectures
                  .map((l) => [
                        l.date,
                        l.timeSlot,
                        l.status.name.toUpperCase(),
                        l.room,
                        l.topic,
                      ])
                  .toList(),
            ),
        ],
      ),
    );
    await Printing.sharePdf(
      bytes: Uint8List.fromList(await doc.save()),
      filename: 'CU_Pulse_${subject.subjectCode}_Attendance.pdf',
    );
  }

  static Future<void> shareFeeReceipt({
    required StudentProfile profile,
    required FeeReceipt receipt,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'Fee Receipt Summary',
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.Text('Exported from CU Pulse (Personal Reference Copy)'),
            pw.Divider(),
            pw.SizedBox(height: 12),
            pw.Text('Student: ${profile.name} (${profile.uid})'),
            pw.Text('Program: ${profile.program}'),
            pw.Text('Receipt No: ${receipt.receiptNo}'),
            pw.Text('Date: ${receipt.date}'),
            pw.Text('Head: ${receipt.head}'),
            pw.Text('Payment Mode: ${receipt.mode}'),
            pw.Text('Status: ${receipt.status}'),
            pw.SizedBox(height: 16),
            pw.Text(
              'Amount Paid: INR ${receipt.amount.toStringAsFixed(2)}',
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
            ),
          ],
        ),
      ),
    );
    await Printing.sharePdf(
      bytes: Uint8List.fromList(await doc.save()),
      filename: 'Receipt_${receipt.receiptNo}.pdf',
    );
  }
}
