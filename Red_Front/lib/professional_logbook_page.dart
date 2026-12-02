import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:phosphor_icons/phosphor_icons.dart';

import 'airspace_theme.dart';
import 'app_feedback.dart';
import 'app_session.dart';

const _logbookApi = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://xpertcommunity-production.up.railway.app',
);

class ProfessionalLogbookPage extends StatefulWidget {
  const ProfessionalLogbookPage({super.key});

  @override
  State<ProfessionalLogbookPage> createState() =>
      _ProfessionalLogbookPageState();
}

class _ProfessionalLogbookPageState extends State<ProfessionalLogbookPage> {
  List<_LogbookFlight> _flights = const [];
  bool _loading = true;
  bool _exporting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final user = AppSession.instance.currentUser;
    if (user == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await user.getIdToken();
      final response = await http.get(
        Uri.parse('$_logbookApi/api/dji-logs/flights'),
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('No fue posible consultar los vuelos.');
      }
      final payload = (jsonDecode(utf8.decode(response.bodyBytes)) as Map)
          .cast<String, dynamic>();
      final flights = (payload['flights'] as List? ?? const [])
          .map((item) =>
              _LogbookFlight.fromJson((item as Map).cast<String, dynamic>()))
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      if (mounted) setState(() => _flights = flights);
    } catch (error) {
      if (mounted) {
        setState(
            () => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _download() async {
    if (_flights.isEmpty || _exporting) return;
    setState(() => _exporting = true);
    try {
      final now = DateTime.now();
      final user = AppSession.instance.currentUser;
      final pilotName = user?.displayName?.trim().isNotEmpty == true
          ? user!.displayName!.trim()
          : (user?.email ?? 'Piloto UAS');
      final document = pw.Document(
        title: 'Bitácora profesional de vuelo UAS',
        author: pilotName,
        creator: 'Xpert Community',
      );
      final ink = PdfColor.fromHex('#171817');
      final lime = PdfColor.fromHex('#B9F227');
      final muted = PdfColor.fromHex('#6F746F');
      final line = PdfColor.fromHex('#E3E5E1');
      final rows = _flights.asMap().entries.map((entry) {
        final flight = entry.value;
        return <String>[
          '${entry.key + 1}',
          _dateTime(flight.date),
          flight.aircraft,
          flight.serial.isEmpty ? '-' : flight.serial,
          _duration(flight.durationSec),
          flight.distanceM >= 1000
              ? '${(flight.distanceM / 1000).toStringAsFixed(2)} km'
              : '${flight.distanceM.toStringAsFixed(0)} m',
          '${flight.maxAltitudeM.toStringAsFixed(0)} m',
          flight.verified ? 'Verificado' : 'Pendiente',
        ];
      }).toList();
      document.addPage(
        pw.MultiPage(
          pageTheme: pw.PageTheme(
            pageFormat: PdfPageFormat.a4.landscape,
            margin: const pw.EdgeInsets.fromLTRB(30, 28, 30, 26),
            theme: pw.ThemeData.withFont(
              base: pw.Font.helvetica(),
              bold: pw.Font.helveticaBold(),
            ),
          ),
          header: (context) => pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 16),
            padding: const pw.EdgeInsets.fromLTRB(18, 14, 18, 14),
            decoration: pw.BoxDecoration(
              color: ink,
              borderRadius: pw.BorderRadius.circular(10),
            ),
            child: pw.Row(children: [
              pw.Container(
                width: 34,
                height: 34,
                alignment: pw.Alignment.center,
                decoration:
                    pw.BoxDecoration(color: lime, shape: pw.BoxShape.circle),
                child: pw.Text('UAS',
                    style: pw.TextStyle(
                        color: ink,
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold)),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('BITÁCORA PROFESIONAL DE VUELO',
                        style: pw.TextStyle(
                            color: PdfColors.white,
                            fontSize: 16,
                            fontWeight: pw.FontWeight.bold)),
                    pw.SizedBox(height: 3),
                    pw.Text('Registro consolidado de operaciones UAS',
                        style: pw.TextStyle(color: lime, fontSize: 8)),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('XPERT COMMUNITY',
                      style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold)),
                  pw.Text('Documento generado digitalmente',
                      style:
                          pw.TextStyle(color: PdfColors.grey500, fontSize: 7)),
                ],
              ),
            ]),
          ),
          footer: (context) => pw.Container(
            padding: const pw.EdgeInsets.only(top: 8),
            decoration: pw.BoxDecoration(
                border: pw.Border(top: pw.BorderSide(color: line))),
            child: pw.Row(children: [
              pw.Expanded(
                child: pw.Text(
                    'Bitácora basada en los logs de vuelo sincronizados.',
                    style: pw.TextStyle(color: muted, fontSize: 7)),
              ),
              pw.Text('Página ${context.pageNumber} de ${context.pagesCount}',
                  style: pw.TextStyle(color: muted, fontSize: 7)),
            ]),
          ),
          build: (context) => [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 5,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(13),
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex('#F4F5F2'),
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('PILOTO / RESPONSABLE',
                            style: pw.TextStyle(
                                color: muted,
                                fontSize: 7,
                                fontWeight: pw.FontWeight.bold)),
                        pw.SizedBox(height: 5),
                        pw.Text(pilotName,
                            style: pw.TextStyle(
                                color: ink,
                                fontSize: 13,
                                fontWeight: pw.FontWeight.bold)),
                        if (user?.email != null) ...[
                          pw.SizedBox(height: 2),
                          pw.Text(user?.email ?? '',
                              style: pw.TextStyle(color: muted, fontSize: 8)),
                        ],
                      ],
                    ),
                  ),
                ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  flex: 3,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(13),
                    decoration: pw.BoxDecoration(
                      color: ink,
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('FECHA DE EMISIÓN',
                            style: pw.TextStyle(color: lime, fontSize: 7)),
                        pw.SizedBox(height: 5),
                        pw.Text(_dateTime(now),
                            style: pw.TextStyle(
                                color: PdfColors.white,
                                fontSize: 11,
                                fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 12),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(vertical: 12),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: line),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Row(children: [
                _pdfMetric('${_flights.length}', 'VUELOS', ink, lime),
                _pdfMetric('$_aircraft', 'AERONAVES', ink, lime),
                _pdfMetric(_hours.toStringAsFixed(1), 'HORAS', ink, lime),
                _pdfMetric(
                    _distance.toStringAsFixed(1), 'DISTANCIA KM', ink, lime),
              ]),
            ),
            pw.SizedBox(height: 18),
            pw.Text('REGISTRO CRONOLÓGICO DE OPERACIONES',
                style: pw.TextStyle(
                    color: ink, fontSize: 11, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            pw.TableHelper.fromTextArray(
              headers: const [
                '#',
                'Fecha y hora',
                'Aeronave',
                'Número de serie',
                'Duración',
                'Distancia',
                'Alt. máx.',
                'Estado'
              ],
              data: rows,
              headerDecoration: pw.BoxDecoration(color: ink),
              headerStyle: pw.TextStyle(
                  color: lime, fontSize: 7, fontWeight: pw.FontWeight.bold),
              cellStyle: pw.TextStyle(color: ink, fontSize: 7),
              headerAlignment: pw.Alignment.center,
              cellAlignment: pw.Alignment.center,
              headerHeight: 30,
              cellHeight: 30,
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
              border: pw.TableBorder(
                  horizontalInside: pw.BorderSide(color: line),
                  bottom: pw.BorderSide(color: line),
                  left: pw.BorderSide(color: line),
                  right: pw.BorderSide(color: line)),
              oddRowDecoration:
                  pw.BoxDecoration(color: PdfColor.fromHex('#F7F8F5')),
              columnWidths: const {
                0: pw.FixedColumnWidth(24),
                1: pw.FixedColumnWidth(90),
                2: pw.FlexColumnWidth(1.25),
                3: pw.FlexColumnWidth(1.1),
                4: pw.FixedColumnWidth(58),
                5: pw.FixedColumnWidth(60),
                6: pw.FixedColumnWidth(55),
                7: pw.FixedColumnWidth(58),
              },
            ),
            pw.SizedBox(height: 16),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#F4F5F2'),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Text(
                'Observación: los registros marcados como pendientes no incluyen métricas hasta completar la validación del archivo de vuelo.',
                style: pw.TextStyle(color: muted, fontSize: 7),
              ),
            ),
          ],
        ),
      );
      final fileName =
          'bitacora-profesional-${now.year}-${_two(now.month)}-${_two(now.day)}.pdf';
      final path = await FilePicker.saveFile(
        dialogTitle: 'Descargar bitácora profesional',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        mimeType: 'application/pdf',
        bytes: Uint8List.fromList(await document.save()),
      );
      if (path != null) {
        AppFeedback.success('Bitácora descargada correctamente.');
      }
    } catch (_) {
      AppFeedback.error('No fue posible descargar la bitácora.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  double get _hours =>
      _flights.fold<double>(0, (sum, item) => sum + item.durationSec) / 3600;
  double get _distance =>
      _flights.fold<double>(0, (sum, item) => sum + item.distanceM) / 1000;
  int get _aircraft => _flights
      .map((item) => item.serial.isNotEmpty ? item.serial : item.aircraft)
      .where((value) => value.isNotEmpty)
      .toSet()
      .length;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AirspaceTheme.canvas,
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _load,
            color: Colors.black,
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                  18, 12, 18, MediaQuery.paddingOf(context).bottom + 30),
              children: [
                Row(children: [
                  IconButton.filled(
                    onPressed: () => Navigator.pop(context),
                    style: IconButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black),
                    icon: const Icon(PhosphorIconsRegular.caretLeft, size: 18),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Bitácora profesional',
                            style: TextStyle(
                                fontSize: 23, fontWeight: FontWeight.w600)),
                        Text('Consolidado de todos tus vuelos',
                            style: TextStyle(
                                fontSize: 10, color: Color(0xFF777B76))),
                      ],
                    ),
                  ),
                  IconButton.filled(
                    tooltip: 'Descargar PDF',
                    onPressed:
                        _flights.isEmpty || _exporting ? null : _download,
                    style: IconButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor: AirspaceTheme.lime),
                    icon: _exporting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: AirspaceTheme.lime))
                        : const Icon(PhosphorIconsRegular.downloadSimple),
                  ),
                ]),
                const SizedBox(height: 18),
                _ProfessionalSummary(
                  flights: _flights.length,
                  aircraft: _aircraft,
                  hours: _hours,
                  distance: _distance,
                ),
                const SizedBox(height: 22),
                Row(children: [
                  const Expanded(
                    child: Text('Registro de operaciones',
                        style: TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w600)),
                  ),
                  Text('${_flights.length} vuelos',
                      style: const TextStyle(
                          fontSize: 10, color: Color(0xFF777B76))),
                ]),
                const SizedBox(height: 12),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(50),
                    child: Center(
                        child: CircularProgressIndicator(color: Colors.black)),
                  )
                else if (_error != null)
                  _LogbookMessage(message: _error!, onRetry: _load)
                else if (_flights.isEmpty)
                  const _LogbookMessage(
                      message: 'Aún no hay vuelos para tu bitácora.')
                else
                  ..._flights.asMap().entries.map((entry) =>
                      _FlightRecord(index: entry.key + 1, flight: entry.value)),
              ],
            ),
          ),
        ),
      );
}

