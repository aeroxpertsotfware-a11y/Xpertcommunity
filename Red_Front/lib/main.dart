import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_icons_flutter/solar_icons_flutter.dart';
import 'package:toastification/toastification.dart';

import 'airspace_theme.dart';
import 'app_feedback.dart';
import 'app_session.dart';
import 'independent_pilot_home.dart';

const accent = Color(0xFFC6FF13);
const apiBaseUrl = String.fromEnvironment('API_BASE_URL',
    defaultValue: 'https://xpertcommunity-production.up.railway.app');
final registrationFlow = ValueNotifier<bool>(false);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final initialization = _initializeApplication();
  runApp(ToastificationWrapper(
      child: XpertCommunityApp(initialization: initialization)));
}

Future<void> _initializeApplication() async {
  await AppSession.instance.initialize();
  final preferences = await SharedPreferences.getInstance();
  if (!(preferences.getBool('keep_session') ?? true)) {
    await AppSession.instance.signOut();
  }
}

class XpertCommunityApp extends StatelessWidget {
  const XpertCommunityApp({super.key, this.testHome, this.initialization});
  final Widget? testHome;
  final Future<void>? initialization;
  @override
  Widget build(BuildContext context) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Xpert Community',
      theme: AirspaceTheme.data(),
      home: testHome ?? _StartupGate(initialization: initialization));
}

class _StartupGate extends StatelessWidget {
  const _StartupGate({required this.initialization});

  final Future<void>? initialization;

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
      future: initialization,
      builder: (_, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
              backgroundColor: Colors.white,
              body: Center(
                  child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 42),
                      child: Image(
                          image: AssetImage('assets/images/AeroXper.png.png'),
                          width: 320,
                          fit: BoxFit.contain))));
        }
        return const _AuthGate();
      });
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
      valueListenable: registrationFlow,
      builder: (_, registering, __) => StreamBuilder<AppSessionUser?>(
          stream: AppSession.instance.authStateChanges(),
          builder: (_, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                  body:
                      Center(child: CircularProgressIndicator(color: accent)));
            }
            final user = snapshot.data;
            return user == null || registering
                ? const LoginPage()
                : IndependentPilotHomePage(key: ValueKey(user.uid));
          }));
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool hidden = true, loading = false, registering = false, rememberMe = true;
  String? successfulName;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> login() async {
    FocusScope.of(context).unfocus();
    if (email.text.trim().isEmpty || password.text.isEmpty) {
      AppFeedback.show('Ingresa tu correo y contraseña.',
          kind: FeedbackKind.warning);
      return;
    }
    setState(() => loading = true);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool('keep_session', rememberMe);
      await AppSession.instance.signInWithEmailAndPassword(
          email: email.text.trim(), password: password.text);
    } on SessionException catch (e) {
      AppFeedback.error(authMessage(e.code),
          title: 'No pudimos iniciar sesión');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> resetPassword() async {
    await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            PasswordRecoveryDialog(initialEmail: email.text.trim()));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor: const Color(0xFF071726),
      body: Stack(fit: StackFit.expand, children: [
        Image.asset('assets/images/LoginXpert.png',
            fit: BoxFit.cover, alignment: Alignment.topCenter),
        SafeArea(child: LayoutBuilder(builder: (_, constraints) {
          return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(28, 12, 28, 38),
              child: ConstrainedBox(
                  constraints:
                      BoxConstraints(minHeight: constraints.maxHeight - 50),
                  child: Column(children: [
                    SizedBox(height: constraints.maxWidth * 1.05),
                    ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 430),
                        child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 250),
                            child: successfulName != null
                                ? RegistrationSuccess(
                                    key: const ValueKey('success'),
                                    name: successfulName!,
                                    onContinue: () {
                                      registrationFlow.value = false;
                                    })
                                : registering
                                    ? RegisterForm(
                                        key: const ValueKey('register'),
                                        onSuccess: (name) => setState(() {
                                              successfulName = name;
                                            }),
                                        onLogin: () => setState(() {
                                              registrationFlow.value = false;
                                              registering = false;
                                              password.clear();
                                            }))
                                    : loginForm()))
                  ])));
        }))
      ]));

  Widget loginForm() => AutofillGroup(
      key: const ValueKey('login'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AuthField(
            controller: email,
            hint: 'Correo electrónico',
            icon: SolarIconsBoldDuotone.letter,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email]),
        const SizedBox(height: 14),
        AuthField(
            controller: password,
            hint: 'Contraseña',
            icon: SolarIconsBoldDuotone.lockKeyhole,
            obscureText: hidden,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => login(),
            suffix: visibilityButton(
                hidden, () => setState(() => hidden = !hidden))),
        const SizedBox(height: 8),
        Row(children: [
          SizedBox(
              width: 26,
              height: 26,
              child: Checkbox(
                  value: rememberMe,
                  onChanged: (value) =>
                      setState(() => rememberMe = value ?? false),
                  activeColor: accent,
                  checkColor: const Color(0xFF071726),
                  side: const BorderSide(color: accent, width: 1.5),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5)))),
          const SizedBox(width: 7),
          const Expanded(
              child: Text('Mantener sesión iniciada',
                  style: TextStyle(color: Color(0xFFD2DAE4), fontSize: 12))),
          TextButton(
              onPressed: resetPassword,
              style: TextButton.styleFrom(
                  foregroundColor: accent,
                  padding: const EdgeInsets.symmetric(horizontal: 4)),
              child: const Text('¿Olvidaste tu contraseña?',
                  style: TextStyle(
                      color: accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w700)))
        ]),
        const SizedBox(height: 8),
        PrimaryButton(label: 'Iniciar sesión', loading: loading, onTap: login),
        const SizedBox(height: 18),
        Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('¿Aún no tienes cuenta?',
                  style: TextStyle(color: Color(0xFFC7D0DC))),
              TextButton(
                  onPressed: () => setState(() => registering = true),
                  style: TextButton.styleFrom(foregroundColor: accent),
                  child: const Text('Crear cuenta',
                      style: TextStyle(
                          color: accent, fontWeight: FontWeight.w700)))
            ])
      ]));
}

