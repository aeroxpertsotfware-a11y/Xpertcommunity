import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'app_session.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:solar_icons_flutter/solar_icons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'airspace_theme.dart';

const _logsApi = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://xpertcommunity-production.up.railway.app',
);

class FlightLogsPage extends StatefulWidget {
  const FlightLogsPage({super.key});

  @override
  State<FlightLogsPage> createState() => _FlightLogsPageState();
}

class _FlightLogsPageState extends State<FlightLogsPage> {
  bool _loading = true;
  int _flights = 0;
  int _logs = 0;
  double _hours = 0;
  double _maxAltitude = 0;
  Uint8List? _avatar;
  List<_LogEntry> _entries = const [];
  bool _djiConnected = false;
  bool _syncing = false;
  String _djiAccount = '';
  String _djiError = '';
  String _djiSyncStage = '';
  int _selectedLogIndex = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final user = AppSession.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    final flightsKey = 'xpert_flights_${user.uid}';
    final statusKey = 'xpert_dji_status_${user.uid}';
    try {
      final cached = preferences.getString(flightsKey);
      if (cached != null) {
        _applyFlightsPayload(
            (jsonDecode(cached) as Map).cast<String, dynamic>());
      }
      final cachedStatus = preferences.getString(statusKey);
      if (cachedStatus != null) {
        _applyDjiStatus(
            (jsonDecode(cachedStatus) as Map).cast<String, dynamic>());
      }
    } catch (_) {
      // La siguiente respuesta válida reemplazará una caché dañada.
    }
    try {
      final token = await user.getIdToken();
      final headers = {
        if (token != null) 'Authorization': 'Bearer $token',
      };
      try {
        final statusResponse = await http
            .get(
              Uri.parse('$_logsApi/api/dji-logs/status'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 10));
        if (statusResponse.statusCode == 200) {
          final djiStatus = jsonDecode(utf8.decode(statusResponse.bodyBytes))
              as Map<String, dynamic>;
          await preferences.setString(statusKey, jsonEncode(djiStatus));
          if (mounted) {
            setState(() {
              _djiConnected = djiStatus['connected'] == true;
              _syncing = djiStatus['syncing'] == true;
              _djiAccount = '${djiStatus['account'] ?? ''}';
              _djiError = '${djiStatus['error'] ?? ''}';
              _djiSyncStage = '${djiStatus['stage'] ?? ''}';
              _loading = false;
            });
          }
        }
      } catch (_) {
        if (mounted) setState(() => _loading = false);
      }
      final flightsResponse = await http
          .get(
            Uri.parse('$_logsApi/api/dji-logs/flights'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 30));
      if (flightsResponse.statusCode != 200) {
        throw Exception(_message(flightsResponse));
      }
      final flightsPayload = jsonDecode(utf8.decode(flightsResponse.bodyBytes))
          as Map<String, dynamic>;
      await preferences.setString(flightsKey, jsonEncode(flightsPayload));
      final hangar = <String, dynamic>{
        'logs': flightsPayload['flights'] as List? ?? const [],
      };
      final entries = <_LogEntry>[];
      var flights = 0;
      var hours = 0.0;
      var maxAltitude = 0.0;
      final aircraftNames = <String, String>{};
      for (final rawLog in hangar['logs'] as List? ?? const []) {
        final log = (rawLog as Map).cast<String, dynamic>();
        final isDjiCloud = log['source'] == 'dji_cloud';
        final logParsed = log['metadataSource'] == 'flight_log' &&
            log['metadataValid'] == true;
        final trustMetadata = !isDjiCloud || logParsed;
        final rawDuration =
            trustMetadata ? (log['durationSec'] as num?)?.toDouble() ?? 0 : 0.0;
        final duration =
            rawDuration.isFinite && rawDuration >= 0 && rawDuration <= 24 * 3600
                ? rawDuration
                : 0.0;
        final rawAltitude = trustMetadata
            ? (log['maxAltitudeM'] as num?)?.toDouble() ?? 0
            : 0.0;
        final altitude =
            rawAltitude.isFinite && rawAltitude >= -1000 && rawAltitude <= 20000
                ? rawAltitude
                : 0.0;
        final route = trustMetadata
            ? (log['route'] as List? ?? const [])
                .map((point) => (point as Map).cast<String, dynamic>())
                .where((point) =>
                    point['lat'] is num &&
                    point['lon'] is num &&
                    (point['lat'] as num).toDouble().abs() <= 90 &&
                    (point['lon'] as num).toDouble().abs() <= 180)
                .map((point) => LatLng((point['lat'] as num).toDouble(),
                    (point['lon'] as num).toDouble()))
                .toList()
            : <LatLng>[];
        hours += duration / 3600;
        maxAltitude = math.max(maxAltitude, altitude);
        final rawDistance =
            trustMetadata ? (log['distanceM'] as num?)?.toDouble() ?? 0 : 0.0;
        final distance =
            rawDistance.isFinite && rawDistance >= 0 && rawDistance <= 2000000
                ? rawDistance
                : 0.0;
        final aircraft = _safeDjiText(log['aircraftModel']) ??
            _safeDjiText(aircraftNames['${log['aircraftId'] ?? ''}']) ??
            (isDjiCloud ? 'DJI sin identificar' : 'UAS');
        entries.add(_LogEntry(
          name: '${log['name'] ?? 'Log de vuelo'}',
          drone: aircraft,
          serial: _safeDjiText(log['aircraftSerial'], serial: true) ?? '',
          date: _flightDate(log['flownAt'], log['addedAt'], log['name']),
          durationSec: duration,
          distanceM: distance,
          maxAltitudeM: altitude,
          metadataVerified: trustMetadata,
          metadataMessage: '${log['decodeError'] ?? ''}',
          route: route,
        ));
      }
      entries.sort((a, b) => b.date.compareTo(a.date));
      flights = entries.length;
      if (!mounted) return;
      setState(() {
        _flights = flights;
        _hours = hours;
        _logs = entries.length;
        _maxAltitude = maxAltitude;
        _entries = entries;
        if (_selectedLogIndex >= entries.length) _selectedLogIndex = 0;
        _loading = false;
      });
      _loadAvatar(user);
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyDjiStatus(Map<String, dynamic> status) {
    if (!mounted) return;
    setState(() {
      _djiConnected = status['connected'] == true;
      _syncing = status['syncing'] == true;
      _djiAccount = '${status['account'] ?? ''}';
      _djiError = '${status['error'] ?? ''}';
      _djiSyncStage = '${status['stage'] ?? ''}';
      _loading = false;
    });
  }

  void _applyFlightsPayload(Map<String, dynamic> flightsPayload) {
    final entries = <_LogEntry>[];
    var hours = 0.0;
    var maxAltitude = 0.0;
    final logs = flightsPayload['flights'] as List? ?? const [];
    for (final rawLog in logs) {
      final log = (rawLog as Map).cast<String, dynamic>();
      final isDjiCloud = log['source'] == 'dji_cloud';
      final parsed =
          log['metadataSource'] == 'flight_log' && log['metadataValid'] == true;
      final trustMetadata = !isDjiCloud || parsed;
      final rawDuration =
          trustMetadata ? (log['durationSec'] as num?)?.toDouble() ?? 0 : 0.0;
      final duration =
          rawDuration.isFinite && rawDuration >= 0 && rawDuration <= 86400
              ? rawDuration
              : 0.0;
      final rawAltitude =
          trustMetadata ? (log['maxAltitudeM'] as num?)?.toDouble() ?? 0 : 0.0;
      final altitude =
          rawAltitude.isFinite && rawAltitude >= -1000 && rawAltitude <= 20000
              ? rawAltitude
              : 0.0;
      final route = trustMetadata
          ? (log['route'] as List? ?? const [])
              .map((point) => (point as Map).cast<String, dynamic>())
              .where((point) =>
                  point['lat'] is num &&
                  point['lon'] is num &&
                  (point['lat'] as num).toDouble().abs() <= 90 &&
                  (point['lon'] as num).toDouble().abs() <= 180)
              .map((point) => LatLng((point['lat'] as num).toDouble(),
                  (point['lon'] as num).toDouble()))
              .toList()
          : <LatLng>[];
      final rawDistance =
          trustMetadata ? (log['distanceM'] as num?)?.toDouble() ?? 0 : 0.0;
      final distance =
          rawDistance.isFinite && rawDistance >= 0 && rawDistance <= 2000000
              ? rawDistance
              : 0.0;
      hours += duration / 3600;
      maxAltitude = math.max(maxAltitude, altitude);
      entries.add(_LogEntry(
        name: '${log['name'] ?? 'Log de vuelo'}',
        drone: _safeDjiText(log['aircraftModel']) ??
            (isDjiCloud ? 'DJI sin identificar' : 'UAS'),
        serial: _safeDjiText(log['aircraftSerial'], serial: true) ?? '',
        date: _flightDate(log['flownAt'], log['addedAt'], log['name']),
        durationSec: duration,
        distanceM: distance,
        maxAltitudeM: altitude,
        metadataVerified: trustMetadata,
        metadataMessage: '${log['decodeError'] ?? ''}',
        route: route,
      ));
    }
    entries.sort((a, b) => b.date.compareTo(a.date));
    if (!mounted) return;
    setState(() {
      _flights = entries.length;
      _hours = hours;
      _logs = entries.length;
      _maxAltitude = maxAltitude;
      _entries = entries;
      if (_selectedLogIndex >= entries.length) _selectedLogIndex = 0;
      _loading = false;
    });
  }

  Future<void> _loadAvatar(AppSessionUser user) async {
    try {
      final profile = await http
          .get(Uri.parse('$_logsApi/api/profiles/${user.uid}'))
          .timeout(const Duration(seconds: 8));
      if (profile.statusCode != 200) return;
      final data =
          jsonDecode(utf8.decode(profile.bodyBytes)) as Map<String, dynamic>;
      if ((data['images'] as Map?)?['avatar'] == null) return;
      final image = await http
          .get(Uri.parse('$_logsApi/api/profiles/${user.uid}/images/avatar'))
          .timeout(const Duration(seconds: 8));
      if (image.statusCode == 200 && mounted) {
        setState(() => _avatar = image.bodyBytes);
      }
    } catch (_) {
      // El avatar es opcional y no debe bloquear el registro de vuelos.
    }
  }

  Future<Map<String, String>> _authHeaders() async {
    final token = await AppSession.instance.currentUser?.getIdToken();
    return {
      if (token != null) 'Authorization': 'Bearer $token',
      'Content-Type': 'application/json'
    };
  }

  Future<void> _logout() async {
    await AppSession.instance.signOut();
  }

  String _message(http.Response response) {
    try {
      return '${(jsonDecode(utf8.decode(response.bodyBytes)) as Map)['message'] ?? 'No fue posible completar la solicitud'}';
    } catch (_) {
      return 'No fue posible completar la solicitud';
    }
  }

  Future<void> _syncDji() async {
    if (!_djiConnected) return _showDjiConnection();
    setState(() => _syncing = true);
    try {
      final response = await http
          .post(Uri.parse('$_logsApi/api/dji-logs/sync'),
              headers: await _authHeaders())
          .timeout(const Duration(minutes: 5));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(_message(response));
      }
      final payload =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode == 202 && payload['started'] == true) {
        _watchDjiSync();
        return;
      }
      await _load();
      if (mounted) {
        final failed = (payload['failed'] as num?)?.toInt() ?? 0;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(failed > 0
                ? '${payload['message'] ?? '$failed logs pendientes de descarga'}'
                : '${payload['detected'] ?? 0} vuelos DJI sincronizados')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', ''))));
      }
      await _load();
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _watchDjiSync() async {
    for (var attempt = 0; attempt < 150 && mounted; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      await _load();
      if (!_syncing) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Sincronización DJI finalizada')));
        }
        return;
      }
    }
  }

  Future<void> _disconnectDji({bool reconnect = false}) async {
    try {
      final response = await http.post(
        Uri.parse('$_logsApi/api/dji-logs/disconnect'),
        headers: await _authHeaders(),
      );
      if (response.statusCode != 204) throw Exception(_message(response));
      await _load();
      if (reconnect && mounted) await _showDjiConnection();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  Future<void> _stopDjiSync() async {
    try {
      final response = await http
          .post(
            Uri.parse('$_logsApi/api/dji-logs/sync/stop'),
            headers: await _authHeaders(),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 204) throw Exception(_message(response));
      if (mounted) setState(() => _syncing = false);
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  Future<void> _showDjiConnection() async {
    final account = TextEditingController();
    final password = TextEditingController();
    final code = TextEditingController();
    Uint8List? captcha;
    var busy = true;
    var captchaRequested = false;
    if (!mounted) return;
    await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(builder: (context, update) {
              Future<void> refreshCaptcha() async {
                captchaRequested = true;
                update(() => busy = true);
                captcha = null;
                try {
                  final response = await http
                      .get(Uri.parse('$_logsApi/api/dji-logs/captcha'),
                          headers: await _authHeaders())
                      .timeout(const Duration(seconds: 15));
                  if (response.statusCode == 200) {
                    final data = jsonDecode(utf8.decode(response.bodyBytes))
                        as Map<String, dynamic>;
                    captcha =
                        base64Decode('${data['imageDataUrl']}'.split(',').last);
                  }
                } catch (_) {
                  captcha = null;
                } finally {
                  if (dialogContext.mounted) update(() => busy = false);
                }
              }

              if (!captchaRequested) Future.microtask(refreshCaptcha);
              return AlertDialog(
                backgroundColor: Colors.white,
                surfaceTintColor: Colors.white,
                insetPadding: const EdgeInsets.symmetric(horizontal: 20),
                titlePadding: const EdgeInsets.fromLTRB(22, 20, 14, 0),
                contentPadding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
                actionsPadding: const EdgeInsets.fromLTRB(22, 4, 22, 20),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28)),
                title: Row(children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: AirspaceTheme.lime,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: const SolarDuotoneIcon(SolarIconsBoldDuotone.plane,
                        size: 23,
                        color: Colors.black,
                        secondaryColor: Color(0xFF638300)),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Conectar DJI',
                            style: TextStyle(
                                fontSize: 19, fontWeight: FontWeight.w800)),
                        SizedBox(height: 2),
                        Text('Importa tus vuelos de forma segura',
                            style: TextStyle(
                                color: Color(0xFF858884), fontSize: 10)),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: busy ? null : () => Navigator.pop(dialogContext),
                    icon: const SolarDuotoneIcon(SolarIconsBoldDuotone.close,
                        size: 19),
                    style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFF2F3F0)),
                  ),
                ]),
                content: SizedBox(
                    width: 360,
                    child: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      TextField(
                          controller: account,
                          keyboardType: TextInputType.emailAddress,
                          decoration: _djiInputDecoration(
                              'Correo de tu cuenta DJI',
                              SolarIconsBoldDuotone.letter)),
                      const SizedBox(height: 12),
                      TextField(
                          controller: password,
                          obscureText: true,
                          decoration: _djiInputDecoration(
                              'Contraseña', SolarIconsBoldDuotone.lockKeyhole)),
                      const SizedBox(height: 16),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Código de seguridad',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(height: 7),
                      if (busy)
                        Container(
                          height: 76,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF4F5F2),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Center(
                            child: SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2.4, color: Colors.black),
                            ),
                          ),
                        )
                      else if (captcha != null)
                        GestureDetector(
                            onTap: refreshCaptcha,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: AirspaceTheme.limeSoft,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                    color: AirspaceTheme.lime, width: 1.2),
                              ),
                              child: Row(children: [
                                Expanded(
                                  child: Container(
                                    height: 62,
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Image.memory(captcha!,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) =>
                                            const Center(
                                              child: Text(
                                                  'No se pudo mostrar el código',
                                                  style:
                                                      TextStyle(fontSize: 10)),
                                            )),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                const Column(children: [
                                  SolarDuotoneIcon(
                                      SolarIconsBoldDuotone.refresh,
                                      size: 20),
                                  SizedBox(height: 3),
                                  Text('Cambiar',
                                      style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700)),
                                ]),
                              ]),
                            ))
                      else
                        InkWell(
                          onTap: refreshCaptcha,
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            width: double.infinity,
                            height: 76,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF2F0),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SolarDuotoneIcon(
                                    SolarIconsBoldDuotone.dangerCircle,
                                    size: 18),
                                SizedBox(width: 7),
                                Text('Toca para cargar un código nuevo',
                                    style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      TextField(
                          controller: code,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 4,
                          decoration: _djiInputDecoration(
                                  'Escribe los 4 caracteres',
                                  SolarIconsBoldDuotone.shieldCheck)
                              .copyWith(counterText: '')),
                      const SizedBox(height: 5),
                      const Row(children: [
                        SolarDuotoneIcon(SolarIconsBoldDuotone.lock,
                            size: 12, color: Color(0xFF858884)),
                        SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Tus credenciales se envían cifradas y no se guardan.',
                            style: TextStyle(
                                fontSize: 9, color: Color(0xFF858884)),
                          ),
                        ),
                      ]),
                    ]))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF656864),
                          minimumSize: const Size(88, 50)),
                      child: const Text('Cancelar',
                          style: TextStyle(fontWeight: FontWeight.w700))),
                  FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AirspaceTheme.lime,
                        foregroundColor: Colors.black,
                        disabledBackgroundColor: const Color(0xFFE5E7E2),
                        minimumSize: const Size(180, 50),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: busy
                          ? null
                          : () async {
                              update(() => busy = true);
                              final response = await http.post(
                                  Uri.parse('$_logsApi/api/dji-logs/connect'),
                                  headers: await _authHeaders(),
                                  body: jsonEncode({
                                    'account': account.text,
                                    'password': password.text,
                                    'code': code.text
                                  }));
                              if (response.statusCode >= 200 &&
                                  response.statusCode < 300) {
                                if (dialogContext.mounted) {
                                  Navigator.pop(dialogContext);
                                }
                                await _load();
                                await _syncDji();
                              } else {
                                update(() => busy = false);
                                if (mounted) {
                                  ScaffoldMessenger.of(this.context)
                                      .showSnackBar(SnackBar(
                                          content: Text(_message(response))));
                                }
                              }
                            },
                      icon: const SolarDuotoneIcon(
                          SolarIconsBoldDuotone.linkRound,
                          size: 18),
                      label: const Text('Conectar cuenta',
                          style: TextStyle(fontWeight: FontWeight.w800))),
                ],
              );
            }));
  }

  InputDecoration _djiInputDecoration(
          String label, SolarDuotoneIconData icon) =>
      InputDecoration(
        hintText: label,
        hintStyle: const TextStyle(color: Color(0xFF91948F), fontSize: 12),
        prefixIcon: SolarDuotoneIcon(icon,
            size: 19,
            color: Colors.black,
            secondaryColor: const Color(0xFF638300)),
        filled: true,
        fillColor: const Color(0xFFF4F5F2),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 15, vertical: 16),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFE5E7E2)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AirspaceTheme.lime, width: 2),
        ),
      );

  Future<void> _showFlightSelector() async {
    if (_entries.isEmpty || !mounted) return;
    final search = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) {
          final query = search.text.trim().toLowerCase();
          final matches = _entries.asMap().entries.where((item) {
            if (query.isEmpty) return true;
            return '${item.value.name} ${item.value.drone} ${item.value.serial}'
                .toLowerCase()
                .contains(query);
          }).toList();
          return DraggableScrollableSheet(
            initialChildSize: .78,
            minChildSize: .5,
            maxChildSize: .94,
            expand: false,
            builder: (_, controller) => Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Column(children: [
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD7D9D5),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 17),
                Row(children: [
                  const Expanded(
                    child: Text('Seleccionar vuelo',
                        style: TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w800)),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AirspaceTheme.limeSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text('${_entries.length} registros',
                        style: const TextStyle(
                            fontSize: 10, fontWeight: FontWeight.w700)),
                  ),
                ]),
                const SizedBox(height: 14),
                TextField(
                  controller: search,
                  onChanged: (_) => update(() {}),
                  decoration: _djiInputDecoration(
                      'Buscar por archivo, equipo o serial',
                      SolarIconsBoldDuotone.magnifer),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: matches.isEmpty
                      ? const Center(child: Text('No hay vuelos coincidentes'))
                      : ListView.separated(
                          controller: controller,
                          itemCount: matches.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, position) {
                            final item = matches[position];
                            final selected = item.key == _selectedLogIndex;
                            return ListTile(
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 5),
                              leading: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AirspaceTheme.lime
                                      : const Color(0xFFF2F3F0),
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: SolarDuotoneIcon(selected
                                    ? SolarIconsBoldDuotone.checkCircle
                                    : SolarIconsBoldDuotone.plane),
                              ),
                              title: Text(item.value.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700)),
                              subtitle: Text(
                                  '${item.value.drone} · ${_date(item.value.date)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 9)),
                              trailing: const SolarDuotoneIcon(
                                  SolarIconsBoldDuotone.arrowRight,
                                  size: 16),
                              onTap: () {
                                setState(() => _selectedLogIndex = item.key);
                                Navigator.pop(sheetContext);
                              },
                            );
                          },
                        ),
                ),
              ]),
            ),
          );
        },
      ),
    );
    search.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF2F2F1),
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: _load,
            color: Colors.black,
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 40),
              children: [
                _Header(avatar: _avatar, onLogout: _logout),
                const SizedBox(height: 18),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 80),
                    child: Center(
                        child: CircularProgressIndicator(color: Colors.black)),
                  )
                else ...[
                  _DjiSyncCard(
                      connected: _djiConnected,
                      syncing: _syncing,
                      account: _djiAccount,
                      error: _djiError,
                      stage: _djiSyncStage,
                      onTap: _syncDji,
                      onStop: _stopDjiSync,
                      onChangeAccount: () => _disconnectDji(reconnect: true),
                      onDisconnect: _disconnectDji),
                  const SizedBox(height: 14),
                  _MetricsCard(
                    flights: _flights,
                    hours: _hours,
                    altitude: _maxAltitude,
                    logs: _logs,
                  ),
                  const SizedBox(height: 24),
                  Row(children: [
                    const Expanded(
                      child: Text('Registro de vuelos',
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -.7)),
                    ),
                    _HeaderIcon(
                        icon: SolarIconsBoldDuotone.filter,
                        onTap: _showFlightSelector),
                    const SizedBox(width: 8),
                    _HeaderIcon(
                        icon: SolarIconsBoldDuotone.magnifer,
                        onTap: _showFlightSelector),
                  ]),
                  const SizedBox(height: 13),
                  if (_entries.isEmpty)
                    const _FlightLogCard(
                      title: 'Vuelo de ejemplo',
                      subtitle: 'Agrega un log desde tu UAS',
                      demo: true,
                      seed: 2,
                    )
                  else
                    Builder(builder: (context) {
                      final item = _entries[_selectedLogIndex];
                      return Column(children: [
                        Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: _showFlightSelector,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 15, vertical: 13),
                              decoration: BoxDecoration(
                                border:
                                    Border.all(color: const Color(0xFFE5E7E4)),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Row(children: [
                                const SolarDuotoneIcon(
                                    SolarIconsBoldDuotone.mapPoint,
                                    size: 19,
                                    color: Color(0xFF608514)),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700)),
                                ),
                                Text(
                                    '${_selectedLogIndex + 1}/${_entries.length}',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF777B76))),
                                const SizedBox(width: 7),
                                const SolarDuotoneIcon(
                                    SolarIconsBoldDuotone.altArrowDown,
                                    size: 16),
                              ]),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _FlightLogCard(
                          title: item.name,
                          subtitle:
                              '${item.drone} · ${_date(item.date)}${item.durationSec > 0 ? ' · ${_duration(item.durationSec)}' : ''}',
                          serial: item.serial,
                          distanceM: item.distanceM,
                          maxAltitudeM: item.maxAltitudeM,
                          metadataVerified: item.metadataVerified,
                          metadataMessage: item.metadataMessage,
                          route: item.route,
                          seed: _selectedLogIndex,
                        ),
                      ]);
                    }),
                ],
              ],
            ),
          ),
        ),
      );

  String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  String _duration(double seconds) =>
      '${seconds ~/ 60} min ${seconds.round() % 60} s';

  String? _safeDjiText(dynamic value, {bool serial = false}) {
    final text = '${value ?? ''}'.trim();
    if (text.isEmpty || text.contains('�') || text.contains('\u0000')) {
      return null;
    }
    final valid = serial
        ? RegExp(r'^[A-Za-z0-9._-]{4,48}$').hasMatch(text)
        : RegExp(r'^[A-Za-z0-9ÁÉÍÓÚÜÑáéíóúüñ ._+()/-]{2,80}$').hasMatch(text);
    return valid ? text : null;
  }

  DateTime _flightDate(dynamic value, dynamic fallback, dynamic filename) {
    for (final candidate in [value]) {
      if (candidate == null) continue;
      final raw = '$candidate';
      final numeric = num.tryParse(raw);
      if (numeric != null && numeric > 0) {
        final milliseconds = numeric > 1000000000000
            ? numeric.round()
            : (numeric * 1000).round();
        return DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true)
            .toLocal();
      }
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed.toLocal();
    }
    final match =
        RegExp(r'(20\d{2})-(\d{2})-(\d{2})[_ ]\[?(\d{2})-(\d{2})-(\d{2})')
            .firstMatch('${filename ?? ''}');
    if (match != null) {
      return DateTime(
        int.parse(match.group(1)!),
        int.parse(match.group(2)!),
        int.parse(match.group(3)!),
        int.parse(match.group(4)!),
        int.parse(match.group(5)!),
        int.parse(match.group(6)!),
      );
    }
    final fallbackDate = DateTime.tryParse('${fallback ?? ''}');
    if (fallbackDate != null) return fallbackDate.toLocal();
    return DateTime.now();
  }
}