class _ProfessionalSummary extends StatelessWidget {
  const _ProfessionalSummary({
    required this.flights,
    required this.aircraft,
    required this.hours,
    required this.distance,
  });
  final int flights;
  final int aircraft;
  final double hours;
  final double distance;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
        decoration: BoxDecoration(
          color: const Color(0xFF171817),
          borderRadius: BorderRadius.circular(27),
          border: Border.all(color: const Color(0xFF292B29)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(PhosphorIconsRegular.bookOpenText,
                color: AirspaceTheme.lime, size: 22),
            SizedBox(width: 9),
            Text('Resumen operacional',
                style: TextStyle(color: Colors.white, fontSize: 14)),
          ]),
          const SizedBox(height: 20),
          Row(children: [
            _SummaryValue('$flights', 'Vuelos'),
            _SummaryValue('$aircraft', 'UAS'),
            _SummaryValue(hours.toStringAsFixed(1), 'Horas'),
            _SummaryValue(distance.toStringAsFixed(1), 'km'),
          ]),
        ]),
      );
}

class _SummaryValue extends StatelessWidget {
  const _SummaryValue(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(value,
              style: const TextStyle(
                  color: AirspaceTheme.lime,
                  fontSize: 20,
                  fontWeight: FontWeight.w700)),
          Text(label,
              style: const TextStyle(color: Colors.white54, fontSize: 9)),
        ]),
      );
}