class PasswordRecoveryDialog extends StatefulWidget {
  const PasswordRecoveryDialog({super.key, required this.initialEmail});
  final String initialEmail;

  @override
  State<PasswordRecoveryDialog> createState() => _PasswordRecoveryDialogState();
}

class _PasswordRecoveryDialogState extends State<PasswordRecoveryDialog> {
  late final TextEditingController email;
  final code = TextEditingController();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  int step = 0;
  bool loading = false, hidden = true, confirmationHidden = true;
  String resetToken = '';

  @override
  void initState() {
    super.initState();
    email = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    email.dispose();
    code.dispose();
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  String responseMessage(http.Response response, String fallback) {
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['message']?.toString() ?? fallback;
    } catch (_) {
      return fallback;
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (loading) return;
    setState(() => loading = true);
    try {
      await action();
    } catch (error) {
      AppFeedback.error(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> requestCode() async {
    final address = email.text.trim();
    if (address.isEmpty || !address.contains('@')) {
      AppFeedback.show('Escribe un correo electrónico válido.',
          kind: FeedbackKind.warning);
      return;
    }
    await run(() async {
      final response = await http
          .post(
            Uri.parse('$apiBaseUrl/api/auth/password/request'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'email': address}),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 202) {
        throw Exception(
            responseMessage(response, 'No pudimos enviar el código.'));
      }
      if (mounted) setState(() => step = 1);
      AppFeedback.success('Si el correo está registrado, recibirás un código.');
    });
  }

  Future<void> verifyCode() async {
    if (!RegExp(r'^\d{6}$').hasMatch(code.text.trim())) {
      AppFeedback.show('El código debe tener 6 dígitos.',
          kind: FeedbackKind.warning);
      return;
    }
    await run(() async {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/auth/password/verify'),
        headers: {'content-type': 'application/json'},
        body:
            jsonEncode({'email': email.text.trim(), 'code': code.text.trim()}),
      );
      if (response.statusCode != 200) {
        throw Exception(responseMessage(response, 'El código no es válido.'));
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      resetToken = body['resetToken']?.toString() ?? '';
      if (resetToken.isEmpty) throw Exception('No pudimos validar el código.');
      if (mounted) setState(() => step = 2);
    });
  }

  Future<void> changePassword() async {
    if (password.text.length < 8) {
      AppFeedback.show('Usa una contraseña de al menos 8 caracteres.',
          kind: FeedbackKind.warning);
      return;
    }
    if (password.text != confirmation.text) {
      AppFeedback.show('Las contraseñas no coinciden.',
          kind: FeedbackKind.warning);
      return;
    }
    await run(() async {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/auth/password/reset'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({
          'email': email.text.trim(),
          'resetToken': resetToken,
          'password': password.text
        }),
      );
      if (response.statusCode != 204) {
        throw Exception(
            responseMessage(response, 'No pudimos cambiar la contraseña.'));
      }
      if (mounted) Navigator.of(context).pop();
      AppFeedback.success('Contraseña actualizada. Ya puedes iniciar sesión.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'Recuperar contraseña',
      'Verifica tu correo',
      'Nueva contraseña'
    ];
    return Dialog(
      backgroundColor: const Color(0xFF0C1D2A),
      insetPadding: const EdgeInsets.symmetric(horizontal: 22),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                    color: accent.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(14)),
                child: SolarDuotoneIcon(SolarIconsBoldDuotone.lockKeyhole,
                    color: accent, secondaryColor: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                  child: Text(titles[step],
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800))),
              IconButton(
                  onPressed: loading ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: Colors.white70)),
            ]),
            const SizedBox(height: 12),
            Text(
              step == 0
                  ? 'Te enviaremos un código de 6 dígitos al correo registrado.'
                  : step == 1
                      ? 'Escribe el código que enviamos. Vence en 10 minutos.'
                      : 'Crea una contraseña segura para tu cuenta.',
              style: const TextStyle(color: Color(0xFFBFC9D5)),
            ),
            const SizedBox(height: 20),
            if (step == 0)
              AuthField(
                  controller: email,
                  hint: 'Correo electrónico',
                  icon: SolarIconsBoldDuotone.letter,
                  keyboardType: TextInputType.emailAddress),
            if (step == 1) ...[
              AuthField(
                  controller: code,
                  hint: 'Código de 6 dígitos',
                  icon: SolarIconsBoldDuotone.shieldCheck,
                  keyboardType: TextInputType.number),
              Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                      onPressed: loading ? null : requestCode,
                      child: const Text('Reenviar código',
                          style: TextStyle(color: accent)))),
            ],
            if (step == 2) ...[
              AuthField(
                  controller: password,
                  hint: 'Nueva contraseña',
                  icon: SolarIconsBoldDuotone.lockKeyhole,
                  obscureText: hidden,
                  suffix: visibilityButton(
                      hidden, () => setState(() => hidden = !hidden))),
              const SizedBox(height: 12),
              AuthField(
                  controller: confirmation,
                  hint: 'Confirmar contraseña',
                  icon: SolarIconsBoldDuotone.lockKeyhole,
                  obscureText: confirmationHidden,
                  suffix: visibilityButton(
                      confirmationHidden,
                      () => setState(
                          () => confirmationHidden = !confirmationHidden))),
            ],
            const SizedBox(height: 20),
            PrimaryButton(
              label: step == 0
                  ? 'Enviar código'
                  : step == 1
                      ? 'Verificar código'
                      : 'Cambiar contraseña',
              loading: loading,
              onTap: step == 0
                  ? requestCode
                  : step == 1
                      ? verifyCode
                      : changePassword,
            ),
          ]),
        ),
      ),
    );
  }
}

