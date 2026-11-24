import 'dart:typed_data';
import '/services/clock/app_clock.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '/enum/emergency_type.dart';
import '/enum/report_type.dart';
import '/models/dispatch_note.dart';
import '/models/report_attachment_model.dart';
import '/models/report_follow_up.dart';
import '/models/report_model.dart';
import '/models/responder_attachment.dart';
import '/models/responder_note.dart';
import '/models/reporter_snapshot.dart';
import '/models/response_model.dart';
import '/models/user_model.dart';
import '/utils/report_origin.dart';
import '/utils/report_priority_style.dart';
import '/utils/duplicate_report_finder.dart' show kClusterRadiusMeters;
import '/utils/response_time.dart';
import '/utils/walk_in_report_helpers.dart' show anonymousWalkInName;
import 'pdf_download.dart';
import 'pdf_image_loader.dart';

/// Where in the export pipeline a failure happened.
enum ReportPdfStage { fonts, render, download }

/// A PDF export failure that knows which stage broke, so the UI can show a
/// specific message instead of a generic "Failed to export".
class ReportPdfException implements Exception {
  final ReportPdfStage stage;
  final Object? cause;
  final StackTrace? stackTrace;

  const ReportPdfException(this.stage, {this.cause, this.stackTrace});

  String get _detail {
    final raw = (cause ?? '').toString().replaceAll('\n', ' ').trim();
    if (raw.isEmpty) return '';
    return raw.length > 140 ? '${raw.substring(0, 140)}...' : raw;
  }

  /// Short, user-facing explanation (shown in the snackbar).
  String get userMessage {
    final detail = _detail.isEmpty ? '' : ' ($_detail)';
    switch (stage) {
      case ReportPdfStage.fonts:
        return 'Could not load the PDF fonts. Check that the NotoSans files '
            'are listed under assets in pubspec.yaml, then rebuild the app'
            '$detail.';
      case ReportPdfStage.render:
        return 'Could not build the PDF for this report$detail.';
      case ReportPdfStage.download:
        return 'The PDF was built, but the browser could not save it$detail.';
    }
  }

  @override
  String toString() => 'ReportPdfException(${stage.name}): ${cause ?? ''}';
}

/// Builds the official incident-report PDF for a single [ReportModel] and
/// hands it to the browser as a download.
///
/// Pure data in, bytes out: it never touches Riverpod or Firestore, so the
/// caller (the report detail dialog) decides what to pass in.
class ReportPdfService {
  const ReportPdfService._();

  // Saup Angeles brand + neutral palette (mirrors AppColors).
  static const _brand = PdfColor.fromInt(0xFFE84E1B);
  static const _ink = PdfColor.fromInt(0xFF1F2937);
  static const _muted = PdfColor.fromInt(0xFF6B7280);
  static const _line = PdfColor.fromInt(0xFFE5E7EB);
  static const _panel = PdfColor.fromInt(0xFFF9FAFB);
  static const _link = PdfColor.fromInt(0xFF2563EB);

  /// Most images embedded in one report. Extra ones are listed with a link.
  static const int maxEmbeddedImages = 40;

  /// Downloads running at the same time while preparing images.
  static const int _imageConcurrency = 4;

  /// Builds the PDF and saves it. On Flutter Web this is a Blob download
  /// (see pdf_download_web.dart); elsewhere it opens the share sheet.
  ///
  /// [stationNames] maps emergencyServices id -> name, [address] is the
  /// reverse-geocoded address (null = "not available"). Reporter and
  /// responder photos are downloaded and embedded.
  ///
  /// Throws [ReportPdfException] with the failing stage.
  static Future<void> download({
    required ReportModel report,
    required String reporterName,
    UserModel? exportedBy,
    Map<String, String> stationNames = const {},
    String? address,
    PdfImageLoader? imageLoader,
  }) async {
    final bytes = await build(
      report: report,
      reporterName: reporterName,
      exportedBy: exportedBy,
      stationNames: stationNames,
      address: address,
      imageLoader: imageLoader,
    );

    try {
      await savePdfBytes(bytes, _fileName(report));
    } catch (e, st) {
      throw ReportPdfException(ReportPdfStage.download, cause: e, stackTrace: st);
    }
  }

  static Future<Uint8List> build({
    required ReportModel report,
    required String reporterName,
    UserModel? exportedBy,
    Map<String, String> stationNames = const {},
    String? address,
    bool embedImages = true,
    PdfImageLoader? imageLoader,
  }) async {
    final generatedAt = AppClock.now();
    final theme = await _theme(); // throws ReportPdfException(fonts)

    final loader = embedImages ? (imageLoader ?? PdfImageLoader()) : null;
    final ownsLoader = embedImages && imageLoader == null;

    try {
      final data = await _prepare(
        report: report,
        reporterName: reporterName,
        stationNames: stationNames,
        address: address,
        loader: loader,
      );

      final document = pw.Document(
        title: 'Incident Report ${report.referenceNumber}',
        author: 'Saup Angeles',
        creator: 'Saup Angeles - Emergency Dispatch',
      );

      document.addPage(
        _reportPages(
          data: data,
          exportedBy: exportedBy,
          theme: theme,
          generatedAt: generatedAt,
        ),
      );

      // Page layout runs inside save(), so layout errors surface here too.
      return await document.save();
    } catch (e, st) {
      throw ReportPdfException(ReportPdfStage.render, cause: e, stackTrace: st);
    } finally {
      if (ownsLoader) loader?.dispose();
    }
  }

  /// One PDF holding several reports, each starting on a fresh page with its
  /// own header and "Page x of y" footer (the same layout as [build]).
  /// [reporterNameOf] resolves the reporter shown on each report.
  ///
  /// Photos are NOT downloaded here by default ([embedImages] = false):
  /// 50 reports x several photos would take minutes and exhaust browser
  /// memory, so each attachment is listed with a link instead.
  static Future<Uint8List> buildMany({
    required List<ReportModel> reports,
    required String Function(ReportModel report) reporterNameOf,
    UserModel? exportedBy,
    Map<String, String> stationNames = const {},
    bool embedImages = false,
  }) async {
    final generatedAt = AppClock.now();
    final theme = await _theme(); // throws ReportPdfException(fonts)

    final loader = embedImages ? PdfImageLoader() : null;

    try {
      final document = pw.Document(
        title: 'Saup Angeles Incident Reports (${reports.length})',
        author: 'Saup Angeles',
        creator: 'Saup Angeles - Emergency Dispatch',
      );

      for (final report in reports) {
        final data = await _prepare(
          report: report,
          reporterName: reporterNameOf(report),
          stationNames: stationNames,
          address: null,
          loader: loader,
        );

        document.addPage(
          _reportPages(
            data: data,
            exportedBy: exportedBy,
            theme: theme,
            generatedAt: generatedAt,
          ),
        );
      }

      return await document.save();
    } catch (e, st) {
      throw ReportPdfException(ReportPdfStage.render, cause: e, stackTrace: st);
    } finally {
      loader?.dispose();
    }
  }

  /// Builds [reports] into one PDF and saves it (browser download on web).
  ///
  /// Throws [ReportPdfException] with the failing stage.
  static Future<void> downloadMany({
    required List<ReportModel> reports,
    required String Function(ReportModel report) reporterNameOf,
    UserModel? exportedBy,
    Map<String, String> stationNames = const {},
    bool embedImages = false,
  }) async {
    final bytes = await buildMany(
      reports: reports,
      reporterNameOf: reporterNameOf,
      exportedBy: exportedBy,
      stationNames: stationNames,
      embedImages: embedImages,
    );

    try {
      await savePdfBytes(bytes, _bulkFileName());
    } catch (e, st) {
      throw ReportPdfException(ReportPdfStage.download, cause: e, stackTrace: st);
    }
  }

