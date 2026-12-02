import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:solar_icons_flutter/solar_icons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_feedback.dart';
import 'app_session.dart';
import 'airspace_theme.dart';
import 'drone_asset_catalog.dart';
import 'drone_hangar_page.dart';
import 'flight_logs_page.dart';
import 'flight_conditions_page.dart';
import 'preflight_summary.dart';
import 'professional_logbook_page.dart';
import 'career_application_page.dart';

const _api = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://xpertcommunity-production.up.railway.app',
);

// Se conserva el flujo profesional para retomarlo más adelante, pero por el
// momento no se muestra ni se promociona desde el perfil.
const _showCareerFeatures = false;

final ValueNotifier<MapEntry<String, Uint8List>?> _avatarUpdates =
    ValueNotifier(null);

String _profileCacheKey(String uid) => 'xpert_home_profile_$uid';

File _profileImageCache(String uid, String type) {
  final safeUid = uid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  return File('${Directory.systemTemp.path}/xpert_${type}_$safeUid.cache');
}

Future<Uint8List?> _readProfileImageCache(String uid, String type) async {
  try {
    final file = _profileImageCache(uid, type);
    return await file.exists() ? await file.readAsBytes() : null;
  } catch (_) {
    return null;
  }
}

Future<void> _writeProfileImageCache(
    String uid, String type, Uint8List bytes) async {
  try {
    await _profileImageCache(uid, type).writeAsBytes(bytes, flush: true);
  } catch (_) {
    // El caché es una optimización; la imagen ya quedó guardada en el servidor.
  }
}

class IndependentPilotHomePage extends StatefulWidget {
  const IndependentPilotHomePage({super.key});

  @override
  State<IndependentPilotHomePage> createState() =>
      _IndependentPilotHomePageState();
}

class _IndependentPilotHomePageState extends State<IndependentPilotHomePage> {
  int _section = 0;
  final GlobalKey<_PilotDashboardState> _dashboardKey =
      GlobalKey<_PilotDashboardState>();
  bool _checkingCareer = false;

  Future<void> _openHangar() async {
    final uid = AppSession.instance.currentUser?.uid;
    if (uid == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => DroneHangarPage(userId: uid)),
    );
    if (mounted) unawaited(_dashboardKey.currentState?._load());
  }

  Future<void> _openLogs() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const FlightLogsPage()),
    );
    if (mounted) unawaited(_dashboardKey.currentState?._load());
  }

  Future<void> _openLogbook() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ProfessionalLogbookPage()),
    );
  }

  Future<void> _openConditions() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const FlightConditionsPage()),
    );
  }

  Future<void> _openAirspace() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const FlightConditionsPage(airspaceOnly: true),
      ),
    );
  }

  void _openProfile() {
    setState(() => _section = 1);
    if (_showCareerFeatures) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _offerCareerInProfile());
    }
  }

  Future<void> _offerCareerInProfile() async {
    if (!mounted || _checkingCareer) return;
    _checkingCareer = true;
    try {
      final token = await AppSession.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse('$_api/api/career/me'),
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 5));
      if (!mounted) return;
      if (response.statusCode != 200) {
        await _showBasicCareerOffer();
        return;
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final application = body['application'] as Map?;
      final status = '${application?['status'] ?? ''}';
      if (status == 'approved') return;
      final hasDraft = application != null && status == 'draft';
      final submitted = status == 'submitted';
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => SafeArea(
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AirspaceTheme.lime,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  submitted
                      ? PhosphorIconsRegular.clockCountdown
                      : PhosphorIconsRegular.briefcase,
                  size: 23,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                submitted
                    ? 'Tu postulación está en revisión'
                    : hasDraft
                        ? 'Tienes una postulación por completar'
                        : '¿Quieres postularte a una empresa?',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 7),
              Text(
                submitted
                    ? 'Aún no tienes un cargo asociado. Puedes consultar el estado y los requisitos enviados.'
                    : 'Revisa los requisitos para ser Piloto UAS, Jefe de Pilotos o Gerente SMS.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 10, color: Color(0xFF737873)),
              ),
              const SizedBox(height: 17),
              FilledButton(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CareerApplicationPage(),
                  ));
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: Text(submitted
                    ? 'Ver estado'
                    : hasDraft
                        ? 'Continuar postulación'
                        : 'Explorar cargos'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(sheetContext),
                style: TextButton.styleFrom(foregroundColor: Colors.black54),
                child: const Text('Cerrar'),
              ),
            ]),
          ),
        ),
      );
    } catch (_) {
      if (mounted) await _showBasicCareerOffer();
    } finally {
      _checkingCareer = false;
    }
  }

  Future<void> _showBasicCareerOffer() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AirspaceTheme.lime,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(PhosphorIconsRegular.briefcase, size: 23),
            ),
            const SizedBox(height: 14),
            const Text(
              '¿Quieres postularte a una empresa?',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 7),
            const Text(
              'Revisa los requisitos para ser Piloto UAS, Jefe de Pilotos o Gerente SMS.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10, color: Color(0xFF737873)),
            ),
            const SizedBox(height: 17),
            FilledButton(
              onPressed: () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const CareerApplicationPage(),
                ));
              },
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: const Text('Explorar cargos'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(sheetContext),
              style: TextButton.styleFrom(foregroundColor: Colors.black54),
              child: const Text('Cerrar'),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AirspaceTheme.canvas,
        body: IndexedStack(
          index: _section,
          children: [
            _PilotDashboard(key: _dashboardKey),
            _ProfessionalProfile(onBack: () => setState(() => _section = 0)),
          ],
        ),
        extendBody: true,
        bottomNavigationBar: _PilotNavigation(
          profileActive: _section == 1,
          onProfile: _openProfile,
          onAirspace: _openAirspace,
          onBitacora: _openLogbook,
          onLogs: _openLogs,
          onUas: _openHangar,
          onConditions: _openConditions,
          onSummary: () => setState(() => _section = 0),
        ),
      );
}

class _PilotNavigation extends StatelessWidget {
  const _PilotNavigation({
    required this.profileActive,
    required this.onProfile,
    required this.onAirspace,
    required this.onBitacora,
    required this.onLogs,
    required this.onUas,
    required this.onConditions,
    required this.onSummary,
  });

  final bool profileActive;
  final VoidCallback onProfile;
  final VoidCallback onAirspace;
  final VoidCallback onBitacora;
  final VoidCallback onLogs;
  final VoidCallback onUas;
  final VoidCallback onConditions;
  final VoidCallback onSummary;