class RegisterForm extends StatefulWidget {
  const RegisterForm(
      {super.key, required this.onLogin, required this.onSuccess});
  final VoidCallback onLogin;
  final ValueChanged<String> onSuccess;
  @override
  State<RegisterForm> createState() => _RegisterFormState();
}

class _RegisterFormState extends State<RegisterForm> {
  final name = TextEditingController();
  final email = TextEditingController();
  final phone = TextEditingController();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  bool hidden = true,
      confirmationHidden = true,
      accepted = false,
      loading = false;

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    phone.dispose();
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> register() async {
    FocusScope.of(context).unfocus();
    if ([name, email, phone, password, confirmation]
        .any((value) => value.text.trim().isEmpty)) {
      AppFeedback.show('Completa todos los campos.',
          kind: FeedbackKind.warning);
      return;
    }
    if (password.text != confirmation.text) {
      AppFeedback.show('Las contraseñas no coinciden.',
          kind: FeedbackKind.warning);
      return;
    }
    if (!accepted) {
      AppFeedback.show(
          'Debes aceptar los términos y la política de privacidad.',
          kind: FeedbackKind.warning);
      return;
    }
    setState(() => loading = true);
    registrationFlow.value = true;
    try {
      var user = AppSession.instance.currentUser;
      if (user == null || user.email != email.text.trim()) {
        final result = await AppSession.instance.createUserWithEmailAndPassword(
            email: email.text.trim(),
            password: password.text,
            name: name.text.trim());
        user = result.user;
      }
      await user.updateDisplayName(name.text.trim());
      final token = await user.getIdToken();
      final profileResponse = await http.put(
        Uri.parse('$apiBaseUrl/api/profiles/${user.uid}'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'name': name.text.trim(),
          'email': email.text.trim(),
          'phone': phone.text.trim(),
          'username': email.text.trim().split('@').first,
          'bio': '',
          'location': 'Colombia',
          'flightHours': 0,
          'specialties': <String>[],
          'drones': <String>[],
        }),
      );
      if (profileResponse.statusCode < 200 ||
          profileResponse.statusCode >= 300) {
        throw const ProfileCreationException();
      }
      await user.reload();
      if (mounted) widget.onSuccess(name.text.trim());
    } on SessionException catch (e) {
      if (AppSession.instance.currentUser == null) {
        registrationFlow.value = false;
      }
      AppFeedback.error(authMessage(e.code),
          title: 'No pudimos crear la cuenta');
    } on ProfileCreationException {
      AppFeedback.error(
          'La cuenta se creó, pero no fue posible guardar el perfil. Intenta iniciar sesión nuevamente.',
          title: 'Perfil pendiente de sincronizar');
    } on Exception {
      AppFeedback.error(
          'La cuenta se creó, pero no fue posible conectar con la base de datos.',
          title: 'Perfil pendiente de sincronizar');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AutofillGroup(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Crear cuenta',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: Colors.white,
                fontSize: 29,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text('Regístrate y únete a la comunidad UAS',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFFD2DAE4), fontSize: 16)),
        const SizedBox(height: 20),
        AuthField(
            controller: name,
            hint: 'Nombre completo',
            icon: SolarIconsBoldDuotone.userRounded,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name]),
        const SizedBox(height: 11),
        AuthField(
            controller: email,
            hint: 'Correo electrónico',
            icon: SolarIconsBoldDuotone.letter,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email]),
        const SizedBox(height: 11),
        AuthField(
            controller: phone,
            hint: 'Número de celular',
            icon: SolarIconsBoldDuotone.phoneCallingRounded,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber]),
        const SizedBox(height: 11),
        AuthField(
            controller: password,
            hint: 'Contraseña',
            icon: SolarIconsBoldDuotone.lockKeyhole,
            obscureText: hidden,
            autofillHints: const [AutofillHints.newPassword],
            suffix: visibilityButton(
                hidden, () => setState(() => hidden = !hidden))),
        const SizedBox(height: 11),
        AuthField(
            controller: confirmation,
            hint: 'Confirmar contraseña',
            icon: SolarIconsBoldDuotone.lockPassword,
            obscureText: confirmationHidden,
            onSubmitted: (_) => register(),
            suffix: visibilityButton(
                confirmationHidden,
                () =>
                    setState(() => confirmationHidden = !confirmationHidden))),
        const SizedBox(height: 12),
        InkWell(
            onTap: () => setState(() => accepted = !accepted),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  width: 28,
                  height: 28,
                  child: Checkbox(
                      value: accepted,
                      onChanged: (value) =>
                          setState(() => accepted = value ?? false),
                      activeColor: accent,
                      checkColor: const Color(0xFF071726),
                      side: const BorderSide(color: accent, width: 1.5))),
              const SizedBox(width: 9),
              const Expanded(
                  child: Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: 'Acepto los '),
                            TextSpan(
                                text: 'Términos y condiciones',
                                style: TextStyle(color: accent)),
                            TextSpan(text: ' y la '),
                            TextSpan(
                                text: 'Política de privacidad',
                                style: TextStyle(color: accent))
                          ]),
                          style: TextStyle(
                              color: Color(0xFFD2DAE4), fontSize: 13))))
            ])),
        const SizedBox(height: 15),
        PrimaryButton(label: 'Crear cuenta', loading: loading, onTap: register),
        const SizedBox(height: 12),
        Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('¿Ya tienes una cuenta?',
                  style: TextStyle(color: Color(0xFFC7D0DC))),
              TextButton(
                  onPressed: widget.onLogin,
                  child: const Text('Iniciar sesión'))
            ])
      ]));
}