  // ─── Data preparation (the only part that touches the network) ──────────

  /// Responses this viewer can actually read: every service's for a Super
  /// Admin ([ReportModel.allResponses]), only their own station's for a
  /// dispatcher ([ReportModel.response]); firestore.rules enforce that.
  static List<ResponseModel> _readableResponses(ReportModel report) {
    if (report.allResponses.isNotEmpty) return report.allResponses;
    final own = report.response;
    return own == null ? const [] : [own];
  }

  static Future<_ReportPdfData> _prepare({
    required ReportModel report,
    required String reporterName,
    required Map<String, String> stationNames,
    required String? address,
    required PdfImageLoader? loader,
  }) async {
    final responses = _readableResponses(report);

    // uploadedBy / authorID are ids; show names where the report knows them.
    final people = <String, String>{
      if (report.userID.isNotEmpty) report.userID: reporterName,
      if (report.assignedTo.isNotEmpty && report.assignedResponderName.isNotEmpty)
        report.assignedTo: report.assignedResponderName,
      for (final r in responses) ...{
        if (r.assignedTo.isNotEmpty && r.assignedResponderName.isNotEmpty)
          r.assignedTo: r.assignedResponderName,
        if (r.assignedPartnerID.isNotEmpty && r.assignedPartnerName.isNotEmpty)
          r.assignedPartnerID: r.assignedPartnerName,
        for (final n in r.notes)
          if (n.authorID.isNotEmpty && n.authorName.isNotEmpty)
            n.authorID: n.authorName,
      },
    };

    final reporterFiles = <_PdfAttachment>[
      for (final raw in report.attachments)
        if (ReportAttachment.tryParse(raw) case final a?)
          _PdfAttachment(
            url: a.url,
            fileName: (a.name?.trim().isNotEmpty ?? false)
                ? a.name!.trim()
                : _nameFromUrl(a.url),
            kind: switch (a.kind) {
              AttachmentKind.image => _AttachmentKind.image,
              AttachmentKind.video => _AttachmentKind.video,
              AttachmentKind.audio => _AttachmentKind.audio,
              AttachmentKind.unknown => _AttachmentKind.other,
            },
            source: 'Submitted with the report',
            uploadedBy: reporterName,
            // Reporter files carry no timestamp of their own: they are sent
            // together with the report.
            uploadedAt: report.createdAt,
          ),
    ];

    final responderFiles = <_PdfAttachment>[];

    for (final response in responses) {
      final items = [...response.attachments]..sort((a, b) {
          final x = a.uploadedAt;
          final y = b.uploadedAt;
          if (x == null && y == null) return 0;
          if (x == null) return 1;
          if (y == null) return -1;
          return x.compareTo(y);
        });

      for (final a in items) {
        responderFiles.add(
          _PdfAttachment(
            url: a.url,
            fileName: a.fileName.isEmpty ? _nameFromUrl(a.url) : a.fileName,
            kind: switch (a.kind) {
              ResponderAttachmentKind.image => _AttachmentKind.image,
              ResponderAttachmentKind.video => _AttachmentKind.video,
              ResponderAttachmentKind.audio => _AttachmentKind.audio,
              ResponderAttachmentKind.pdf => _AttachmentKind.pdf,
              ResponderAttachmentKind.other => _AttachmentKind.other,
            },
            source: '${_departmentLabel(response.serviceType)} responder',
            uploadedBy: people[a.uploadedBy] ??
                (a.uploadedBy.isEmpty ? '-' : a.uploadedBy),
            uploadedAt: a.uploadedAt,
          ),
        );
      }
    }

    if (loader != null) {
      final images = [
        for (final a in [...reporterFiles, ...responderFiles])
          if (a.kind == _AttachmentKind.image) a,
      ];

      // Download each distinct URL once, up to the embed limit.
      final urls = <String>{for (final a in images) a.url}
          .take(maxEmbeddedImages)
          .toList();
      final results = <String, PdfImageLoadResult>{};

      await PdfImageLoader.forEachPooled<String>(
        urls,
        _imageConcurrency,
        (url) async => results[url] = await loader.load(url),
      );

      for (final a in images) {
        a.loaded = results[a.url] ??
            const PdfImageLoadResult.failed(
              'Not embedded (image limit reached)',
            );
      }
    }

    return _ReportPdfData(
      report: report,
      reporterName: reporterName,
      address: address,
      stationNames: stationNames,
      responses: responses,
      reporterFiles: reporterFiles,
      responderFiles: responderFiles,
    );
  }