  @override
  Widget build(BuildContext context) => SafeArea(
        minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 68,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .72),
                  borderRadius: BorderRadius.circular(36),
                  border: Border.all(color: Colors.white),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1C294B4E),
                      blurRadius: 20,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    _NavDestination(
                      icon: SolarIconsBoldDuotone.map,
                      label: 'Espacio',
                      active: false,
                      onTap: onAirspace,
                    ),
                    _NavDestination(
                      icon: SolarIconsBoldDuotone.notebookBookmark,
                      label: 'Bitácora',
                      active: false,
                      onTap: onBitacora,
                    ),
                    _NavDestination(
                      icon: SolarIconsBoldDuotone.fileText,
                      label: 'Logs',
                      active: false,
                      onTap: onLogs,
                    ),
                    _NavDestination(
                      icon: SolarIconsBoldDuotone.plane,
                      label: 'UAS',
                      active: false,
                      onTap: onUas,
                    ),
                    _NavDestination(
                      icon: SolarIconsBoldDuotone.cloudSun,
                      label: 'Clima',
                      active: false,
                      onTap: onConditions,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 9),
            Material(
              color: profileActive
                  ? Colors.black.withValues(alpha: .9)
                  : Colors.white.withValues(alpha: .72),
              shape: const CircleBorder(side: BorderSide(color: Colors.white)),
              elevation: 5,
              shadowColor: const Color(0x33294B4E),
              child: InkWell(
                onTap: profileActive ? onSummary : onProfile,
                customBorder: const CircleBorder(),
                child: SizedBox(
                  width: 68,
                  height: 68,
                  child: SolarDuotoneIcon(
                    SolarIconsBoldDuotone.userCircle,
                    size: 26,
                    color: profileActive ? Colors.white : Colors.black,
                    secondaryColor:
                        profileActive ? Colors.white70 : Colors.black54,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

class _NavDestination extends StatelessWidget {
  const _NavDestination({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final SolarDuotoneIconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(29),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              color: active ? AirspaceTheme.lime : Colors.transparent,
              borderRadius: BorderRadius.circular(29),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SolarDuotoneIcon(icon,
                    size: 22,
                    color: Colors.black,
                    secondaryColor: Colors.black54),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'Montserrat',
                    fontSize: 8,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

String _assetForAircraft(String model) {
  return droneAssetFor(model);
  /* Legacy catalog kept out by centralized resolver.
  const assets = <String, String>{
    'phantom3pro': 'assets/dji professional/dji-phantom-3-professional.png',
    'phantom3standard': 'assets/dji professional/dji-phantom-3-standard..png',
    'phantom3se': 'assets/dji professional/dji-phantom-3-se..png',
    'phantom3': 'assets/dji professional/dji-phantom-3.png',
    'phantom4prov2': 'assets/dji professional/dji-phantom-4-pro-v2..png',
    'phantom4pro': 'assets/dji professional/dji-phantom-4-pro..png',
    'phantom4advanced': 'assets/dji professional/dji-phantom-4-advanced..png',
    'phantom4': 'assets/dji professional/dji-phantom-4..png',
    'inspire1pro': 'assets/dji professional/dji-inspire-1-pro..png',
    'inspire1raw': 'assets/dji professional/dji-inspire-1-raw..png',
    'inspire1': 'assets/dji professional/dji-inspire-1..png',
    'inspire2': 'assets/dji professional/dji-inspire-2..png',
    'inspire3': 'assets/dji professional/dji-inspire-3..png',
    'mini 5 pro': 'assets/dji consumer/dji-mini-5-pro..png',
    'mini 4 pro': 'assets/dji consumer/dji-mini-4-pro.png',
    'mini 4k': 'assets/dji consumer/dji-mini-4k..png',
    'mini 3 pro': 'assets/dji consumer/dji-mini-3-pro..png',
    'mini 2 se': 'assets/dji consumer/dji-mini-2-se..png',
    'mini 2': 'assets/dji consumer/dji-mini-2.png',
    'mini se': 'assets/dji consumer/dji-mini-se.png',
    'air 3s': 'assets/dji consumer/drone_air_3s.png',
    'air 3': 'assets/dji consumer/dji-air-3..png',
    'air 2s': 'assets/dji consumer/dji-air-2s.png',
    'mavic air 2': 'assets/dji consumer/dji-mavic-air-2.png',
    'mavic 4 pro': 'assets/dji consumer/dji-mavic-4-pro..png',
    'mavic 3 cine': 'assets/dji consumer/dji-mavic-3-cine..png',
    'mavic 3 classic': 'assets/dji consumer/dji-mavic-3-classic..png',
    'mavic 3 pro': 'assets/dji consumer/dji-mavic-3-pro.png',
    'mavic 3': 'assets/dji consumer/dji-mavic-3..png',
    'mavic 2 pro': 'assets/dji consumer/dji-mavic-2-pro..png',
    'avata 2': 'assets/dji consumer/dji-avata-2..png',
    'flip': 'assets/dji consumer/dji-flip..png',
    'neo 2': 'assets/dji consumer/6-dji-neo-2.png',
    'neo': 'assets/dji consumer/dji-neo.png',
    'spark': 'assets/dji consumer/dji-spark.png',
    'inspire 3': 'assets/dji professional/dji-inspire-3..png',
    'inspire 2': 'assets/dji professional/dji-inspire-2..png',
    'inspire 1 pro': 'assets/dji professional/dji-inspire-1-pro..png',
    'inspire 1 raw': 'assets/dji professional/dji-inspire-1-raw..png',
    'inspire 1': 'assets/dji professional/dji-inspire-1..png',
    'phantom 4 pro v2': 'assets/dji professional/dji-phantom-4-pro-v2..png',
    'phantom 4 pro': 'assets/dji professional/dji-phantom-4-pro..png',
    'phantom 4 advanced': 'assets/dji professional/dji-phantom-4-advanced..png',
    'phantom 4': 'assets/dji professional/dji-phantom-4..png',
    'phantom 3 professional':
        'assets/dji professional/dji-phantom-3-professional.png',
    'phantom 3 standard': 'assets/dji professional/dji-phantom-3-standard..png',
    'phantom 3 se': 'assets/dji professional/dji-phantom-3-se..png',
    'phantom 3': 'assets/dji professional/dji-phantom-3.png',
    'phantom 2 vision': 'assets/dji professional/dji-phantom-2-vision..png',
    'phantom 2': 'assets/dji professional/dji-phantom-2..png',
    'phantom fc40': 'assets/dji professional/dji-phantom-fc40..png',
    'phantom vision': 'assets/dji professional/phantom-vision_.jpg',
  };
  for (final entry in assets.entries) {
    if (value.contains(entry.key)) return entry.value;
  }
  return 'assets/images/drone_mavic_3.png'; */
}

class _PilotDashboard extends StatefulWidget {
  const _PilotDashboard({super.key});

  @override
  State<_PilotDashboard> createState() => _PilotDashboardState();
}

class _PilotDashboardState extends State<_PilotDashboard> {
  bool _loading = true;
  int _aircraft = 0;
  int _flights = 0;
  int _logs = 0;
  double _hours = 0;
  String _name = 'Piloto';
  String _verification = 'Perfil incompleto';
  String _primaryDrone = 'Agrega tu primera aeronave';
  String _primaryModel = 'Tu equipo principal aparecerá aquí';
  String _primaryStatus = 'Sin registrar';
  Uint8List? _primaryImage;
  String _primaryAssetImage = 'assets/images/drone_mavic_3.png';
  List<String> _droneNames = const [];
  int? _batteryPercent;
  int? _satellites;
  double? _latestDurationSec;
  Uint8List? _avatar;

  @override
  void initState() {
    super.initState();
    _avatarUpdates.addListener(_applyAvatarUpdate);
    _load();
  }

  void _applyAvatarUpdate() {
    final update = _avatarUpdates.value;
    final uid = AppSession.instance.currentUser?.uid;
    if (update != null && update.key == uid && mounted) {
      setState(() => _avatar = update.value);
    }
  }

  @override
  void dispose() {
    _avatarUpdates.removeListener(_applyAvatarUpdate);
    super.dispose();
  }

  Future<Map<String, String>> _headers() async {
    final token = await AppSession.instance.currentUser?.getIdToken();
    return {if (token != null) 'Authorization': 'Bearer $token'};
  }

  Future<void> _load({bool synchronizeDji = true}) async {
    final user = AppSession.instance.currentUser;
    if (user == null) return;
    final preferences = await SharedPreferences.getInstance();
    final profileKey = _profileCacheKey(user.uid);
    final flightsKey = 'xpert_flights_${user.uid}';
    var hydrated = false;
    try {
      final cachedProfile = preferences.getString(profileKey);
      final cachedFlights = preferences.getString(flightsKey);
      final cachedAvatar = await _readProfileImageCache(user.uid, 'avatar');
      if (cachedAvatar != null && mounted) {
        setState(() => _avatar = cachedAvatar);
      }
      if (cachedProfile != null && cachedFlights != null) {
        _applyDashboardData(
          user,
          (jsonDecode(cachedProfile) as Map).cast<String, dynamic>(),
          (jsonDecode(cachedFlights) as Map).cast<String, dynamic>(),
        );
        hydrated = true;
      }
    } catch (_) {
      // Una caché dañada se reemplaza con la siguiente respuesta del servidor.
    }
    try {
      if (mounted && !hydrated) setState(() => _loading = true);
      final headers = await _headers();
      final responses = await Future.wait([
        http
            .get(Uri.parse('$_api/api/profiles/${user.uid}'))
            .timeout(const Duration(seconds: 8)),
        http
            .get(Uri.parse('$_api/api/dji-logs/flights'), headers: headers)
            .timeout(const Duration(seconds: 12)),
      ]);
      final profile = responses[0].statusCode == 200
          ? jsonDecode(utf8.decode(responses[0].bodyBytes))
              as Map<String, dynamic>
          : <String, dynamic>{};
      final flightPayload = responses[1].statusCode == 200
          ? jsonDecode(responses[1].body) as Map<String, dynamic>
          : <String, dynamic>{};
      if (responses[0].statusCode == 200) {
        await preferences.setString(profileKey, jsonEncode(profile));
      }
      if (responses[1].statusCode == 200) {
        await preferences.setString(flightsKey, jsonEncode(flightPayload));
      }
      final flightLogs = (flightPayload['flights'] as List? ?? const [])
          .map((item) => (item as Map).cast<String, dynamic>())
          .toList();
      final dronesByIdentity = <String, Map<String, dynamic>>{};
      for (final log in flightLogs) {
        final model = '${log['aircraftModel'] ?? ''}'.trim();
        final serial = '${log['aircraftSerial'] ?? ''}'.trim();
        final key = serial.isNotEmpty ? serial : model.toLowerCase();
        if (key.isNotEmpty) dronesByIdentity.putIfAbsent(key, () => log);
      }
      final drones = dronesByIdentity.values.toList();
      final documents = profile['documents'] as Map<String, dynamic>?;
      if (!mounted) return;
      setState(() {
        _name = '${profile['name'] ?? user.displayName ?? 'Piloto'}';
        _aircraft = drones.length;
        _flights = flightLogs.length;
        _hours = flightLogs.fold<double>(0, (total, log) {
          final verified = log['metadataSource'] == 'flight_log' &&
              log['metadataValid'] == true;
          return total +
              (verified
                  ? ((log['durationSec'] as num?)?.toDouble() ?? 0) / 3600
                  : 0);
        });
        _logs = flightLogs.length;
        _droneNames = drones
            .map((log) => '${log['aircraftModel'] ?? 'DJI sin identificar'}')
            .toList();
        if (flightLogs.isNotEmpty) {
          final primary = flightLogs.firstWhere(
            (log) =>
                log['metadataSource'] == 'flight_log' &&
                log['metadataValid'] == true,
            orElse: () => flightLogs.first,
          );
          _primaryDrone = '${primary['aircraftModel'] ?? 'Aeronave DJI'}';
          _primaryModel = '${primary['aircraftSerial'] ?? ''}'.trim();
          _primaryStatus = 'Sincronizado';
          _primaryImage = null;
          _primaryAssetImage = _assetForAircraft(_primaryDrone);
          _batteryPercent = (primary['batteryPercent'] as num?)?.round();
          _satellites = (primary['satellites'] as num?)?.round();
          final verified = primary['metadataSource'] == 'flight_log' &&
              primary['metadataValid'] == true;
          _latestDurationSec =
              verified ? (primary['durationSec'] as num?)?.toDouble() : null;
        } else {
          _primaryDrone = 'Sin vuelos DJI';
          _primaryModel = 'Conecta y sincroniza tu cuenta';
          _primaryStatus = 'Sin datos';
          _primaryImage = null;
          _droneNames = const [];
          _batteryPercent = null;
          _satellites = null;
          _latestDurationSec = null;
        }
        final resume = documents?['resume'] != null;
        final cipu = documents?['cipu'] != null;
        _verification = resume && cipu
            ? 'Documentos listos para verificación'
            : resume || cipu
                ? 'Verificación en progreso'
                : 'Perfil incompleto';
        _loading = false;
      });
      unawaited(_loadAvatar(user, profile));
      if (synchronizeDji) {
        unawaited(_synchronizeDjiInBackground(headers));
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyDashboardData(AppSessionUser user, Map<String, dynamic> profile,
      Map<String, dynamic> flightPayload) {
    final flightLogs = (flightPayload['flights'] as List? ?? const [])
        .map((item) => (item as Map).cast<String, dynamic>())
        .toList();
    final dronesByIdentity = <String, Map<String, dynamic>>{};
    for (final log in flightLogs) {
      final model = '${log['aircraftModel'] ?? ''}'.trim();
      final serial = '${log['aircraftSerial'] ?? ''}'.trim();
      final key = serial.isNotEmpty ? serial : model.toLowerCase();
      if (key.isNotEmpty) dronesByIdentity.putIfAbsent(key, () => log);
    }
    final drones = dronesByIdentity.values.toList();
    final documents = profile['documents'] as Map<String, dynamic>?;
    if (!mounted) return;
    setState(() {
      _name = '${profile['name'] ?? user.displayName ?? 'Piloto'}';
      _aircraft = drones.length;
      _flights = flightLogs.length;
      _hours = flightLogs.fold<double>(0, (total, log) {
        final verified = log['metadataSource'] == 'flight_log' &&
            log['metadataValid'] == true;
        return total +
            (verified
                ? ((log['durationSec'] as num?)?.toDouble() ?? 0) / 3600
                : 0);
      });
      _logs = flightLogs.length;
      _droneNames = drones
          .map((log) => '${log['aircraftModel'] ?? 'DJI sin identificar'}')
          .toList();
      if (flightLogs.isNotEmpty) {
        final primary = flightLogs.firstWhere(
          (log) =>
              log['metadataSource'] == 'flight_log' &&
              log['metadataValid'] == true,
          orElse: () => flightLogs.first,
        );
        _primaryDrone = '${primary['aircraftModel'] ?? 'Aeronave DJI'}';
        _primaryModel = '${primary['aircraftSerial'] ?? ''}'.trim();
        _primaryStatus = 'Sincronizado';
        _primaryImage = null;
        _primaryAssetImage = _assetForAircraft(_primaryDrone);
        _batteryPercent = (primary['batteryPercent'] as num?)?.round();
        _satellites = (primary['satellites'] as num?)?.round();
        final verified = primary['metadataSource'] == 'flight_log' &&
            primary['metadataValid'] == true;
        _latestDurationSec =
            verified ? (primary['durationSec'] as num?)?.toDouble() : null;
      } else {
        _primaryDrone = 'Sin vuelos DJI';
        _primaryModel = 'Conecta y sincroniza tu cuenta';
        _primaryStatus = 'Sin datos';
        _primaryImage = null;
        _droneNames = const [];
        _batteryPercent = null;
        _satellites = null;
        _latestDurationSec = null;
      }
      final resume = documents?['resume'] != null;
      final cipu = documents?['cipu'] != null;
      _verification = resume && cipu
          ? 'Documentos listos para verificación'
          : resume || cipu
              ? 'Verificación en progreso'
              : 'Perfil incompleto';
      _loading = false;
    });
  }

  Future<void> _loadAvatar(
      AppSessionUser user, Map<String, dynamic> profile) async {
    if ((profile['images'] as Map?)?['avatar'] == null) return;
    try {
      final response = await http
          .get(Uri.parse('$_api/api/profiles/${user.uid}/images/avatar'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200 && mounted) {
        final bytes = response.bodyBytes;
        setState(() => _avatar = bytes);
        await _writeProfileImageCache(user.uid, 'avatar', bytes);
      }
    } catch (_) {
      // La imagen de perfil no debe retrasar los datos operacionales.
    }
  }

  Future<void> _synchronizeDjiInBackground(Map<String, String> headers) async {
    try {
      var status = await http
          .get(Uri.parse('$_api/api/dji-logs/status'), headers: headers)
          .timeout(const Duration(seconds: 6));
      if (status.statusCode != 200) return;
      var payload = jsonDecode(utf8.decode(status.bodyBytes)) as Map;
      if (payload['connected'] != true) return;
      if (payload['syncing'] != true) {
        await http
            .post(Uri.parse('$_api/api/dji-logs/sync'), headers: headers)
            .timeout(const Duration(seconds: 8));
      }
      for (var attempt = 0; attempt < 45 && mounted; attempt++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        status = await http
            .get(Uri.parse('$_api/api/dji-logs/status'), headers: headers)
            .timeout(const Duration(seconds: 6));
        if (status.statusCode != 200) return;
        payload = jsonDecode(utf8.decode(status.bodyBytes)) as Map;
        if (payload['syncing'] != true) {
          await _load(synchronizeDji: false);
          return;
        }
      }
    } catch (_) {
      // Se conservan los últimos vuelos disponibles si DJI no responde.
    }
  }

  Future<void> _openHangar() async {
    final uid = AppSession.instance.currentUser?.uid;
    if (uid == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => DroneHangarPage(userId: uid)),
    );
    await _load();
  }

  Future<void> _logout() async {
    final confirmed = await AppFeedback.confirmDelete(
      context,
      itemName: 'la sesión',
    );
    if (!confirmed) return;
    try {} catch (_) {
      // Firebase debe cerrar la sesión aunque la cuenta no use Google.
    }
    await AppSession.instance.signOut();
  }

  @override
  Widget build(BuildContext context) => PreflightSummary(
        name: _name,
        loading: _loading,
        verification: _verification,
        flights: _flights,
        logs: _logs,
        hours: _hours,
        primaryDrone: _primaryDrone,
        primaryModel: _primaryModel,
        primaryStatus: _primaryStatus,
        primaryImage: _primaryImage,
        primaryAssetImage: _primaryAssetImage,
        droneNames: _droneNames,
        batteryPercent: _batteryPercent,
        satellites: _satellites,
        latestDurationSec: _latestDurationSec,
        avatar: _avatar,
        avatarUrl: AppSession.instance.currentUser?.photoURL,
        onRefresh: _load,
        onOpenHangar: _openHangar,
        onLogout: _logout,
      );

  // ignore: unused_element
  Widget _buildLegacy(BuildContext context) => SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          color: Colors.black,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 36),
            children: [
              Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('BITÁCORA PERSONAL',
                          style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 1.5,
                              color: Color(0xFF777777))),
                      const SizedBox(height: 5),
                      Text('Hola, ${_name.split(' ').first}',
                          style: const TextStyle(
                              fontSize: 29, fontWeight: FontWeight.w400)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar sesión',
                  onPressed: () async {
                    await AppSession.instance.signOut();
                  },
                  icon: const Icon(PhosphorIconsRegular.signOut),
                ),
              ]),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: AirspaceTheme.skyGradient,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AirspaceTheme.lime,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(PhosphorIconsRegular.shieldCheck,
                            color: AirspaceTheme.ink, size: 24),
                      ),
                      const SizedBox(height: 16),
                      const Text('Estado profesional',
                          style: TextStyle(
                              color: AirspaceTheme.ink, fontSize: 12)),
                      const SizedBox(height: 4),
                      Text(_loading ? 'Consultando…' : _verification,
                          style: const TextStyle(
                              color: AirspaceTheme.ink,
                              fontSize: 18,
                              fontWeight: FontWeight.w400)),
                    ]),
              ),
              const SizedBox(height: 18),
              Row(children: [
                _Metric(value: '$_aircraft', label: 'Drones'),
                const SizedBox(width: 10),
                _Metric(value: '$_flights', label: 'Vuelos'),
                const SizedBox(width: 10),
                _Metric(value: _hours.toStringAsFixed(1), label: 'Horas'),
              ]),
              const SizedBox(height: 28),
              const Text('Gestión de vuelo',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w400)),
              const SizedBox(height: 12),
              _ActionCard(
                icon: PhosphorIconsRegular.airplaneTilt,
                title: 'Mi hangar',
                subtitle: 'Aeronaves, estado y horas acumuladas',
                onTap: _openHangar,
              ),
              _ActionCard(
                icon: PhosphorIconsRegular.bookOpenText,
                title: 'Bitácoras de vuelo',
                subtitle: '$_logs archivos registrados en tus aeronaves',
                onTap: _openHangar,
              ),
              _ActionCard(
                icon: PhosphorIconsRegular.wrench,
                title: 'Mantenimiento',
                subtitle: 'Control técnico de tus equipos',
                onTap: _openHangar,
              ),
            ],
          ),
        ),
      );
}