class _DjiSyncCard extends StatelessWidget {
  const _DjiSyncCard(
      {required this.connected,
      required this.syncing,
      required this.account,
      required this.error,
      required this.stage,
      required this.onTap,
      required this.onStop,
      required this.onChangeAccount,
      required this.onDisconnect});
  final bool connected;
  final bool syncing;
  final String account;
  final String error;
  final String stage;
  final VoidCallback onTap;
  final VoidCallback onStop;
  final VoidCallback onChangeAccount;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: syncing ? null : onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Row(children: [
              Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                      color: AirspaceTheme.lime,
                      borderRadius: BorderRadius.circular(14)),
                  child: SolarDuotoneIcon(
                      connected
                          ? SolarIconsBoldDuotone.checkCircle
                          : SolarIconsBoldDuotone.upload,
                      size: 22,
                      color: Colors.black,
                      secondaryColor: const Color(0xFF638300))),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(connected ? 'DJI conectado' : 'Importar desde DJI',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(
                        connected
                            ? (syncing && stage.isNotEmpty
                                ? stage
                                : error.isNotEmpty
                                    ? error
                                    : account.isEmpty
                                        ? 'Sincronización disponible'
                                        : account)
                            : 'Conecta DJI Fly, GO 4 o Pilot 2',
                        style: const TextStyle(
                            fontSize: 10, color: Color(0xFF858884))),
                  ])),
              if (syncing)
                const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.black))
              else if (!connected)
                const SolarDuotoneIcon(SolarIconsBoldDuotone.arrowRight,
                    size: 19),
              if (connected)
                PopupMenuButton<String>(
                  tooltip: 'Opciones de cuenta DJI',
                  color: Colors.white,
                  surfaceTintColor: Colors.white,
                  icon: const SolarDuotoneIcon(SolarIconsBoldDuotone.menuDots,
                      size: 21),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  onSelected: (value) {
                    if (value == 'sync') onTap();
                    if (value == 'stop') onStop();
                    if (value == 'change') onChangeAccount();
                    if (value == 'disconnect') onDisconnect();
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: syncing ? 'stop' : 'sync',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: SolarDuotoneIcon(syncing
                            ? SolarIconsBoldDuotone.stopCircle
                            : SolarIconsBoldDuotone.refresh),
                        title: Text(syncing
                            ? 'Detener sincronización'
                            : 'Sincronizar ahora'),
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'change',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: SolarDuotoneIcon(SolarIconsBoldDuotone.userId),
                        title: Text('Cambiar cuenta'),
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'disconnect',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: SolarDuotoneIcon(SolarIconsBoldDuotone.logout),
                        title: Text('Desconectar'),
                      ),
                    ),
                  ],
                ),
            ]),
          ),
        ),
      );
}

