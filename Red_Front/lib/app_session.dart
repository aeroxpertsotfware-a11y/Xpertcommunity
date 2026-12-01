import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const _apiBaseUrl = String.fromEnvironment('API_BASE_URL',
    defaultValue: 'https://xpertcommunity-production.up.railway.app');

class SessionException implements Exception {
  const SessionException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

class AppSessionUser {
  AppSessionUser({required this.uid, required this.email, this.displayName});
  final String uid;
  final String email;
  String? displayName;
  String? get photoURL => null;
  Future<String?> getIdToken() async => AppSession.instance.token;
  Future<void> reload() async {}
  Future<void> updateDisplayName(String value) async => displayName = value;

  Map<String, dynamic> toJson() =>
      {'uid': uid, 'email': email, 'displayName': displayName};
  factory AppSessionUser.fromJson(Map<String, dynamic> json) => AppSessionUser(
      uid: '${json['uid'] ?? ''}',
      email: '${json['email'] ?? ''}',
      displayName: json['displayName']?.toString());
}

class SessionCredential {
  const SessionCredential(this.user);
  final AppSessionUser user;
}

class AppSession {
  AppSession._();
  static final instance = AppSession._();
  static const _tokenKey = 'auth_token';
  static const _userKey = 'auth_user';
  final _changes = StreamController<AppSessionUser?>.broadcast();
  AppSessionUser? currentUser;
  String? token;

  Stream<AppSessionUser?> authStateChanges() async* {
    yield currentUser;
    yield* _changes.stream;
  }

  Future<void> initialize() async {
    final preferences = await SharedPreferences.getInstance();
    token = preferences.getString(_tokenKey);
    final raw = preferences.getString(_userKey);
    if (token != null && raw != null) {
      try {
        currentUser =
            AppSessionUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        await signOut();
      }
    }
  }

  Future<SessionCredential> signInWithEmailAndPassword(
      {required String email, required String password}) async {
    return _authenticate(
        '/api/auth/login', {'email': email, 'password': password});
  }

  Future<SessionCredential> createUserWithEmailAndPassword(
      {required String email,
      required String password,
      required String name}) async {
    return _authenticate('/api/auth/register',
        {'email': email, 'password': password, 'name': name});
  }

  Future<SessionCredential> _authenticate(
      String path, Map<String, dynamic> payload) async {
    final response = await http.post(Uri.parse('$_apiBaseUrl$path'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode(payload));
    Map<String, dynamic> body = {};
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {}
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SessionException(
          response.statusCode == 401 ? 'invalid-credential' : 'auth-error',
          body['message']?.toString() ?? 'No fue posible iniciar sesión.');
    }
    token = body['token']?.toString();
    currentUser = AppSessionUser.fromJson(body['user'] as Map<String, dynamic>);
    await _persist();
    _changes.add(currentUser);
    return SessionCredential(currentUser!);
  }

  Future<void> _persist() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_tokenKey, token!);
    await preferences.setString(_userKey, jsonEncode(currentUser!.toJson()));
  }

  Future<void> signOut() async {
    token = null;
    currentUser = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_tokenKey);
    await preferences.remove(_userKey);
    _changes.add(null);
  }
}