// Conservado temporalmente como referencia del dashboard anterior.
// ignore: unused_element
class _AirspaceDashboard extends StatelessWidget {
  const _AirspaceDashboard({
    required this.name,
    required this.loading,
    required this.verification,
    required this.flights,
    required this.logs,
    required this.hours,
    required this.primaryDrone,
    required this.primaryModel,
    required this.primaryStatus,
    required this.primaryImage,
    required this.onRefresh,
    required this.onOpenHangar,
    required this.onLogout,
  });
  final String name;
  final bool loading;
  final String verification;
  final int flights;
  final int logs;
  final double hours;
  final String primaryDrone;
  final String primaryModel;
  final String primaryStatus;
  final Uint8List? primaryImage;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenHangar;
  final Future<void> Function() onLogout;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: onRefresh,
        color: AirspaceTheme.ink,
        child: ListView(padding: EdgeInsets.zero, children: [
          Container(
            height: 238,
            padding: EdgeInsets.fromLTRB(
                20, MediaQuery.paddingOf(context).top + 16, 20, 34),
            decoration: const BoxDecoration(
              gradient: AirspaceTheme.skyGradient,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(34)),
            ),
            child: Column(children: [
              Row(children: [
                const Expanded(
                  child: Text('AeroXpert\nFlight deck',
                      style: TextStyle(fontSize: 13, height: 1.1)),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .68),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(children: [
                    Icon(PhosphorIconsFill.navigationArrow, size: 13),
                    SizedBox(width: 5),
                    Text('Mi operación', style: TextStyle(fontSize: 10)),
                  ]),
                ),
                IconButton(
                  onPressed: onLogout,
                  icon: const Icon(PhosphorIconsRegular.signOut),
                ),
              ]),
              const Spacer(),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Hola, ${name.split(' ').first}',
                    style: const TextStyle(fontSize: 36, height: 1)),
              ),
              const SizedBox(height: 8),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Todo listo para tu próxima operación',
                    style: TextStyle(fontSize: 12)),
              ),
            ]),
          ),
          Transform.translate(
            offset: const Offset(0, -24),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AirspaceTheme.surface,
                    borderRadius: BorderRadius.circular(26),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x11000000),
                          blurRadius: 20,
                          offset: Offset(0, 8)),
                    ],
                  ),
                  child: Row(children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AirspaceTheme.lime,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(PhosphorIconsRegular.shieldCheck),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Estado profesional',
                              style: TextStyle(
                                  fontSize: 10, color: AirspaceTheme.muted)),
                          const SizedBox(height: 4),
                          Text(loading ? 'Consultando…' : verification,
                              style: const TextStyle(fontSize: 16)),
                        ],
                      ),
                    ),
                    const Icon(PhosphorIconsRegular.caretRight),
                  ]),
                ),
                const SizedBox(height: 10),
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    flex: 6,
                    child: Container(
                      height: 154,
                      padding: const EdgeInsets.all(17),
                      decoration: BoxDecoration(
                        gradient: AirspaceTheme.darkGradient,
                        borderRadius: BorderRadius.circular(25),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(children: [
                            Icon(PhosphorIconsRegular.timer,
                                size: 18, color: AirspaceTheme.lime),
                            Spacer(),
                            Text('TOTAL',
                                style: TextStyle(
                                    color: Colors.white54, fontSize: 9)),
                          ]),
                          const Spacer(),
                          Text(hours.toStringAsFixed(1),
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 34)),
                          const Text('horas de vuelo',
                              style: TextStyle(
                                  color: Colors.white60, fontSize: 10)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 5,
                    child: Column(children: [
                      _BentoMetric(
                          value: '$flights',
                          label: 'Vuelos',
                          color: AirspaceTheme.limeSoft),
                      const SizedBox(height: 10),
                      _BentoMetric(
                          value: '$logs',
                          label: 'Bitácoras',
                          color: AirspaceTheme.surface),
                    ]),
                  ),
                ]),
                const SizedBox(height: 10),
                InkWell(
                  onTap: onOpenHangar,
                  borderRadius: BorderRadius.circular(28),
                  child: Container(
                    height: 260,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: AirspaceTheme.skyGradient,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Stack(children: [
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('AERONAVE PRINCIPAL',
                                      style: TextStyle(
                                          fontSize: 9, letterSpacing: 1.2)),
                                  const SizedBox(height: 5),
                                  Text(primaryDrone,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 20)),
                                  Text(primaryModel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 10)),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: AirspaceTheme.lime,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(primaryStatus,
                                  style: const TextStyle(fontSize: 9)),
                            ),
                          ]),
                      Positioned.fill(
                        top: 58,
                        child: primaryImage == null
                            ? const Icon(PhosphorIconsRegular.airplaneTilt,
                                size: 112, color: AirspaceTheme.ink)
                            : Image.memory(primaryImage!,
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.medium),
                      ),
                      const Positioned(
                        right: 0,
                        bottom: 0,
                        child: Row(children: [
                          Text('Abrir hangar', style: TextStyle(fontSize: 10)),
                          SizedBox(width: 5),
                          Icon(PhosphorIconsRegular.arrowRight, size: 16),
                        ]),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _CompactAction(
                      icon: PhosphorIconsRegular.bookOpenText,
                      title: 'Bitácoras',
                      subtitle: '$logs archivos',
                      onTap: onOpenHangar,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CompactAction(
                      icon: PhosphorIconsRegular.wrench,
                      title: 'Técnico',
                      subtitle: 'Mantenimiento',
                      onTap: onOpenHangar,
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ]),
      );
}