class _Header extends StatelessWidget {
  const _Header({required this.avatar, required this.onLogout});
  final Uint8List? avatar;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) => Row(children: [
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: const Row(children: [
            SolarDuotoneIcon(SolarIconsBoldDuotone.altArrowLeft, size: 17),
            SizedBox(width: 7),
            Text('Logbook',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w600)),
            SizedBox(width: 7),
            SolarDuotoneIcon(SolarIconsBoldDuotone.altArrowDown, size: 13),
          ]),
        ),
        const Spacer(),
        _HeaderIcon(icon: SolarIconsBoldDuotone.bellBing, onTap: () {}),
        const SizedBox(width: 9),
        Tooltip(
          message: 'Cerrar sesión',
          child:
              _HeaderIcon(icon: SolarIconsBoldDuotone.logout, onTap: onLogout),
        ),
        const SizedBox(width: 9),
        CircleAvatar(
          radius: 22,
          backgroundColor: Colors.black,
          backgroundImage: avatar == null ? null : MemoryImage(avatar!),
          child: avatar == null
              ? const SolarDuotoneIcon(SolarIconsBoldDuotone.userRounded,
                  color: AirspaceTheme.lime)
              : null,
        ),
      ]);
}

class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon({required this.icon, required this.onTap});
  final SolarDuotoneIconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
              width: 43,
              height: 43,
              child: SolarDuotoneIcon(icon,
                  size: 19,
                  color: AirspaceTheme.lime,
                  secondaryColor: const Color(0xFF638300))),
        ),
      );
}

