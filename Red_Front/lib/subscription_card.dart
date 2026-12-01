import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_feedback.dart';
import 'app_session.dart';

const _api = String.fromEnvironment('API_BASE_URL',
    defaultValue: 'https://xpertcommunity-production.up.railway.app');

class SubscriptionCard extends StatefulWidget {
  const SubscriptionCard({super.key});
  @override
  State<SubscriptionCard> createState() => _SubscriptionCardState();
}

class _SubscriptionCardState extends State<SubscriptionCard>
    with WidgetsBindingObserver {
  Map<String, dynamic>? subscription;
  List<dynamic> payments = const [];
  String billingMode = 'disabled';
  bool loading = true, acting = false;

  Map<String, String> get headers => {
        'Authorization': 'Bearer ${AppSession.instance.token}',
        'Content-Type': 'application/json'
      };
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    try {
      final response = await http
          .get(Uri.parse('$_api/api/billing/subscription'), headers: headers);
      if (response.statusCode == 200 && mounted) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        setState(() {
          subscription = body['subscription'] as Map<String, dynamic>?;
          payments = body['payments'] as List? ?? const [];
          billingMode = '${body['billingMode'] ?? 'disabled'}';
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _subscribe() async {
    setState(() => acting = true);
    try {
      final response = await http.post(
          Uri.parse('$_api/api/billing/checkout-session'),
          headers: headers);
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 201) {
        throw Exception(body['message'] ?? 'No fue posible iniciar el pago.');
      }
      final opened = await launchUrl(Uri.parse('${body['url']}'),
          mode: LaunchMode.externalApplication);
      if (!opened) throw Exception('No fue posible abrir Wompi.');
    } catch (e) {
      AppFeedback.error(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => acting = false);
    }
  }

  Future<void> _changeRenewal(bool resume) async {
    setState(() => acting = true);
    try {
      final response = await http.post(
          Uri.parse('$_api/api/billing/${resume ? 'resume' : 'cancel'}'),
          headers: headers);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        throw Exception(
            body['message'] ?? 'No fue posible actualizar la suscripción.');
      }
      await _load();
      AppFeedback.success(
          resume ? 'Renovación reactivada.' : 'La renovación fue cancelada.');
    } catch (e) {
      AppFeedback.error(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => acting = false);
    }
  }

  String _date(dynamic value) {
    final date = DateTime.tryParse('$value')?.toLocal();
    if (date == null) return 'Pendiente';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const SizedBox(
          height: 90, child: Center(child: CircularProgressIndicator()));
    }
    final status = '${subscription?['status'] ?? 'inactive'}';
    final active = ['active', 'past_due', 'pending'].contains(status);
    final canceled = subscription?['cancelAtPeriodEnd'] == true;
    final disabled = billingMode == 'disabled';
    final sandbox = billingMode == 'sandbox';
    final labels = {
      'active': 'Activa',
      'past_due': 'Pago pendiente',
      'pending': 'Confirmando pago',
      'inactive': 'Sin suscripción'
    };
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
          color: const Color(0xFF101C25),
          borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(PhosphorIconsRegular.crown, color: Color(0xFFC6FF13)),
          const SizedBox(width: 9),
          const Expanded(
              child: Text('XpertCommunity Piloto',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w600))),
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                  color: const Color(0xFFC6FF13),
                  borderRadius: BorderRadius.circular(12)),
              child: Text(labels[status] ?? status,
                  style: const TextStyle(fontSize: 10)))
        ]),
        if (disabled || sandbox) ...[
          const SizedBox(height: 9),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
                color: disabled
                    ? const Color(0xFF27343D)
                    : const Color(0xFF4B3B12),
                borderRadius: BorderRadius.circular(10)),
            child: Text(
                disabled
                    ? 'Próximamente · No se realizarán cobros'
                    : 'Modo de prueba · Ningún cobro es real',
                style: const TextStyle(color: Colors.white, fontSize: 11)),
          ),
        ],
        const SizedBox(height: 10),
        const Text(r'$7.500 COP / mes',
            style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w700)),
        if (active)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  canceled
                      ? 'Disponible hasta ${_date(subscription?['currentPeriodEnd'])}; no se renovará.'
                      : 'Próxima renovación: ${_date(subscription?['nextBillingAt'])}',
                  style:
                      const TextStyle(color: Color(0xFFB9C4CC), fontSize: 12))),
        if (payments.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                  'Último pago: ${payments.first['status']} · ${_date(payments.first['createdAt'])}',
                  style:
                      const TextStyle(color: Color(0xFF8F9DA7), fontSize: 11))),
        const SizedBox(height: 14),
        SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: acting
                  ? null
                  : disabled
                      ? null
                      : active
                          ? () => _changeRenewal(canceled)
                          : _subscribe,
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFC6FF13),
                  foregroundColor: Colors.black),
              child: acting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(disabled
                      ? 'Suscripciones próximamente'
                      : active
                          ? (canceled
                              ? 'Reactivar renovación'
                              : 'Cancelar renovación')
                          : sandbox
                              ? 'Probar suscripción con Wompi'
                              : 'Suscribirme con Wompi'),
            )),
        if (!active)
          const Text(
              'El pago se procesa de forma segura en Wompi. No guardamos los datos de tu tarjeta.',
              style: TextStyle(
                  color: Color(0xFF8F9DA7), fontSize: 10, height: 1.4)),
      ]),
    );
  }
}