class _BentoMetric extends StatelessWidget {
  const _BentoMetric(
      {required this.value, required this.label, required this.color});
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        height: 72,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white),
        ),
        child: Row(children: [
          Text(value, style: const TextStyle(fontSize: 26)),
          const Spacer(),
          Text(label,
              style: const TextStyle(fontSize: 9, color: AirspaceTheme.muted)),
        ]),
      );
}

class _CompactAction extends StatelessWidget {
  const _CompactAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AirspaceTheme.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AirspaceTheme.line),
          ),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 23),
            const SizedBox(height: 18),
            Text(title, style: const TextStyle(fontSize: 14)),
            Text(subtitle,
                style:
                    const TextStyle(fontSize: 9, color: AirspaceTheme.muted)),
          ]),
        ),
      );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 17),
          decoration: BoxDecoration(
            color: AirspaceTheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AirspaceTheme.line),
          ),
          child: Column(children: [
            Text(value,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w400)),
            Text(label,
                style: const TextStyle(fontSize: 11, color: Color(0xFF777777))),
          ]),
        ),
      );
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: AirspaceTheme.surface,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: AirspaceTheme.line),
        ),
        child: ListTile(
          onTap: onTap,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AirspaceTheme.limeSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon),
          ),
          title: Text(title,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w400)),
          subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
          trailing: const Icon(PhosphorIconsRegular.caretRight),
        ),
      );
}