class _MetricsCard extends StatelessWidget {
  const _MetricsCard({
    required this.flights,
    required this.hours,
    required this.altitude,
    required this.logs,
  });
  final int flights;
  final double hours;
  final double altitude;
  final int logs;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(23),
        ),
        child: Column(children: [
          _MetricBar(value: '$flights', label: 'Vuelos totales', width: 1),
          _MetricBar(
              value: '${hours.toStringAsFixed(hours < 10 ? 1 : 0)}h',
              label: 'Tiempo de vuelo',
              width: .91),
          _MetricBar(
              value: '${altitude.toStringAsFixed(0)}m',
              label: 'Altitud máxima',
              width: .67),
          _MetricBar(value: '$logs', label: 'Logs cargados', width: .52),
        ]),
      );
}

class _MetricBar extends StatelessWidget {
  const _MetricBar(
      {required this.value, required this.label, required this.width});
  final String value;
  final String label;
  final double width;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: width,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              decoration: BoxDecoration(
                color: AirspaceTheme.lime,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Row(children: [
                Text(value,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 8)),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _FlightLogCard extends StatelessWidget {
  const _FlightLogCard({
    required this.title,
    required this.subtitle,
    required this.seed,
    this.serial = '',
    this.distanceM = 0,
    this.maxAltitudeM = 0,
    this.metadataVerified = true,
    this.metadataMessage = '',
    this.route = const [],
    this.demo = false,
  });
  final String title;
  final String subtitle;
  final int seed;
  final String serial;
  final double distanceM;
  final double maxAltitudeM;
  final bool metadataVerified;
  final String metadataMessage;
  final List<LatLng> route;
  final bool demo;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 130,
            width: double.infinity,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(children: [
                Positioned.fill(
                    child: demo
                        ? CustomPaint(painter: _RoutePainter(seed))
                        : route.isNotEmpty
                            ? GoogleMap(
                                initialCameraPosition: CameraPosition(
                                  target: route[route.length ~/ 2],
                                  zoom: 14,
                                ),
                                liteModeEnabled: true,
                                mapToolbarEnabled: false,
                                zoomControlsEnabled: false,
                                compassEnabled: false,
                                myLocationButtonEnabled: false,
                                rotateGesturesEnabled: false,
                                scrollGesturesEnabled: false,
                                tiltGesturesEnabled: false,
                                zoomGesturesEnabled: false,
                                polylines: {
                                  Polyline(
                                    polylineId: PolylineId('flight-$seed'),
                                    points: route,
                                    color: const Color(0xFF6A8F22),
                                    width: 4,
                                  ),
                                },
                                markers: {
                                  Marker(
                                      markerId: MarkerId('start-$seed'),
                                      position: route.first,
                                      infoWindow:
                                          const InfoWindow(title: 'Inicio')),
                                  Marker(
                                      markerId: MarkerId('end-$seed'),
                                      position: route.last,
                                      infoWindow:
                                          const InfoWindow(title: 'Fin')),
                                },
                              )
                            : Container(
                                color: const Color(0xFFE7E8E5),
                                alignment: Alignment.center,
                                child: const Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SolarDuotoneIcon(SolarIconsBoldDuotone.map,
                                        size: 25, color: Color(0xFF858884)),
                                    SizedBox(height: 6),
                                    Text('Ruta GPS no disponible',
                                        style: TextStyle(
                                            color: Color(0xFF858884),
                                            fontSize: 9,
                                            fontWeight: FontWeight.w600)),
                                  ],
                                ),
                              )),
                Positioned(
                  top: 9,
                  right: 9,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: AirspaceTheme.lime,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Text(
                        demo
                            ? 'Ejemplo'
                            : route.isNotEmpty
                                ? 'Google Maps'
                                : 'Sin GPS',
                        style: const TextStyle(
                            fontSize: 8, fontWeight: FontWeight.w600)),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          Text(subtitle,
              style: const TextStyle(color: Color(0xFF858884), fontSize: 9)),
          if (!demo && !metadataVerified) ...[
            const SizedBox(height: 8),
            _FlightDetailChip(
                icon: SolarIconsBoldDuotone.hourglass,
                label: metadataMessage.isNotEmpty
                    ? metadataMessage
                    : 'Analizando datos del FlightRecord'),
          ],
          if (!demo &&
              (serial.isNotEmpty || distanceM > 0 || maxAltitudeM > 0)) ...[
            const SizedBox(height: 9),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (serial.isNotEmpty)
                  _FlightDetailChip(
                      icon: SolarIconsBoldDuotone.barcode, label: 'SN $serial'),
                if (distanceM > 0)
                  _FlightDetailChip(
                      icon: SolarIconsBoldDuotone.routing,
                      label: distanceM >= 1000
                          ? '${(distanceM / 1000).toStringAsFixed(1)} km'
                          : '${distanceM.toStringAsFixed(0)} m'),
                if (maxAltitudeM > 0)
                  _FlightDetailChip(
                      icon: SolarIconsBoldDuotone.arrowUp,
                      label: '${maxAltitudeM.toStringAsFixed(0)} m alt.'),
              ],
            ),
          ],
        ]),
      );
}