class _FlightRecord extends StatelessWidget {
  const _FlightRecord({required this.index, required this.flight});
  final int index;
  final _LogbookFlight flight;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: AirspaceTheme.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                  color: Colors.black, shape: BoxShape.circle),
              child: Text('$index',
                  style: const TextStyle(
                      color: AirspaceTheme.lime,
                      fontSize: 10,
                      fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(flight.aircraft,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700)),
                  Text(_dateTime(flight.date),
                      style: const TextStyle(
                          fontSize: 9, color: Color(0xFF777B76))),
                ],
              ),
            ),
            Icon(
              flight.verified
                  ? PhosphorIconsFill.sealCheck
                  : PhosphorIconsRegular.clockCountdown,
              color: flight.verified
                  ? const Color(0xFF35C99B)
                  : const Color(0xFF929292),
              size: 18,
            ),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 7, runSpacing: 7, children: [
            _DataChip(
                PhosphorIconsRegular.timer, _duration(flight.durationSec)),
            _DataChip(PhosphorIconsRegular.path,
                '${flight.distanceM.toStringAsFixed(0)} m'),
            _DataChip(PhosphorIconsRegular.arrowUp,
                '${flight.maxAltitudeM.toStringAsFixed(0)} m'),
            if (flight.serial.isNotEmpty)
              _DataChip(PhosphorIconsRegular.barcode, flight.serial),
          ]),
        ]),
      );
}