double? _profileWeatherNumber(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is Map) {
    for (final key in const ['degrees', 'value', 'distance', 'speed']) {
      final number = value[key];
      if (number is num) return number.toDouble();
    }
  }
  return null;
}

class _ProfessionalProfile extends StatefulWidget {
  const _ProfessionalProfile({required this.onBack});

  final VoidCallback onBack;

  @override
  State<_ProfessionalProfile> createState() => _ProfessionalProfileState();
}

class _ProfessionalProfileState extends State<_ProfessionalProfile> {
  Map<String, dynamic> _profile = const {};
  Uint8List? _avatar;
  Uint8List? _cover;
  int _hangarDrones = 0;
  int _hangarFlights = 0;
  int _hangarLogs = 0;
  double _hangarHours = 0;
  bool _loading = true;
  String? _uploading;
  String _locationLabel = 'Obteniendo ubicación…';
  double? _localTemperature;
  double? _localWind;
  double? _localVisibility;
  double? _localKp;

  String? get _uid => AppSession.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _loadLocation() async {
    final uid = _uid;
    if (uid == null) return;
    final preferences = await SharedPreferences.getInstance();
    final cacheKey = 'xpert_profile_conditions_$uid';
    try {
      final cached = preferences.getString(cacheKey);
      if (cached != null) {
        final data = (jsonDecode(cached) as Map).cast<String, dynamic>();
        if (mounted) {
          setState(() {
            _locationLabel = '${data['location'] ?? _locationLabel}';
            _localTemperature = (data['temperature'] as num?)?.toDouble();
            _localWind = (data['wind'] as num?)?.toDouble();
            _localVisibility = (data['visibility'] as num?)?.toDouble();
            _localKp = (data['kp'] as num?)?.toDouble();
          });
        }
      }
    } catch (_) {
      // Una caché inválida se reemplaza con la siguiente lectura del GPS.
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted) setState(() => _locationLabel = 'Activa tu ubicación');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) setState(() => _locationLabel = 'Ubicación no permitida');
        return;
      }
      final position = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: Duration(seconds: 10),
            ),
          );
      var label =
          '${position.latitude.toStringAsFixed(4)}, ${position.longitude.toStringAsFixed(4)}';
      double? temperature;
      double? wind;
      double? visibility;
      double? kp;
      try {
        final places = await Geocoding(locale: const Locale('es', 'CO'))
            .placemarkFromCoordinates(
              position.latitude,
              position.longitude,
            )
            .timeout(const Duration(seconds: 8));
        if (places.isNotEmpty) {
          final place = places.first;
          final parts = <String>[
            place.subLocality ?? '',
            place.locality ?? '',
            place.subAdministrativeArea ?? '',
          ].map((part) => part.trim()).where((part) => part.isNotEmpty).toSet();
          if (parts.isNotEmpty) label = parts.take(2).join(', ');
        }
      } catch (_) {
        // El nombre entregado por meteorología sigue disponible como respaldo.
      }
      try {
        final uri = Uri.parse('$_api/api/weather').replace(queryParameters: {
          'latitude': '${position.latitude}',
          'longitude': '${position.longitude}',
        });
        final response =
            await http.get(uri).timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final payload = (jsonDecode(utf8.decode(response.bodyBytes)) as Map)
              .cast<String, dynamic>();
          final resolved = '${payload['locationLabel'] ?? ''}'.trim();
          final coordinatesOnly =
              RegExp(r'^-?\d+[.,]\d+\s*,\s*-?\d+[.,]\d+$').hasMatch(resolved);
          if (resolved.isNotEmpty &&
              !coordinatesOnly &&
              label.contains(RegExp(r'^-?\d'))) {
            label = resolved;
          }
          final current =
              (payload['current'] as Map? ?? const {}).cast<String, dynamic>();
          temperature = _profileWeatherNumber(current['temperature']);
          wind = _profileWeatherNumber(current['wind']?['speed']);
          visibility = _profileWeatherNumber(current['visibility']);
          final geomagnetic = payload['geomagnetic'] as Map?;
          kp = (geomagnetic?['kp'] as num?)?.toDouble();
        }
      } catch (_) {
        // Las coordenadas siguen siendo un respaldo válido sin conexión.
      }
      temperature ??= _localTemperature;
      wind ??= _localWind;
      visibility ??= _localVisibility;
      kp ??= _localKp;
      await preferences.setString(
        cacheKey,
        jsonEncode({
          'location': label,
          'temperature': temperature,
          'wind': wind,
          'visibility': visibility,
          'kp': kp,
        }),
      );
      if (mounted) {
        setState(() {
          _locationLabel = label;
          _localTemperature = temperature;
          _localWind = wind;
          _localVisibility = visibility;
          _localKp = kp;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _locationLabel = 'Ubicación no disponible');
    }
  }

  Future<void> _load() async {
    final uid = _uid;
    if (uid == null) return;
    unawaited(_loadLocation());
    final preferences = await SharedPreferences.getInstance();
    try {
      final cachedProfile = preferences.getString(_profileCacheKey(uid));
      final cachedHangar = preferences.getString('xpert_profile_hangar_$uid');
      final cachedImages = await Future.wait([
        _readProfileImageCache(uid, 'avatar'),
        _readProfileImageCache(uid, 'cover'),
      ]);
      if (mounted &&
          (cachedProfile != null ||
              cachedHangar != null ||
              cachedImages.any((image) => image != null))) {
        setState(() {
          if (cachedProfile != null) {
            _profile =
                (jsonDecode(cachedProfile) as Map).cast<String, dynamic>();
          }
          _avatar = cachedImages[0] ?? _avatar;
          _cover = cachedImages[1] ?? _cover;
          if (cachedHangar != null) {
            final hangar =
                (jsonDecode(cachedHangar) as Map).cast<String, dynamic>();
            final aircraft = hangar['aircraft'] as List? ?? const [];
            _applyHangarMetrics(aircraft);
          }
          _loading = false;
        });
      }
    } catch (_) {
      // La respuesta del servidor reemplaza una caché incompleta o dañada.
    }
    try {
      final token = await AppSession.instance.currentUser?.getIdToken();
      final responses = await Future.wait([
        http.get(Uri.parse('$_api/api/profiles/$_uid')),
        http.get(Uri.parse('$_api/api/hangar'), headers: {
          if (token != null) 'Authorization': 'Bearer $token',
        }),
      ]);
      final response = responses[0];
      if (response.statusCode != 200) throw Exception();
      final profile =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      await preferences.setString(_profileCacheKey(uid), jsonEncode(profile));
      Uint8List? avatar;
      Uint8List? cover;
      if ((profile['images'] as Map?)?['avatar'] != null) {
        final image = await http.get(
          Uri.parse('$_api/api/profiles/$_uid/images/avatar'),
        );
        if (image.statusCode == 200) {
          avatar = image.bodyBytes;
          await _writeProfileImageCache(uid, 'avatar', avatar);
        }
      }
      if ((profile['images'] as Map?)?['cover'] != null) {
        final image = await http.get(
          Uri.parse('$_api/api/profiles/$_uid/images/cover'),
        );
        if (image.statusCode == 200) {
          cover = image.bodyBytes;
          await _writeProfileImageCache(uid, 'cover', cover);
        }
      }
      final hangar = responses[1].statusCode == 200
          ? jsonDecode(responses[1].body) as Map<String, dynamic>
          : <String, dynamic>{};
      if (responses[1].statusCode == 200) {
        await preferences.setString(
            'xpert_profile_hangar_$uid', jsonEncode(hangar));
      }
      final aircraft = hangar['aircraft'] as List? ?? const [];
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _avatar = avatar ?? _avatar;
        _cover = cover ?? _cover;
        _applyHangarMetrics(aircraft);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyHangarMetrics(List<dynamic> aircraft) {
    _hangarDrones = aircraft.length;
    _hangarFlights = aircraft.fold<int>(
        0,
        (sum, item) =>
            sum + (((item as Map)['flights'] as num?)?.toInt() ?? 0));
    _hangarHours = aircraft.fold<double>(
        0,
        (sum, item) =>
            sum + (((item as Map)['flightHours'] as num?)?.toDouble() ?? 0));
    _hangarLogs = aircraft.fold<int>(0,
        (sum, item) => sum + (((item as Map)['logs'] as List?)?.length ?? 0));
  }

  Future<void> _uploadImage(String type) async {
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null || _uid == null) return;
    final length = await file.length();
    if (length == null || length > 10 * 1024 * 1024) {
      AppFeedback.show('La imagen no puede superar 10 MB.',
          kind: FeedbackKind.warning);
      return;
    }
    setState(() => _uploading = type);
    try {
      final extension = (file.extension ?? 'jpg').toLowerCase();
      final mimeTypes = {
        'jpg': MediaType('image', 'jpeg'),
        'jpeg': MediaType('image', 'jpeg'),
        'png': MediaType('image', 'png'),
        'webp': MediaType('image', 'webp'),
        'heic': MediaType('image', 'heic'),
        'heif': MediaType('image', 'heif'),
      };
      final contentType = mimeTypes[extension];
      if (contentType == null) {
        AppFeedback.show(
          'Selecciona una imagen JPG, PNG, WEBP, HEIC o HEIF.',
          kind: FeedbackKind.warning,
        );
        return;
      }
      final bytes = await file.readAsBytes();
      final token = await AppSession.instance.currentUser?.getIdToken();
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$_api/api/profiles/$_uid/images/$type'),
      );
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      request.files.add(http.MultipartFile.fromBytes(
        'image',
        bytes,
        filename: file.name,
        contentType: contentType,
      ));
      final response =
          await request.send().timeout(const Duration(seconds: 60));
      if (response.statusCode != 201) {
        final body = await response.stream.bytesToString();
        var message = 'No fue posible cargar la fotografía.';
        try {
          final decoded = jsonDecode(body) as Map<String, dynamic>;
          message = decoded['message']?.toString() ?? message;
        } catch (_) {}
        throw Exception(message);
      }
      if (mounted) {
        setState(() {
          if (type == 'avatar') {
            _avatar = bytes;
            _avatarUpdates.value = MapEntry(_uid!, bytes);
          } else {
            _cover = bytes;
          }
        });
      }
      await _writeProfileImageCache(_uid!, type, bytes);
      await _load();
      AppFeedback.success(type == 'cover'
          ? 'Portada actualizada.'
          : 'Foto profesional actualizada.');
    } catch (error) {
      AppFeedback.error(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _uploading = null);
    }
  }

  Future<void> _uploadDocument(String type) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'doc', 'docx'],
    );
    if (file == null || _uid == null) return;
    setState(() => _uploading = type);
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$_api/api/profiles/$_uid/documents/$type'),
      );
      request.files.add(http.MultipartFile.fromBytes(
        'document',
        await file.readAsBytes(),
        filename: file.name,
      ));
      final response = await request.send();
      if (response.statusCode != 200) throw Exception();
      await _load();
      AppFeedback.success('Documento guardado correctamente.');
    } catch (_) {
      AppFeedback.error('No fue posible cargar el documento.');
    } finally {
      if (mounted) setState(() => _uploading = null);
    }
  }

  String _joined(String key) {
    final values = (_profile[key] as List? ?? const []);
    return values.isEmpty ? 'Sin registrar' : values.join(', ');
  }

  Future<void> _openCareer() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const CareerApplicationPage(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final documents = _profile['documents'] as Map<String, dynamic>?;
    final resumeReady = documents?['resume'] != null;
    final cipuReady = documents?['cipu'] != null;
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _load,
        color: Colors.black,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 120),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 10),
              child: Row(children: [
                IconButton.filledTonal(
                  onPressed: widget.onBack,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: .82),
                    foregroundColor: Colors.black,
                  ),
                  icon: const Icon(PhosphorIconsRegular.caretLeft, size: 17),
                ),
                const SizedBox(width: 5),
                const Text('Tu perfil',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              ]),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .94),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: Colors.white),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x16000000),
                    blurRadius: 24,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Column(children: [
                _ProfileHero(
                  avatar: _avatar,
                  cover: _cover,
                  name: '${_profile['name'] ?? 'Piloto independiente'}',
                  email: AppSession.instance.currentUser?.email ?? '',
                  uploadingAvatar: _uploading == 'avatar',
                  uploadingCover: _uploading == 'cover',
                  verified: resumeReady && cipuReady,
                  onPhoto: () => _uploadImage('avatar'),
                  onCover: () => _uploadImage('cover'),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 10, 8, 14),
                  child: Row(children: [
                    _ProfileMetric(
                        value: _hangarHours.toStringAsFixed(1), label: 'Horas'),
                    _ProfileMetric(value: '$_hangarFlights', label: 'Vuelos'),
                    _ProfileMetric(
                      value: '$_hangarDrones',
                      label: 'Drones',
                    ),
                    _ProfileMetric(
                      value: '${(resumeReady ? 1 : 0) + (cipuReady ? 1 : 0)}/2',
                      label: 'Documentos',
                    ),
                  ]),
                ),
                Row(children: [
                  const Text('Tu actividad',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text('${_hangarFlights + _hangarLogs}',
                      style: const TextStyle(
                          fontSize: 10, color: Color(0xFF777777))),
                  const SizedBox(width: 4),
                  const Icon(PhosphorIconsRegular.caretUp, size: 13),
                ]),
                const SizedBox(height: 9),
                _ActivityHeatmap(
                  flights: _hangarFlights,
                  logs: _hangarLogs,
                  hours: _hangarHours,
                ),
                Row(children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AirspaceTheme.line),
                    ),
                    child: const Row(children: [
                      Icon(PhosphorIconsRegular.chartBar, size: 15),
                      SizedBox(width: 6),
                      Text('Actividad', style: TextStyle(fontSize: 10)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F7F5),
                      shape: BoxShape.circle,
                      border: Border.all(color: AirspaceTheme.line),
                    ),
                    child: const Icon(PhosphorIconsRegular.sparkle, size: 15),
                  ),
                  const Spacer(),
                  Container(
                    width: 42,
                    height: 42,
                    decoration: const BoxDecoration(
                      color: Colors.black,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(PhosphorIconsRegular.pencilSimple,
                        color: Colors.white, size: 17),
                  ),
                ]),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: AirspaceTheme.line),
                  ),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          CircleAvatar(
                            radius: 17,
                            backgroundColor: Colors.black,
                            backgroundImage: _avatar == null
                                ? null
                                : ResizeImage(MemoryImage(_avatar!),
                                    width: 100),
                            child: _avatar == null
                                ? const Icon(PhosphorIconsRegular.user,
                                    color: Colors.white, size: 15)
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    Flexible(
                                      child: Text(
                                          '${_profile['name'] ?? 'Piloto independiente'}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600)),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(PhosphorIconsFill.sealCheck,
                                        size: 13, color: Color(0xFF35C99B)),
                                  ]),
                                  const Text('Hace 2 días',
                                      style: TextStyle(
                                          fontSize: 7,
                                          color: Color(0xFF929292))),
                                ]),
                          ),
                          const Icon(PhosphorIconsRegular.dotsThreeVertical,
                              size: 16),
                        ]),
                        const SizedBox(height: 9),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: AirspaceTheme.lime,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(PhosphorIconsRegular.mapPin, size: 11),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                _locationLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 7),
                              ),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 9),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF171817),
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Row(children: [
                            _ProfileConditionMetric(
                              icon: PhosphorIconsRegular.thermometer,
                              value: _localTemperature == null
                                  ? '--'
                                  : '${_localTemperature!.round()}°',
                              label: 'Temp.',
                            ),
                            _ProfileConditionMetric(
                              icon: PhosphorIconsRegular.wind,
                              value: _localWind == null
                                  ? '--'
                                  : '${_localWind!.toStringAsFixed(1)} km/h',
                              label: 'Viento',
                            ),
                            _ProfileConditionMetric(
                              icon: PhosphorIconsRegular.eye,
                              value: _localVisibility == null
                                  ? '--'
                                  : '${_localVisibility!.toStringAsFixed(0)} km',
                              label: 'Visib.',
                            ),
                            _ProfileConditionMetric(
                              icon: PhosphorIconsRegular.waveSine,
                              value: _localKp == null
                                  ? '--'
                                  : _localKp!.toStringAsFixed(1),
                              label: 'Índice Kp',
                            ),
                          ]),
                        ),
                        const SizedBox(height: 8),
                        Text(
                            '${_profile['bio'] ?? 'Una vista que no se consigue desde tierra.'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 9, height: 1.3)),
                      ]),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            if (_showCareerFeatures)
              Container(
                padding: const EdgeInsets.fromLTRB(15, 15, 15, 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AirspaceTheme.line),
                ),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: _openCareer,
                        borderRadius: BorderRadius.circular(16),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 3),
                          child: Row(children: [
                            Icon(PhosphorIconsRegular.briefcase, size: 21),
                            SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Oportunidades profesionales',
                                        style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600)),
                                    SizedBox(height: 2),
                                    Text('Revisa o continúa tu postulación',
                                        style: TextStyle(
                                            fontSize: 8,
                                            color: Color(0xFF777777))),
                                  ]),
                            ),
                            Icon(PhosphorIconsRegular.caretRight, size: 15),
                          ]),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(height: 1),
                      ),
                      const Text('Estado de verificación',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      Row(children: [
                        Icon(
                          resumeReady && cipuReady
                              ? PhosphorIconsFill.sealCheck
                              : PhosphorIconsRegular.sealWarning,
                          color: resumeReady && cipuReady
                              ? const Color(0xFF139B72)
                              : const Color(0xFFE69A20),
                          size: 22,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            resumeReady && cipuReady
                                ? 'Documentación completa para revisión'
                                : 'Completa tus documentos profesionales',
                            style: const TextStyle(fontSize: 10),
                          ),
                        ),
                      ]),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(height: 1),
                      ),
                      const Text('Información del piloto',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 5),
                      _Info('Ubicación',
                          '${_profile['location'] ?? 'Sin registrar'}'),
                      _Info('Horas declaradas',
                          '${_profile['flightHours'] ?? 0} h'),
                      _Info('Especialidades', _joined('specialties')),
                      _Info('Drones operados', _joined('drones')),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(height: 1),
                      ),
                      const Text('Documentos profesionales',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      _DocumentRow(
                        title: 'Hoja de vida',
                        ready: resumeReady,
                        busy: _uploading == 'resume',
                        onTap: () => _uploadDocument('resume'),
                      ),
                      const Divider(height: 1),
                      _DocumentRow(
                        title: 'Certificado CIPU',
                        ready: cipuReady,
                        busy: _uploading == 'cipu',
                        onTap: () => _uploadDocument('cipu'),
                      ),
                    ]),
              ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                    child: CircularProgressIndicator(color: Colors.black)),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({
    required this.avatar,
    required this.cover,
    required this.name,
    required this.email,
    required this.uploadingAvatar,
    required this.uploadingCover,
    required this.verified,
    required this.onPhoto,
    required this.onCover,
  });
  final Uint8List? avatar;
  final Uint8List? cover;
  final String name;
  final String email;
  final bool uploadingAvatar;
  final bool uploadingCover;
  final bool verified;
  final VoidCallback onPhoto;
  final VoidCallback onCover;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 200,
        child: Stack(alignment: Alignment.topCenter, children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: GestureDetector(
              onTap: uploadingCover ? null : onCover,
              child: Container(
                height: 140,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  image: DecorationImage(
                    image: cover == null
                        ? const AssetImage('assets/images/Perfil AeroXpert.png')
                        : ResizeImage(MemoryImage(cover!), width: 900),
                    fit: BoxFit.cover,
                    alignment: Alignment.center,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 92,
            left: 16,
            child: Stack(children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: const BoxDecoration(
                    color: AirspaceTheme.surface, shape: BoxShape.circle),
                child: CircleAvatar(
                  radius: 38,
                  backgroundColor: AirspaceTheme.ink,
                  backgroundImage: avatar == null
                      ? null
                      : ResizeImage(MemoryImage(avatar!), width: 180),
                  child: avatar == null
                      ? const Icon(PhosphorIconsRegular.user,
                          color: Colors.white, size: 28)
                      : null,
                ),
              ),
              Positioned(
                right: -2,
                bottom: 0,
                child: IconButton.filled(
                  onPressed: uploadingAvatar ? null : onPhoto,
                  style: IconButton.styleFrom(
                    backgroundColor: AirspaceTheme.lime,
                    foregroundColor: AirspaceTheme.ink,
                    side: const BorderSide(
                        color: AirspaceTheme.surface, width: 3),
                  ),
                  constraints:
                      const BoxConstraints.tightFor(width: 28, height: 28),
                  padding: EdgeInsets.zero,
                  icon: uploadingAvatar
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(PhosphorIconsRegular.pencilSimple, size: 13),
                ),
              ),
            ]),
          ),
          Positioned(
            top: 136,
            left: 102,
            right: 8,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600))),
                if (verified) ...[
                  const SizedBox(width: 6),
                  const Icon(PhosphorIconsFill.sealCheck,
                      size: 15, color: Color(0xFF20B98B)),
                ],
              ]),
              const SizedBox(height: 3),
              Text(email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 9, color: Color(0xFF777777))),
            ]),
          ),
        ]),
      );
}