  static pw.MultiPage _reportPages({
    required _ReportPdfData data,
    required UserModel? exportedBy,
    required pw.ThemeData theme,
    required DateTime generatedAt,
  }) {
    final report = data.report;

    return pw.MultiPage(
      // The default is 20 pages; a report with many photos can exceed it.
      maxPages: 200,
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 24, 36, 28),
        theme: theme,
      ),
      header: (context) => _header(report, generatedAt),
      footer: (context) => _footer(context, exportedBy),
      build: (context) {
        final t = _templateOf(report);

        return [
          _title(report, t),
          _templateBanner(t),
          if (report.isPrank) _prankBanner(report),
          _summary(data, t),
          _locationSection(data),
          _reporterSection(data, t),
          ..._corroborationSections(report),
          if (t.showGuidance(report)) _guidanceSection(report, t),
          if (t.showNarrative(report)) _narrativeSection(report, t),
          if (report.suspectDescription.trim().isNotEmpty)
            _suspectSection(report),
          if (t.showVictims) _victimsSection(report),
          _servicesSection(data),
          _dispatchInstructionsSection(data),
          _notesSection(data),
          if (t.showReporterFiles || data.reporterFiles.isNotEmpty)
            ..._attachmentSections(
              title: 'Reporter attachments',
              emptyText: 'The reporter did not attach any files.',
              files: data.reporterFiles,
            ),
          ..._attachmentSections(
            title: 'Responder attachments',
            emptyText: 'No responder uploaded any files.',
            files: data.responderFiles,
          ),
        ];
      },
    );
  }

  // ─── Report-type template ───────────────────────────────────────────────

  /// Which of the five report types this PDF follows. An older SMS report
  /// was filed as preCallGuidance with source 'sms', so the stored source is
  /// checked as well (same rule as the dialog and the table).
  static _ReportTemplate _templateOf(ReportModel report) {
    final kind = isSmsReportOrigin(source: report.source, type: report.reportType)
        ? ReportType.sms
        : report.reportType;

    switch (kind) {
      case ReportType.normal:
        return const _ReportTemplate(
          kind: ReportType.normal,
          label: 'Normal report',
          filedHow: 'Reporter, through the mobile app (full form)',
          blurb: 'Filed by the reporter in the app with the full form: '
              'description, people affected and photos or videos.',
          color: PdfColor.fromInt(0xFF2563EB),
        );
      case ReportType.preCallGuidance:
        return const _ReportTemplate(
          kind: ReportType.preCallGuidance,
          label: 'Pre-call guidance',
          filedHow: 'Reporter, through the mobile app (safety questions)',
          blurb: 'Filed in the app after the reporter answered the '
              'pre-call safety questions. The answers below decided the '
              'priority and which services were alerted.',
          color: PdfColor.fromInt(0xFF7C3AED),
        );
      case ReportType.quick:
        return const _ReportTemplate(
          kind: ReportType.quick,
          label: 'Quick report',
          filedHow: 'Reporter, through the mobile app (quick report)',
          blurb: 'Filed in the app with the fewest steps. Details can be '
              'thin: rely on the location, landmark and any attachments.',
          color: PdfColor.fromInt(0xFFB45309),
        );
      case ReportType.sms:
        return const _ReportTemplate(
          kind: ReportType.sms,
          label: 'SMS report',
          filedHow: 'Dispatcher, from a text message (Log SMS Report)',
          blurb: 'Logged by a dispatcher from a text message. The reporter '
              'is a guest, there is no written description, and no files '
              'can be attached. Context comes from the landmark and the '
              'safety answers.',
          color: PdfColor.fromInt(0xFF0369A1),
          reporterIsGuest: true,
          createdLabel: 'Logged by dispatcher',
        );
      case ReportType.walkIn:
        return const _ReportTemplate(
          kind: ReportType.walkIn,
          label: 'Walk-in report',
          filedHow: 'Dispatcher, for a person at the station (Log Walk-in)',
          blurb: 'Filed by a dispatcher for a person who reported in '
              'person at the station. The reporter is a guest, and no '
              'safety questions or files are recorded.',
          color: PdfColor.fromInt(0xFF0F766E),
          reporterIsGuest: true,
          createdLabel: 'Logged by dispatcher',
        );
    }
  }

  static pw.Widget _templateBanner(_ReportTemplate t) {
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: pw.BoxDecoration(
        color: _panel,
        border: pw.Border(left: pw.BorderSide(color: t.color, width: 3)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            t.label.toUpperCase(),
            style: pw.TextStyle(
              color: t.color,
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              letterSpacing: 0.8,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            t.blurb,
            style: const pw.TextStyle(color: _ink, fontSize: 9, lineSpacing: 1.5),
          ),
        ],
      ),
    );
  }

  static pw.Widget _prankBanner(ReportModel report) {
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _brand, width: 1),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Text(
        'FLAGGED AS A PRANK REPORT'
        '${report.prankFlaggedAt == null ? '' : ' on ${_formatDate(report.prankFlaggedAt!)}'}'
        '. Treat the details below with care.',
        style: pw.TextStyle(
          color: _brand,
          fontSize: 9,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
    );
  }

  // ─── Fonts ──────────────────────────────────────────────────────────────

  static const _regularAsset = 'assets/fonts/NotoSans-Regular.ttf';
  static const _boldAsset = 'assets/fonts/NotoSans-Bold.ttf';

  static ByteData? _regularBytes;
  static ByteData? _boldBytes;

  /// Noto Sans (Latin, Cyrillic, Greek, accents) is bundled with the app, so
  /// export never depends on the network, CORS, or Google's versioned font
  /// URLs. There is deliberately no Helvetica fallback: the built-in PDF
  /// fonts only cover Latin-1, and text such as curly quotes or an en dash
  /// in a report description makes them throw mid-layout.
  static Future<pw.ThemeData> _theme() async {
    try {
      final regular = _regularBytes ??= await rootBundle.load(_regularAsset);
      final bold = _boldBytes ??= await rootBundle.load(_boldAsset);
      return pw.ThemeData.withFont(
        base: pw.Font.ttf(regular),
        bold: pw.Font.ttf(bold),
      );
    } catch (e, st) {
      debugPrint('PDF font assets failed to load: $e');
      throw ReportPdfException(ReportPdfStage.fonts, cause: e, stackTrace: st);
    }
  }

  // ─── Page chrome ────────────────────────────────────────────────────────

  // ─── Service role (Primary / Secondary) ──────────────────────────────────

  /// Which part of the incident this PDF is about.
  ///
  ///  * A dispatcher's export is their own station's response: the label says
  ///    whether their service is the report's PRIMARY service (the one the
  ///    reporter's emergency type points at) or a SECONDARY one it was
  ///    forwarded to, e.g. "Primary Service (Fire)".
  ///  * A Super Admin's export has no single station: it names the primary
  ///    service and lists the secondary ones.
  static _ServiceRole _roleOf(ReportModel report) {
    final own = report.response;

    if (own != null) {
      final isPrimary =
          own.isPrimary || own.serviceType == report.emergencyType;

      return _ServiceRole(
        isPrimary: isPrimary,
        label: '${isPrimary ? 'Primary' : 'Secondary'} Service '
            '(${_departmentLabel(own.serviceType)})',
      );
    }

    final secondary = report.secondaryServices
        .where((type) => type != report.emergencyType)
        .map(_departmentLabel)
        .toList();

    return _ServiceRole(
      isPrimary: null,
      label: 'Primary Service (${_departmentLabel(report.emergencyType)})'
          '${secondary.isEmpty ? '' : ' + Secondary (${secondary.join(', ')})'}',
    );
  }

  /// "Service Role: Primary Service (Fire)" as a coloured pill: brand colour
  /// for primary, blue for secondary, grey when the report covers several.
  static pw.Widget _roleBadge(ReportModel report, {double fontSize = 9}) {
    final role = _roleOf(report);
    final color = role.isPrimary == null
        ? _muted
        : (role.isPrimary! ? _brand : _link);

    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: pw.BoxDecoration(
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: color, width: 1),
      ),
      child: pw.Text(
        'Service Role: ${role.label}',
        style: pw.TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
    );
  }

  static pw.Widget _header(ReportModel report, DateTime generatedAt) {
    final role = _roleOf(report);

    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 6),
      margin: const pw.EdgeInsets.only(bottom: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _brand, width: 1.5)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'Saup Angeles Emergency Dispatch',
                style: pw.TextStyle(
                  color: _brand,
                  fontSize: 15,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 0.6,
                ),
              ),
              pw.Text(
                'Official incident record',
                style: const pw.TextStyle(color: _muted, fontSize: 8),
              ),
            ],
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                '${_departmentLabel(report.emergencyType)} Department',
                style: pw.TextStyle(
                  color: _ink,
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              // On every page, so a loose page still says which service wrote
              // it.
              pw.Text(
                'Service Role: ${role.label}',
                style: pw.TextStyle(
                  color: role.isPrimary == null
                      ? _muted
                      : (role.isPrimary! ? _brand : _link),
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                'Date generated: ${_formatDate(generatedAt)}',
                style: const pw.TextStyle(color: _muted, fontSize: 8),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _footer(pw.Context context, UserModel? exportedBy) {
    final by = exportedBy == null
        ? 'Saup Angeles'
        : '${exportedBy.fullName} (${exportedBy.role}'
            '${exportedBy.employeeId.isEmpty ? '' : ', ID ${exportedBy.employeeId}'})';

    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _line)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Confidential - for official use only. Exported by $by',
            style: const pw.TextStyle(color: _muted, fontSize: 7.5),
          ),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(color: _muted, fontSize: 7.5),
          ),
        ],
      ),
    );
  }

  // ─── Sections ───────────────────────────────────────────────────────────

  static pw.Widget _title(ReportModel report, _ReportTemplate t) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          'OFFICIAL INCIDENT REPORT  |  ${t.label.toUpperCase()}',
          style: pw.TextStyle(
            color: _muted,
            fontSize: 9,
            fontWeight: pw.FontWeight.bold,
            letterSpacing: 1,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          report.referenceNumber.isEmpty ? '-' : report.referenceNumber,
          style: pw.TextStyle(
            color: _ink,
            fontSize: 22,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 6),
        // The first thing under the reference number: is this the primary
        // service's record or a secondary service's?
        _roleBadge(report, fontSize: 10),
      ],
    );
  }

  static pw.Widget _summary(_ReportPdfData data, _ReportTemplate t) {
    final report = data.report;
    final fileCount = data.reporterFiles.length + data.responderFiles.length;
    final overall = report.overallStatus;

    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        color: _panel,
        border: pw.Border.all(color: _line),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      // The reference number is already the page title just above.
      child: pw.Column(
        children: [
          _row('Incident type', _departmentLabel(report.emergencyType)),
          _row('Report type', t.label),
          _row('How it was filed', t.filedHow),
          if (report.emergencyType == EmergencyType.police &&
              report.policeConcernType != null)
            _row(
              'Concern type',
              '${_humanize(report.policeConcernType!.name)} (non-emergency)',
            ),
          if (report.emergencyType == EmergencyType.fire &&
              report.fireType != null)
            _row('Fire type', report.fireType!.label),
          if (report.secondaryServices.isNotEmpty)
            _row(
              'Also alerted',
              report.secondaryServices.map(_departmentLabel).join(', '),
            ),
          _row('Priority', priorityLabel(report.priority)),
          _row('Status', _humanize(report.status.name)),
          if (overall != null && overall != report.status)
            _row('Overall incident status', _humanize(overall.name)),
          _row(t.createdLabel, _formatDate(report.createdAt)),
          if (report.reportedAt != null)
            _row('SMS sent by reporter', _formatDate(report.reportedAt!)),
          _row('Resolved', _formatOptional(report.resolvedAt)),
          if (report.isPrank)
            _row(
              'Prank flag',
              report.prankFlaggedAt == null
                  ? 'Flagged as a prank'
                  : 'Flagged as a prank on ${_formatDate(report.prankFlaggedAt!)}',
            ),
          if (report.isUnrouted)
            _row('Routing', 'Not routed - no active station of this type'),
          _row('Attachments', '$fileCount file(s) on record'),
        ],
      ),
    );
  }

  /// Landmark text from the reporting app (`locationDescription`) and/or the
  /// one typed in Log SMS Report (`landmark`), without repeating itself.
  static String _landmarkText(ReportModel report) {
    final parts = <String>[];
    for (final raw in [report.locationDescription, report.landmark]) {
      final v = raw.trim();
      if (v.isNotEmpty && !parts.contains(v)) parts.add(v);
    }
    return parts.join('\n');
  }

  static pw.Widget _locationSection(_ReportPdfData data) {
    final report = data.report;
    final lat = report.location.latitude;
    final lng = report.location.longitude;
    final mapsUrl = 'https://www.google.com/maps?q=$lat,$lng';
    final landmark = _landmarkText(report);
    final geocoded = data.address?.trim() ?? '';
    // The address the reporter confirmed on the form wins over a geocoded pin.
    final address = report.address.isNotEmpty ? report.address : geocoded;

    return _section('Incident location and landmark', [
      pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.only(top: 2, bottom: 6),
        padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: const pw.BoxDecoration(
          color: _panel,
          border: pw.Border(left: pw.BorderSide(color: _brand, width: 3)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'LANDMARK (as described by the reporter)',
              style: pw.TextStyle(
                color: _muted,
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                letterSpacing: 0.6,
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              landmark.isEmpty ? 'No landmark was provided.' : landmark,
              style: pw.TextStyle(
                color: _ink,
                fontSize: 12,
                lineSpacing: 2,
                fontWeight:
                    landmark.isEmpty ? pw.FontWeight.normal : pw.FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
      _row('Address', address.isEmpty ? 'Not available' : address),
      _row('Coordinates',
          '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}'),
      if (report.locationAccuracy != null)
        _row('GPS accuracy', '\u00B1${report.locationAccuracy!.round()} m'),
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: _rowPadding),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
              width: _labelWidth,
              child: pw.Text(
                'Map link',
                style: const pw.TextStyle(color: _muted, fontSize: 9),
              ),
            ),
            pw.Expanded(
              child: pw.UrlLink(
                destination: mapsUrl,
                child: pw.Text(
                  mapsUrl,
                  style: const pw.TextStyle(
                    color: _link,
                    fontSize: 9,
                    decoration: pw.TextDecoration.underline,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ], keepTogether: true);
  }

  /// Who reported it. Every type shows the reporter and contact number; the
  /// rest depends on how the report was filed (app account snapshot, SMS
  /// guest, or a walk-in at the counter).
  static pw.Widget _reporterSection(_ReportPdfData data, _ReportTemplate t) {
    final report = data.report;
    final snapshot = report.reporterSnapshot;
    final contact = report.reporterContactNumber.trim();

    return _section('Reporter details', [
      _row('Reporter', data.reporterName),
      _row('Contact number', contact.isEmpty ? 'Not provided' : contact),
      if (t.reporterIsGuest)
        _row('Account', 'Guest - no app account')
      else ...[
        _row('Reporter user ID', _orDash(report.userID)),
        _row(
          'Registered address',
          (snapshot?.address.trim().isNotEmpty ?? false)
              ? snapshot!.address.trim()
              : 'Not saved on this report',
        ),
      ],
      if (report.reportType == ReportType.walkIn &&
          data.reporterName == anonymousWalkInName)
        _row('Note', 'The person at the counter declined to give details.'),
      if (snapshot != null)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: pw.Text(
            _snapshotNote(snapshot),
            style: const pw.TextStyle(color: _muted, fontSize: 8),
          ),
        ),
    ], keepTogether: true);
  }

  static String _snapshotNote(ReporterSnapshot snapshot) {
    final edited = snapshot.profileUpdatedAt;
    final at = edited ?? snapshot.verifiedAt;
    final when = at == null ? '' : ' on ${_formatDate(at)}';

    final lead = snapshot.isCreationCapture
        ? 'Details saved from the reporter\'s profile when this report was '
            'filed (profile last updated$when).'
        : edited != null
            ? 'Details saved from the reporter\'s updated profile$when.'
            : 'Details saved from the verified profile$when.';

    return '$lead Later profile edits do not change this report.';
  }

  /// Other people who reported the same incident, and repeat reports from the
  /// same reporter that were folded into this one.
  static List<pw.Widget> _corroborationSections(ReportModel report) {
    if (!report.isCorroborated &&
        !report.hasFollowUps &&
        report.sameIncidentAs == null &&
        !report.confirmedNewIncident) {
      return const [];
    }

    final others = report.nearbyReportCount;

    return [
      _section(
        report.isCorroborated
            ? '${report.peopleReporting} people reported this'
            : 'Follow-up reports',
        [
          if (report.isCorroborated)
            pw.Text(
              '$others other ${others == 1 ? 'person' : 'people'} reported '
              'the same kind of emergency within '
              '${kClusterRadiusMeters.round()} m in the last hour. Each is '
              'counted once; flagged accounts and prank reports are not '
              'counted.',
              style: const pw.TextStyle(color: _ink, fontSize: 9, lineSpacing: 2),
            ),
          if (report.sameIncidentAs != null)
            _row('Reporter said', 'Same incident as ${report.sameIncidentAs}'),
          if (report.confirmedNewIncident)
            _row('Reporter said', 'This is a new incident'),
          if (report.hasFollowUps) ...[
            pw.SizedBox(height: 4),
            pw.Text(
              'More details from the same reporter (${report.followUps.length})',
              style: pw.TextStyle(
                color: _muted,
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            for (final f in report.followUps) _followUpBlock(f),
          ],
        ],
      ),
    ];
  }

  static pw.Widget _followUpBlock(ReportFollowUp f) {
    final head = [
      if (f.referenceNumber.isNotEmpty) f.referenceNumber,
      f.reportType.label,
      if (f.createdAt != null) _formatDate(f.createdAt!),
      if (f.priority != null) '${_humanize(f.priority!)} priority',
    ].join('  |  ');

    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        color: _panel,
        border: pw.Border.all(color: _line),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            head,
            style: pw.TextStyle(
              color: _ink,
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          if (f.locationDescription.trim().isNotEmpty)
            pw.Text('Landmark: ${f.locationDescription.trim()}',
                style: const pw.TextStyle(color: _ink, fontSize: 9)),
          if (f.description.trim().isNotEmpty)
            pw.Text(f.description.trim(),
                style: const pw.TextStyle(color: _ink, fontSize: 9)),
          if (f.additionalInformation.trim().isNotEmpty)
            pw.Text(f.additionalInformation.trim(),
                style: const pw.TextStyle(color: _ink, fontSize: 9)),
          if (!f.hasDetails)
            pw.Text('No written details.',
                style: const pw.TextStyle(color: _muted, fontSize: 9)),
          if (f.victimCount > 0)
            pw.Text('People affected listed: ${f.victimCount}',
                style: const pw.TextStyle(color: _muted, fontSize: 8.5)),
          if (f.secondaryServices.isNotEmpty)
            pw.Text(
              'Also alerted: ${f.secondaryServices.map(_departmentLabel).join(', ')}',
              style: const pw.TextStyle(color: _muted, fontSize: 8.5),
            ),
        ],
      ),
    );
  }

  static pw.Widget _suspectSection(ReportModel report) {
    return _section('Suspect information', [
      pw.Text(
        report.suspectDescription.trim(),
        style: const pw.TextStyle(color: _ink, fontSize: 10, lineSpacing: 2),
      ),
    ]);
  }

  static pw.Widget _victimsSection(ReportModel report) {
    return _section('People affected (${report.victims.length})', [
      if (report.victims.isEmpty)
        pw.Text(
          'No people affected were recorded.',
          style: const pw.TextStyle(color: _muted, fontSize: 9),
        )
      else
        for (var i = 0; i < report.victims.length; i++)
          _block(
            'Person ${i + 1}',
            report.victims[i] is Map
                ? Map<String, dynamic>.from(report.victims[i] as Map)
                : {'victim': report.victims[i]},
          ),
    ]);
  }

  static pw.Widget _narrativeSection(ReportModel report, _ReportTemplate t) {
    final description = report.description.trim();
    final notes = report.additionalInformation.trim();

    return _section(t.narrativeTitle, [
      pw.Text(
        'Description',
        style: pw.TextStyle(
          color: _muted,
          fontSize: 9,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
      pw.SizedBox(height: 3),
      pw.Text(
        description.isEmpty ? t.emptyDescription : description,
        style: pw.TextStyle(
          color: description.isEmpty ? _muted : _ink,
          fontSize: 10,
          lineSpacing: 2,
        ),
      ),
      if (notes.isNotEmpty) ...[
        pw.SizedBox(height: 10),
        pw.Text(
          'Extra notes from the reporter',
          style: pw.TextStyle(
            color: _muted,
            fontSize: 9,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Text(
          notes,
          style: const pw.TextStyle(color: _ink, fontSize: 10, lineSpacing: 2),
        ),
      ],
    ]);
  }

  static pw.Widget _guidanceSection(ReportModel report, _ReportTemplate t) {
    if (report.guidanceAnswers.isEmpty) {
      return _section('Pre-call guidance answers', [
        pw.Text(
          t.kind == ReportType.sms
              ? 'No safety questions were recorded for this SMS report.'
              : 'No guidance questions were answered for this report.',
          style: const pw.TextStyle(color: _muted, fontSize: 9),
        ),
      ], keepTogether: true);
    }

    return _section('Pre-call guidance answers', [
      pw.Table(
        border: pw.TableBorder.all(color: _line),
        columnWidths: const {
          0: pw.FlexColumnWidth(5),
          1: pw.FlexColumnWidth(1),
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: _panel),
            children: [_cell('Question', bold: true), _cell('Answer', bold: true)],
          ),
          for (final answer in report.guidanceAnswers)
            pw.TableRow(
              children: [
                _cell(answer.question.isEmpty ? '-' : answer.question),
                _cell(answer.answer ? 'Yes' : 'No', bold: true),
              ],
            ),
        ],
      ),
    ]);
  }

  // ─── Multi-agency response summary ──────────────────────────────────────

  static String _stationLabel(
    _ReportPdfData data,
    String serviceID,
    bool unrouted,
  ) {
    if (unrouted) return 'Not routed to a station yet';
    if (serviceID.isEmpty) return '-';
    return data.stationNames[serviceID] ?? serviceID;
  }

  static List<_ServiceView> _serviceViews(_ReportPdfData data) {
    final report = data.report;
    final summaries = {
      for (final s in report.serviceStatusEntries) s.serviceType: s,
    };
    final fullByType = {for (final r in data.responses) r.serviceType: r};

    final order = <EmergencyType>[
      ...report.involvedServices,
      ...fullByType.keys,
    ];
    final seen = <EmergencyType>{};
    final views = <_ServiceView>[];

    for (final type in order) {
      if (!seen.add(type)) continue;

      final full = fullByType[type];
      final summary = summaries[type];
      final isPrimary = type == report.emergencyType;

      if (full != null) {
        views.add(_ServiceView(
          type: type,
          isPrimary: full.isPrimary || isPrimary,
          station: _stationLabel(data, full.serviceID, full.isUnrouted),
          unit: _unitLabel(
            full.assignedResponderName.isNotEmpty
                ? full.assignedResponderName
                : full.assignedTo,
            full.assignedPartnerName,
          ),
          status: _humanize(full.status.name),
          dispatchedAt: full.dispatchedAt,
          arrivedAt: full.arrivedAt,
          resolvedAt: full.resolvedAt,
          detailed: true,
        ));
      } else if (summary != null && summary.isKnown) {
        views.add(_ServiceView(
          type: type,
          isPrimary: summary.isPrimary || isPrimary,
          station: _stationLabel(data, summary.serviceID, summary.isUnrouted),
          unit: summary.assignedUnitLabel,
          status: _humanize(summary.status!.name),
          updatedAt: summary.updatedAt,
          detailed: false,
        ));
      } else {
        views.add(_ServiceView(
          type: type,
          isPrimary: isPrimary,
          station: '-',
          unit: '',
          status: 'No update yet',
          detailed: false,
        ));
      }
    }

    // Reports from before the incident/response split have no `responses`:
    // their dispatch data lives on the report itself.
    final noResponseData = data.responses.isEmpty &&
        views.every((v) => v.status == 'No update yet');

    if (noResponseData && report.assignedTo.isNotEmpty) {
      return [
        _ServiceView(
          type: report.emergencyType,
          isPrimary: true,
          station: report.assignedAgencyLabel.isEmpty
              ? '-'
              : (data.stationNames[report.assignedAgencyLabel] ??
                  report.assignedAgencyLabel),
          unit: report.assignedUnitLabel,
          status: _humanize(report.status.name),
          dispatchedAt: report.dispatchedAt,
          arrivedAt: report.arrivedAt,
          resolvedAt: report.resolvedAt,
          detailed: true,
        ),
      ];
    }

    return views;
  }

  static String _unitLabel(String primary, String partner) {
    if (primary.isEmpty) return '';
    return partner.isEmpty ? primary : '$primary & $partner';
  }

  static pw.Widget _servicesSection(_ReportPdfData data) {
    final views = _serviceViews(data);

    return _section('Multi-agency response summary', [
      if (views.isEmpty)
        pw.Text(
          'No service has responded to this incident yet.',
          style: const pw.TextStyle(color: _muted, fontSize: 9),
        )
      else
        for (final v in views) _serviceBlock(v),
    ]);
  }

  static pw.Widget _serviceBlock(_ServiceView v) {
    String? dispatchToResolution;
    if (v.dispatchedAt != null && v.resolvedAt != null) {
      final d = v.resolvedAt!.difference(v.dispatchedAt!);
      if (!d.isNegative) dispatchToResolution = formatResponseTime(d);
    }

    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        color: _panel,
        border: pw.Border.all(color: _line),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          pw.Text(
            '${_departmentLabel(v.type)} - '
            '${v.isPrimary ? 'Primary service' : 'Secondary service'}',
            style: pw.TextStyle(
              color: _ink,
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 3),
          _row('Assigned agency / station', v.station),
          _row('Assigned responder', v.unit.isEmpty ? 'No responder assigned' : v.unit),
          _row('Status', v.status),
          if (v.detailed) ...[
            _row('Dispatched at', _formatOptional(v.dispatchedAt)),
            _row('Arrived on scene at', _formatOptional(v.arrivedAt)),
            _row('Resolved at', _formatOptional(v.resolvedAt)),
            if (dispatchToResolution != null)
              _row('Dispatch to resolution', dispatchToResolution),
          ] else ...[
            if (v.updatedAt != null)
              _row('Last updated', _formatDate(v.updatedAt!)),
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 2),
              child: pw.Text(
                'Detailed timestamps, notes and files for this service are '
                'visible only to its own dispatcher and the Super Admin.',
                style: const pw.TextStyle(color: _muted, fontSize: 8),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─── Dispatcher instructions ────────────────────────────────────────────

  static pw.Widget _dispatchInstructionsSection(_ReportPdfData data) {
    final rows = <({DispatchNote note, EmergencyType service})>[
      for (final r in data.responses)
        for (final n in r.dispatchInstructions) (note: n, service: r.serviceType),
    ]..sort((a, b) {
        final x = a.note.createdAt;
        final y = b.note.createdAt;
        if (x == null && y == null) return 0;
        if (x == null) return 1;
        if (y == null) return -1;
        return x.compareTo(y);
      });

    final multi = data.responses.length > 1;

    return _section('Dispatcher instructions', [
      if (rows.isEmpty)
        pw.Text(
          'No dispatch instructions were written.',
          style: const pw.TextStyle(color: _muted, fontSize: 9),
        )
      else
        pw.Table(
          border: pw.TableBorder.all(color: _line),
          columnWidths: {
            0: const pw.FlexColumnWidth(2.3),
            1: const pw.FlexColumnWidth(1.8),
            2: const pw.FlexColumnWidth(1.8),
            if (multi) 3: const pw.FlexColumnWidth(1.1),
            (multi ? 4 : 3): const pw.FlexColumnWidth(4.5),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: _panel),
              children: [
                _cell('Date and time', bold: true),
                _cell('Written by', bold: true),
                _cell('For responder', bold: true),
                if (multi) _cell('Service', bold: true),
                _cell('Instruction', bold: true),
              ],
            ),
            for (final row in rows)
              pw.TableRow(
                verticalAlignment: pw.TableCellVerticalAlignment.top,
                children: [
                  _cell(row.note.createdAt == null
                      ? '-'
                      : _formatDate(row.note.createdAt!)),
                  _cell(_orDash(row.note.authorName)),
                  _cell(_orDash(row.note.responderName)),
                  if (multi) _cell(_departmentLabel(row.service)),
                  _cell(_truncate(row.note.text, _maxNoteChars)),
                ],
              ),
          ],
        ),
    ]);
  }

  // ─── Responder notes log ────────────────────────────────────────────────

  /// A table row cannot be split across pages, so one very long note is cut
  /// here rather than failing the whole export.
  static const int _maxNoteChars = 3000;

  static pw.Widget _notesSection(_ReportPdfData data) {
    final rows = <({ResponderNote note, EmergencyType service})>[
      for (final r in data.responses)
        for (final n in r.notes) (note: n, service: r.serviceType),
    ]..sort((a, b) {
        final x = a.note.createdAt;
        final y = b.note.createdAt;
        if (x == null && y == null) return 0;
        if (x == null) return 1;
        if (y == null) return -1;
        return x.compareTo(y);
      });

    final multi = data.responses.length > 1;
    final noteColumn = multi ? 3 : 2;
    final hiddenOthers = data.report.allResponses.isEmpty &&
        data.report.involvedServices.length > data.responses.length;

    return _section('Responder notes log', [
      if (rows.isEmpty)
        pw.Text(
          'No responder notes were recorded.',
          style: const pw.TextStyle(color: _muted, fontSize: 9),
        )
      else
        pw.Table(
          border: pw.TableBorder.all(color: _line),
          columnWidths: {
            0: const pw.FlexColumnWidth(2.3),
            1: const pw.FlexColumnWidth(1.8),
            if (multi) 2: const pw.FlexColumnWidth(1.1),
            noteColumn: const pw.FlexColumnWidth(5),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: _panel),
              children: [
                _cell('Date and time', bold: true),
                _cell('Author', bold: true),
                if (multi) _cell('Service', bold: true),
                _cell('Note', bold: true),
              ],
            ),
            for (final row in rows)
              pw.TableRow(
                verticalAlignment: pw.TableCellVerticalAlignment.top,
                children: [
                  _cell(row.note.createdAt == null
                      ? '-'
                      : _formatDate(row.note.createdAt!)),
                  _cell(row.note.authorName.isNotEmpty
                      ? row.note.authorName
                      : (row.note.authorID.isEmpty ? '-' : row.note.authorID)),
                  if (multi) _cell(_departmentLabel(row.service)),
                  _cell(
                    '${_truncate(row.note.text, _maxNoteChars)}'
                    '${row.note.isEdited ? ' (edited)' : ''}',
                  ),
                ],
              ),
          ],
        ),
      if (hiddenOthers)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: pw.Text(
            'Notes from the other services on this incident are visible only '
            'to those services.',
            style: const pw.TextStyle(color: _muted, fontSize: 8),
          ),
        ),
    ]);
  }

  // ─── Attachments (images embedded) ──────────────────────────────────────

  static const double _cardWidth = 250;
  static const double _cardGap = 12;
  static const double _imageMaxHeight = 190;

  /// One titled group: embedded photos two per row, then a table for
  /// everything that is not an embedded image (videos, audio, PDFs, photos
  /// that were not downloaded). Each row is an unsplittable Container, and
  /// the heading travels with the first row, so nothing is stranded or cut
  /// at a page edge.
  static List<pw.Widget> _attachmentSections({
    required String title,
    required String emptyText,
    required List<_PdfAttachment> files,
  }) {
    final heading = '$title (${files.length})';

    if (files.isEmpty) {
      return [
        _section(heading, [
          pw.Text(emptyText,
              style: const pw.TextStyle(color: _muted, fontSize: 9)),
        ], keepTogether: true),
      ];
    }

    final embedded = [
      for (final f in files)
        if (f.kind == _AttachmentKind.image && f.loaded != null) f,
    ];
    final others = [
      for (final f in files)
        if (!(f.kind == _AttachmentKind.image && f.loaded != null)) f,
    ];

    final rows = <pw.Widget>[
      for (var i = 0; i < embedded.length; i += 2)
        pw.Container(
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _imageCard(embedded[i]),
              if (i + 1 < embedded.length) ...[
                pw.SizedBox(width: _cardGap),
                _imageCard(embedded[i + 1]),
              ],
            ],
          ),
        ),
    ];

    final widgets = <pw.Widget>[];

    if (rows.isNotEmpty) {
      widgets.add(_section(heading, [rows.first], keepTogether: true));
      for (final row in rows.skip(1)) {
        widgets.add(pw.Padding(
          padding: const pw.EdgeInsets.only(top: 8),
          child: row,
        ));
      }
    }

    if (others.isNotEmpty) {
      final table = pw.Table(
        border: pw.TableBorder.all(color: _line),
        columnWidths: const {
          0: pw.FlexColumnWidth(3),
          1: pw.FlexColumnWidth(1),
          2: pw.FlexColumnWidth(2),
          3: pw.FlexColumnWidth(2.4),
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: _panel),
            children: [
              _cell('File (tap to open)', bold: true),
              _cell('Type', bold: true),
              _cell('Uploaded by', bold: true),
              _cell('Uploaded at', bold: true),
            ],
          ),
          for (final f in others)
            pw.TableRow(
              children: [
                pw.Padding(
                  padding:
                      const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: pw.UrlLink(
                    destination: f.url,
                    child: pw.Text(
                      _shortenName(f.fileName, 60),
                      style: const pw.TextStyle(
                        color: _link,
                        fontSize: 9,
                        decoration: pw.TextDecoration.underline,
                      ),
                    ),
                  ),
                ),
                _cell(f.typeLabel),
                _cell(f.uploadedBy.isEmpty ? '-' : f.uploadedBy),
                _cell(f.uploadedAt == null ? '-' : _formatDate(f.uploadedAt!)),
              ],
            ),
        ],
      );

      if (rows.isEmpty) {
        widgets.add(_section(heading, [table]));
      } else {
        widgets.add(pw.SizedBox(height: 8));
        widgets.add(table);
      }
    }

    return widgets;
  }

  /// Photo + caption (file name, uploader, upload time), scaled to the card
  /// width keeping its aspect ratio, so it can never overflow the margins.
  static pw.Widget _imageCard(_PdfAttachment f) {
    const inner = _cardWidth - 14; // 6 padding + 1 border on each side
    final image = f.loaded?.image;

    pw.Widget visual;

    if (image != null) {
      final w = image.width;
      final h = image.height;
      final natural = (w != null && h != null && w > 0 && h > 0)
          ? inner * h / w
          : _imageMaxHeight * 0.8;
      final height = natural.clamp(70.0, _imageMaxHeight).toDouble();

      visual = pw.SizedBox(
        width: inner,
        height: height,
        child: pw.Image(
          image,
          fit: pw.BoxFit.contain,
          alignment: pw.Alignment.center,
        ),
      );
    } else {
      visual = pw.Container(
        width: inner,
        height: 70,
        alignment: pw.Alignment.center,
        padding: const pw.EdgeInsets.all(6),
        decoration: pw.BoxDecoration(
          color: _panel,
          border: pw.Border.all(color: _line),
        ),
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          children: [
            pw.Text(
              'Image could not be embedded',
              style: pw.TextStyle(
                color: _ink,
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              f.loaded?.error ?? 'Unknown error',
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(color: _muted, fontSize: 7.5),
            ),
            pw.SizedBox(height: 2),
            pw.UrlLink(
              destination: f.url,
              child: pw.Text(
                'Open original',
                style: const pw.TextStyle(
                  color: _link,
                  fontSize: 8,
                  decoration: pw.TextDecoration.underline,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return pw.Container(
      width: _cardWidth,
      padding: const pw.EdgeInsets.all(6),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _line),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          visual,
          pw.SizedBox(height: 5),
          pw.Text(
            _shortenName(f.fileName, 38),
            style: pw.TextStyle(
              color: _ink,
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.Text(
            'Uploaded by: ${f.uploadedBy.isEmpty ? '-' : f.uploadedBy}',
            style: const pw.TextStyle(color: _muted, fontSize: 8),
          ),
          pw.Text(
            'Uploaded: ${f.uploadedAt == null ? '-' : _formatDate(f.uploadedAt!)}',
            style: const pw.TextStyle(color: _muted, fontSize: 8),
          ),
          pw.Text(
            'Source: ${f.source}',
            style: const pw.TextStyle(color: _muted, fontSize: 8),
          ),
        ],
      ),
    );
  }

  // ─── Building blocks ────────────────────────────────────────────────────

  static const double _labelWidth = 130;

  /// Vertical padding above and below each key/value row.
  static const double _rowPadding = 2;

  /// A titled block of rows.
  ///
  /// [keepTogether] wraps the block in a Container. Unlike a bare Column,
  /// a Container cannot be split by MultiPage, so a short section that does
  /// not fit the rest of the page moves whole to the next page instead of
  /// leaving its heading stranded at the bottom with the rows (or one
  /// orphaned row) on an otherwise empty page. Use it only for sections of
  /// bounded height: a widget taller than a full page cannot be unsplit and
  /// would throw, so long content (victims, notes, the guidance table)
  /// stays splittable.
  static pw.Widget _section(
    String title,
    List<pw.Widget> children, {
    bool keepTogether = false,
  }) {
    final column = pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      // Size to the content: the default (max) makes a split Column claim
      // all the remaining height of the page.
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.SizedBox(height: 10),
        pw.Text(
          title.toUpperCase(),
          style: pw.TextStyle(
            color: _brand,
            fontSize: 9,
            fontWeight: pw.FontWeight.bold,
            letterSpacing: 0.8,
          ),
        ),
        pw.Divider(color: _line, thickness: 0.8, height: 8),
        ...children,
      ],
    );

    return keepTogether ? pw.Container(child: column) : column;
  }

  static pw.Widget _row(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: _rowPadding),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: _labelWidth,
            child: pw.Text(
              label,
              style: const pw.TextStyle(color: _muted, fontSize: 9),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              style: const pw.TextStyle(color: _ink, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }

  /// Key/value box for free-form maps (victims).
  static pw.Widget _block(String title, Map<String, dynamic> entries) {
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        color: _panel,
        border: pw.Border.all(color: _line),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              color: _ink,
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 3),
          for (final entry in entries.entries)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
              child: pw.Text(
                '${_humanize(entry.key)}: ${_formatValue(entry.value)}',
                style: const pw.TextStyle(color: _ink, fontSize: 9),
              ),
            ),
        ],
      ),
    );
  }

  static pw.Widget _cell(String text, {bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          color: _ink,
          fontSize: 9,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  // ─── Helpers ────────────────────────────────────────────────────────────

  static String _fileName(ReportModel report) {
    final base = report.referenceNumber.trim().isEmpty
        ? report.reportID
        : report.referenceNumber.trim();
    final safe = base.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return 'Incident-Report-$safe.pdf';
  }

  static String _bulkFileName() {
    final n = AppClock.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return 'Saup-Angeles-Incident-Reports-${n.year}${two(n.month)}${two(n.day)}-'
        '${two(n.hour)}${two(n.minute)}.pdf';
  }

  static String _departmentLabel(EmergencyType type) {
    switch (type) {
      case EmergencyType.medical:
        return 'Medical & Rescue';
      case EmergencyType.police:
        return 'Police';
      case EmergencyType.fire:
        return 'Fire';
    }
  }

  static String _truncate(String value, int max) =>
      value.length <= max ? value : '${value.substring(0, max)}... (shortened)';

  /// Keeps the start and the extension of a long file name:
  /// "IMG_20261003_1441...9912.jpg".
  static String _shortenName(String name, int max) {
    if (name.length <= max) return name;
    final dot = name.lastIndexOf('.');
    final ext = (dot > 0 && name.length - dot <= 6) ? name.substring(dot) : '';
    final keep = max - ext.length - 3;
    return keep < 4 ? name.substring(0, max) : '${name.substring(0, keep)}...$ext';
  }

  /// Last path segment of a Firebase Storage URL
  /// (".../o/reports%2Fabc%2Fphoto.jpg?alt=media" -> "photo.jpg").
  static String _nameFromUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return 'attachment';
    String path;
    try {
      path = Uri.decodeComponent(uri.path);
    } catch (_) {
      path = uri.path;
    }
    final cut = path.lastIndexOf('/');
    final name = cut == -1 ? path : path.substring(cut + 1);
    return name.isEmpty ? 'attachment' : name;
  }

  static String _orDash(String value) => value.trim().isEmpty ? '-' : value;

  /// "onScene" -> "On Scene", "preCallGuidance" -> "Pre Call Guidance".
  static String _humanize(String value) {
    if (value.isEmpty) return value;
    final spaced = value.replaceAllMapped(
      RegExp(r'([a-z])([A-Z])'),
      (m) => '${m[1]} ${m[2]}',
    );
    return spaced[0].toUpperCase() + spaced.substring(1);
  }

  static String _formatValue(dynamic value) {
    if (value == null) return '-';
    if (value is bool) return value ? 'Yes' : 'No';
    if (value is Timestamp) return _formatDate(value.toDate());
    if (value is GeoPoint) {
      return '${value.latitude.toStringAsFixed(6)}, '
          '${value.longitude.toStringAsFixed(6)}';
    }
    if (value is Map) {
      if (value.isEmpty) return '-';
      return value.entries
          .map((e) => '${_humanize(e.key.toString())}: ${_formatValue(e.value)}')
          .join('; ');
    }
    if (value is String) {
      final trimmed = value.trim();
      switch (trimmed.toLowerCase()) {
        case 'true':
          return 'Yes';
        case 'false':
          return 'No';
      }
      return trimmed.isEmpty ? '-' : trimmed;
    }
    if (value is Iterable) {
      if (value.isEmpty) return '-';
      return value.map(_formatValue).join(', ');
    }
    return value.toString();
  }

  static String _formatOptional(DateTime? date) =>
      date == null ? 'Not recorded' : _formatDate(date);

  /// e.g. "Oct 3, 2026, 2:41 PM" in the exporting dispatcher's local time.
  static String _formatDate(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final d = date.toLocal();
    final hour12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final minute = d.minute.toString().padLeft(2, '0');
    final period = d.hour < 12 ? 'AM' : 'PM';
    return '${months[d.month - 1]} ${d.day}, ${d.year}, $hour12:$minute $period';
  }
}

enum _AttachmentKind { image, video, audio, pdf, other }

/// One file shown in the PDF, from either the reporter or a responder.
class _PdfAttachment {
  final String url;
  final String fileName;
  final _AttachmentKind kind;
  final String source;
  final String uploadedBy;
  final DateTime? uploadedAt;

  /// Set for images only, and only when downloads were attempted.
  PdfImageLoadResult? loaded;

  _PdfAttachment({
    required this.url,
    required this.fileName,
    required this.kind,
    required this.source,
    required this.uploadedBy,
    required this.uploadedAt,
  });

  String get typeLabel => switch (kind) {
        _AttachmentKind.image => 'Image',
        _AttachmentKind.video => 'Video',
        _AttachmentKind.audio => 'Audio',
        _AttachmentKind.pdf => 'PDF',
        _AttachmentKind.other => 'File',
      };
}

/// Everything the layout needs, fetched up front, so layout itself is
/// synchronous and cannot fail on the network.
/// Primary / Secondary label of a report's PDF. [isPrimary] is null when the
/// report covers several services (a Super Admin export).
class _ServiceRole {
  final bool? isPrimary;
  final String label;

  const _ServiceRole({required this.isPrimary, required this.label});
}

class _ReportPdfData {
  final ReportModel report;
  final String reporterName;
  final String? address;
  final Map<String, String> stationNames;
  final List<ResponseModel> responses;
  final List<_PdfAttachment> reporterFiles;
  final List<_PdfAttachment> responderFiles;

  const _ReportPdfData({
    required this.report,
    required this.reporterName,
    required this.address,
    required this.stationNames,
    required this.responses,
    required this.reporterFiles,
    required this.responderFiles,
  });
}

/// One service's block in "Multi-agency response summary".
class _ServiceView {
  final EmergencyType type;
  final bool isPrimary;
  final String station;
  final String unit;
  final String status;
  final DateTime? dispatchedAt;
  final DateTime? arrivedAt;
  final DateTime? resolvedAt;
  final DateTime? updatedAt;

  /// False when only the notes-free published summary was readable.
  final bool detailed;

  const _ServiceView({
    required this.type,
    required this.isPrimary,
    required this.station,
    required this.unit,
    required this.status,
    this.dispatchedAt,
    this.arrivedAt,
    this.resolvedAt,
    this.updatedAt,
    required this.detailed,
  });
}

/// What one report type shows in the PDF. Keep in step with the detail
/// dialog (report_detail_dialog.dart) and ReportType.
class _ReportTemplate {
  final ReportType kind;
  final String label;
  final String filedHow;
  final String blurb;
  final PdfColor color;
  final bool reporterIsGuest;
  final String createdLabel;

  const _ReportTemplate({
    required this.kind,
    required this.label,
    required this.filedHow,
    required this.blurb,
    required this.color,
    this.reporterIsGuest = false,
    this.createdLabel = 'Created',
  });

  /// The safety questions: always for pre-call and SMS (an empty list is
  /// worth saying), otherwise only when the report has answers.
  bool showGuidance(ReportModel report) =>
      kind == ReportType.preCallGuidance ||
      kind == ReportType.sms ||
      report.guidanceAnswers.isNotEmpty;

  /// SMS reports carry no written description (the dialog hides the card
  /// too); every other type always shows it.
  bool showNarrative(ReportModel report) =>
      kind != ReportType.sms ||
      report.description.trim().isNotEmpty ||
      report.additionalInformation.trim().isNotEmpty;

  /// People affected come from the app forms only.
  bool get showVictims =>
      kind == ReportType.normal ||
      kind == ReportType.preCallGuidance ||
      kind == ReportType.quick;

  /// Only the app can attach photos, videos or audio.
  bool get showReporterFiles => showVictims;

  String get narrativeTitle => switch (kind) {
        ReportType.walkIn => 'What the person reported',
        _ => 'Description and notes',
      };

  String get emptyDescription => switch (kind) {
        ReportType.quick => 'A quick report: no description was written.',
        _ => 'The reporter did not write a description.',
      };
}