class RegistrationSuccess extends StatelessWidget {
  const RegistrationSuccess(
      {super.key, required this.name, required this.onContinue});

  final String name;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) => Semantics(
      label: 'Cuenta creada para $name',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(
            child: Container(
                width: 78,
                height: 78,
                decoration: const BoxDecoration(
                    color: Color(0xFF3E5C30), shape: BoxShape.circle),
                padding: const EdgeInsets.all(10),
                child: Container(
                    decoration: const BoxDecoration(
                        color: accent, shape: BoxShape.circle),
                    child: const SolarDuotoneIcon(
                        SolarIconsBoldDuotone.checkCircle,
                        color: Color(0xFF10202B),
                        secondaryColor: Color(0xFF536D22),
                        size: 42)))),
        const SizedBox(height: 24),
        const Text('¡Cuenta creada con éxito!',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 18),
        const Text.rich(
            TextSpan(children: [
              TextSpan(text: 'Bienvenido a Xpert'),
              TextSpan(text: 'Community', style: TextStyle(color: accent))
            ]),
            textAlign: TextAlign.center,
            style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 22),
        const Text(
            'Ya eres parte de nuestra comunidad de profesionales UAS.\nPrepárate para gestionar tus vuelos, conectar con otros pilotos y llevar tus operaciones al siguiente nivel.',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: Color(0xFFD2DAE4), fontSize: 15, height: 1.55)),
        const SizedBox(height: 24),
        PrimaryButton(
            label: 'Comenzar mi experiencia',
            loading: false,
            onTap: onContinue),
        const SizedBox(height: 10),
        const Text('Tu próxima misión comienza aquí.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFFB9C3CE), fontSize: 13))
      ]));
}