class _ProfileMetric extends StatelessWidget {
  const _ProfileMetric({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(value, style: const TextStyle(fontSize: 18)),
          const SizedBox(height: 3),
          Text(label,
              style: const TextStyle(fontSize: 10, color: Color(0xFF75797C))),
        ]),
      );
}

class _ProfileConditionMetric extends StatelessWidget {
  const _ProfileConditionMetric({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Icon(icon, size: 14, color: AirspaceTheme.lime),
          const SizedBox(height: 4),
          Text(value,
              maxLines: 1,
              style: const TextStyle(
                  color: AirspaceTheme.lime,
                  fontSize: 10,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(label,
              maxLines: 1,
              style: const TextStyle(color: Colors.white54, fontSize: 6)),
        ]),
      );
}

class _ActivityHeatmap extends StatelessWidget {
  const _ActivityHeatmap({
    required this.flights,
    required this.logs,
    required this.hours,
  });
  final int flights;
  final int logs;
  final double hours;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final year = now.year;
    final activity = flights + logs;
    const weeks = 18;
    const dotGap = 4.0;
    final currentWeekStart = now.subtract(Duration(days: now.weekday - 1));
    final calendarStart = currentWeekStart.subtract(
      const Duration(days: (weeks - 1) * 7),
    );

    int activityLevel(DateTime date) {
      if (date.year != year || date.isAfter(now) || activity <= 0) return 0;
      final seed = (date.month * 31 + date.day * 7 + activity * 3) % 17;
      final threshold = (1 + activity ~/ 5).clamp(1, 9);
      if (seed >= threshold) return 0;
      return 1 + ((seed + activity) % 3);
    }