class _FlightDetailChip extends StatelessWidget {
  const _FlightDetailChip({required this.icon, required this.label});
  final SolarDuotoneIconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF2F3F0),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SolarDuotoneIcon(icon,
              size: 13,
              color: const Color(0xFF638300),
              secondaryColor: AirspaceTheme.lime),
          const SizedBox(width: 4),
          Text(label,
              style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w600)),
        ]),
      );
}

class _RoutePainter extends CustomPainter {
  const _RoutePainter(this.seed);
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
        Offset.zero & size, Paint()..color = const Color(0xFFE7E8E5));
    final road = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    for (var i = 0; i < 5; i++) {
      final y = 15.0 + i * 27;
      canvas.drawPath(
        Path()
          ..moveTo(-10, y)
          ..quadraticBezierTo(size.width * .3, y - 28, size.width * .55, y + 4)
          ..quadraticBezierTo(size.width * .76, y + 25, size.width + 10, y - 8),
        road,
      );
    }
    final route = Path()
      ..moveTo(size.width * .31, size.height * .18)
      ..cubicTo(size.width * .55, size.height * .05, size.width * .63,
          size.height * .25, size.width * .48, size.height * .46)
      ..cubicTo(size.width * .34, size.height * .68, size.width * .68,
          size.height * .82, size.width * .55, size.height * .91)
      ..cubicTo(size.width * .42, size.height, size.width * .25,
          size.height * .65, size.width * .31, size.height * .18);
    canvas.drawPath(
        route,
        Paint()
          ..color = const Color(0xFF646B38)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.5);
    canvas.drawCircle(Offset(size.width * .31, size.height * .18), 6,
        Paint()..color = AirspaceTheme.lime);
  }

  @override
  bool shouldRepaint(covariant _RoutePainter oldDelegate) =>
      oldDelegate.seed != seed;
}

class _LogEntry {
  const _LogEntry(
      {required this.name,
      required this.drone,
      required this.serial,
      required this.date,
      this.durationSec = 0,
      this.distanceM = 0,
      this.maxAltitudeM = 0,
      this.metadataVerified = true,
      this.metadataMessage = '',
      this.route = const []});
  final String name;
  final String drone;
  final String serial;
  final DateTime date;
  final double durationSec;
  final double distanceM;
  final double maxAltitudeM;
  final bool metadataVerified;
  final String metadataMessage;
  final List<LatLng> route;
}