class ProfileCreationException implements Exception {
  const ProfileCreationException();
}

Widget visibilityButton(bool hidden, VoidCallback onTap) => IconButton(
    color: const Color(0xFFD9E1EB),
    onPressed: onTap,
    icon: SolarDuotoneIcon(
        hidden ? SolarIconsBoldDuotone.eyeClosed : SolarIconsBoldDuotone.eye));

class AuthField extends StatelessWidget {
  const AuthField(
      {super.key,
      required this.controller,
      required this.hint,
      required this.icon,
      this.keyboardType,
      this.obscureText = false,
      this.autofillHints,
      this.textCapitalization = TextCapitalization.none,
      this.suffix,
      this.onSubmitted});
  final TextEditingController controller;
  final String hint;
  final SolarDuotoneIconData icon;
  final TextInputType? keyboardType;
  final bool obscureText;
  final Iterable<String>? autofillHints;
  final TextCapitalization textCapitalization;
  final Widget? suffix;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      autofillHints: autofillHints,
      textCapitalization: textCapitalization,
      onSubmitted: onSubmitted,
      cursorColor: accent,
      style: const TextStyle(color: Colors.white, fontSize: 16),
      decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(
              color: Color(0xFFD5DDE7), fontWeight: FontWeight.w500),
          prefixIcon: SolarDuotoneIcon(icon,
              color: Colors.white,
              secondaryColor: const Color(0xFF8DA2B4),
              size: 23),
          suffixIcon: suffix,
          filled: true,
          fillColor: const Color(0xE6111E2A),
          contentPadding: const EdgeInsets.symmetric(vertical: 17),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide:
                  const BorderSide(color: Color(0xFFB8C3CE), width: 1.2)),
          disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: const BorderSide(color: Color(0xFF667482))),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: const BorderSide(color: accent, width: 2))));
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton(
      {super.key,
      required this.label,
      required this.loading,
      required this.onTap});
  final String label;
  final bool loading;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => FilledButton(
      onPressed: loading ? null : onTap,
      style: FilledButton.styleFrom(
          backgroundColor: accent,
          disabledBackgroundColor: const Color(0xFF86A936),
          foregroundColor: const Color(0xFF07121C),
          minimumSize: const Size.fromHeight(58),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(30))),
      child: loading
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(
                  color: Color(0xFF07121C), strokeWidth: 2.4))
          : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(label,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(width: 16),
              const SolarDuotoneIcon(SolarIconsBoldDuotone.arrowRight,
                  color: Color(0xFF07121C), size: 24)
            ]));
}

String authMessage(String code) => switch (code) {
      'invalid-credential' => 'El correo o la contraseña no son correctos.',
      'email-already-in-use' => 'Este correo ya tiene una cuenta.',
      'invalid-email' => 'El correo electrónico no es válido.',
      'weak-password' => 'La contraseña debe tener al menos 6 caracteres.',
      'network-request-failed' => 'Revisa tu conexión a internet.',
      'too-many-requests' => 'Espera un momento antes de volver a intentarlo.',
      _ => 'Ocurrió un problema. Inténtalo nuevamente.'
    };