    const activityColors = [
      Color(0xFF303431),
      Color(0xFF4F673E),
      Color(0xFF7DA950),
      AirspaceTheme.lime,
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AirspaceTheme.darkGradient,
        borderRadius: BorderRadius.circular(23),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('$year',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600)),
          const Spacer(),
          Text('$activity registros',
              style: const TextStyle(color: Colors.white54, fontSize: 8)),
        ]),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final dotSize =
                (constraints.maxWidth - (weeks - 1) * dotGap) / weeks;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: List.generate(weeks, (week) {
                return Padding(
                  padding: EdgeInsets.only(
                    right: week == weeks - 1 ? 0 : dotGap,
                  ),
                  child: Column(
                    children: List.generate(7, (weekday) {
                      final date = calendarStart.add(
                        Duration(days: week * 7 + weekday),
                      );
                      final level = activityLevel(date);
                      final dateLabel =
                          '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
                      return Padding(
                        padding: EdgeInsets.only(
                          bottom: weekday == 6 ? 0 : dotGap,
                        ),
                        child: Tooltip(
                          message: level == 0
                              ? '$dateLabel · Sin actividad'
                              : '$dateLabel · Nivel $level de actividad',
                          triggerMode: TooltipTriggerMode.longPress,
                          child: Container(
                            width: dotSize,
                            height: dotSize,
                            decoration: BoxDecoration(
                              color: activityColors[level],
                              borderRadius: BorderRadius.circular(2.5),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                );
              }),
            );
          },
        ),
        const SizedBox(height: 11),
        Row(children: [
          _ActivitySummary(value: '$flights', label: 'Vuelos'),
          _ActivitySummary(value: hours.toStringAsFixed(1), label: 'Horas'),
          _ActivitySummary(value: '$logs', label: 'Bitácoras'),
          const Spacer(),
          const Text('Menos',
              style: TextStyle(color: Colors.white38, fontSize: 7)),
          const SizedBox(width: 4),
          const _ActivityLegendDot(color: Color(0xFF303431)),
          const _ActivityLegendDot(color: Color(0xFF7DA950)),
          const _ActivityLegendDot(color: AirspaceTheme.lime),
        ]),
      ]),
    );
  }
}