class _DataChip extends StatelessWidget {
  const _DataChip(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
            color: const Color(0xFFF2F3F0),
            borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: Colors.black),
          const SizedBox(width: 4),
          Text(label,
              style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w600)),
        ]),
      );
}

class _LogbookMessage extends StatelessWidget {
  const _LogbookMessage({required this.message, this.onRetry});
  final String message;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(children: [
          const Icon(PhosphorIconsRegular.bookOpenText, size: 32),
          const SizedBox(height: 9),
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Reintentar')),
        ]),
      );
}

class _LogbookFlight {
  const _LogbookFlight({
    required this.name,
    required this.aircraft,
    required this.serial,
    required this.date,
    required this.durationSec,
    required this.distanceM,
    required this.maxAltitudeM,
    required this.verified,
  });
  final String name;
  final String aircraft;
  final String serial;
  final DateTime date;
  final double durationSec;
  final double distanceM;
  final double maxAltitudeM;
  final bool verified;

  factory _LogbookFlight.fromJson(Map<String, dynamic> json) {
    final isCloud = json['source'] == 'dji_cloud';
    final parsed =
        json['metadataSource'] == 'flight_log' && json['metadataValid'] == true;
    final verified = !isCloud || parsed;
    double safeNumber(String key, double max) {
      if (!verified) return 0;
      final value = (json[key] as num?)?.toDouble() ?? 0;
      return value.isFinite && value >= 0 && value <= max ? value : 0;
    }

    DateTime? parse(Object? value) => DateTime.tryParse('${value ?? ''}');
    return _LogbookFlight(
      name: '${json['name'] ?? 'Log de vuelo'}',
      aircraft: '${json['aircraftModel'] ?? 'DJI sin identificar'}'.trim(),
      serial: '${json['aircraftSerial'] ?? ''}'.trim(),
      date: parse(json['flownAt']) ??
          parse(json['addedAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      durationSec: safeNumber('durationSec', 86400),
      distanceM: safeNumber('distanceM', 2000000),
      maxAltitudeM: safeNumber('maxAltitudeM', 20000),
      verified: verified,
    );
  }
}

pw.Widget _pdfMetric(
        String value, String label, PdfColor ink, PdfColor accent) =>
    pw.Expanded(
      child: pw.Column(children: [
        pw.Text(value,
            style: pw.TextStyle(
                color: ink, fontSize: 16, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 2),
        pw.Text(label,
            style: pw.TextStyle(
                color: accent, fontSize: 7, fontWeight: pw.FontWeight.bold)),
      ]),
    );

String _two(int value) => value.toString().padLeft(2, '0');

String _dateTime(DateTime value) =>
    '${_two(value.day)}/${_two(value.month)}/${value.year} · ${_two(value.hour)}:${_two(value.minute)}';

String _duration(double seconds) {
  final total = seconds.round();
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final remaining = total % 60;
  return hours > 0
      ? '${hours}h ${_two(minutes)}m'
      : '${minutes}m ${_two(remaining)}s';
}