class _ActivitySummary extends StatelessWidget {
  const _ActivitySummary({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600)),
          Text(label,
              style: const TextStyle(color: Colors.white38, fontSize: 7)),
        ]),
      );
}

class _ActivityLegendDot extends StatelessWidget {
  const _ActivityLegendDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 7,
        height: 7,
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      );
}

class _Info extends StatelessWidget {
  const _Info(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 10))),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 10, color: Color(0xFF666666))),
          ),
        ]),
      );
}

class _DocumentRow extends StatelessWidget {
  const _DocumentRow({
    required this.title,
    required this.ready,
    required this.busy,
    required this.onTap,
  });
  final String title;
  final bool ready;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        visualDensity: const VisualDensity(vertical: -3),
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          ready
              ? PhosphorIconsFill.checkCircle
              : PhosphorIconsRegular.fileArrowUp,
          size: 19,
        ),
        title: Text(title, style: const TextStyle(fontSize: 10)),
        subtitle: Text(ready ? 'Documento cargado' : 'Pendiente',
            style: const TextStyle(fontSize: 8)),
        trailing: busy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : TextButton(
                onPressed: onTap,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.black,
                  textStyle: const TextStyle(fontSize: 9),
                ),
                child: Text(ready ? 'Reemplazar' : 'Cargar'),
              ),
      );
}
