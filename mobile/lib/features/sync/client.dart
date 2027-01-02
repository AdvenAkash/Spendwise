import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'store.dart';
import '../../core/database/cipher.dart' show ledgerVault;

const endpoint = String.fromEnvironment(
  'SPENDWISE_API_URL',
  defaultValue: kDebugMode ? 'http://127.0.0.1:8000/api/v1' : '',
);
bool get configured {
  final uri = Uri.tryParse(endpoint);
  return uri != null &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !uri.hasQuery &&
      !uri.hasFragment &&
      (uri.scheme == 'https' ||
          kDebugMode &&
              uri.scheme == 'http' &&
              ['127.0.0.1', 'localhost'].contains(uri.host));
}

class SyncClient {
  SyncClient(this.store, {this.vault = ledgerVault, this.profile = ''});
  final SyncStore store;
  final FlutterSecureStorage vault;
  static const key = 'spendwise.session';
  final String profile;
  String get sessionKey => profile.isEmpty ? key : '$key.$profile';
  late final http = Dio(
    BaseOptions(
      baseUrl: '$endpoint/',
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 25),
      sendTimeout: const Duration(seconds: 20),
      followRedirects: false,
    ),
  );
  Json? _session;
  bool get signedIn => _session != null;
  String? get email => _session?['email'];
  Future<void> resume() async {
    if (!configured) return;
    final state = await store.state();
    if (state == null) return;
    final saved = await vault.read(key: sessionKey);
    if (saved == null) return;
    final Json data = jsonDecode(saved);
    if (data['owner'] == state['owner'] && data['server'] == endpoint) {
      _session = data;
    }
  }

  Future<void> _save(Json data) async {
    await vault.write(key: sessionKey, value: jsonEncode(data));
    _session = data;
  }

  Options _auth(Json pair) =>
      Options(headers: {'Authorization': "Bearer ${pair['access_token']}"});
  Future<void> connect(String email, String password, String? name) async {
    if (!configured) {
      throw const FormatException('Cloud service unavailable in this build.');
    }
    final Json tokens = (await http.post(
      name == null ? 'auth/login' : 'auth/register',
      data: {'email': email, 'password': password, 'display_name': ?name},
    )).data;
    final Json user = (await http.get('users/me', options: _auth(tokens))).data;
    final owner = "$endpoint/${user['id']}";
    await store.bind(owner);
    await _save({
      ...tokens,
      'email': user['email'],
      'server': endpoint,
      'owner': owner,
    });
  }

  Json get _refresh => {'refresh_token': _session!['refresh_token']};
  Future<void> disconnect() async {
    final data = _refresh;
    await vault.delete(key: sessionKey);
    _session = null;
    try {
      await http.post('auth/logout', data: data);
    } on DioException {
      throw const FormatException(
        'Signed out locally. The server could not confirm revocation.',
      );
    }
  }

  Future<Json> _call(String path, [Json? data]) async {
    Future<Json> send() async => (await http.request(
      path,
      data: data,
      options: _auth(_session!)..method = data == null ? 'GET' : 'POST',
    )).data;
    try {
      return await send();
    } on DioException catch (e) {
      if (e.response?.statusCode != 401) rethrow;
      try {
        final Json pair = (await http.post(
          'auth/refresh',
          data: _refresh,
        )).data;
        await _save({..._session!, ...pair});
      } on DioException catch (e) {
        if (e.response?.statusCode != 401) rethrow;
        _session = null;
        await vault.delete(key: sessionKey);
        throw const FormatException(
          'Session expired. Sign in again to resume.',
        );
      }
      return send();
    }
  }

  Future<void> _pull() async {
    while (true) {
      final cursor = (await store.state())!['cursor'];
      final page = await _call('sync/pull?cursor=$cursor');
      if ((page['changes'] as List).isNotEmpty) await store.receive(page);
      if (page['has_more'] != true) return;
    }
  }

  Future<void> _push(List<Json> items) async {
    final reply = await _call('sync/push', {
      'operations': [for (final item in items) item['wire']],
    });
    await store.acknowledge(items, reply['results']);
  }

  Future<void> sync() async {
    final retries = await store.batch(retries: true);
    if (retries.isNotEmpty) await _push(retries);
    await _pull();
    var pushed = false;
    while (true) {
      final items = await store.batch();
      if (items.isEmpty) break;
      await _push(items);
      pushed = true;
    }
    if (pushed) await _pull();
    await store.db.customStatement('UPDATE sync_state SET completed=?', [
      DateTime.now().millisecondsSinceEpoch,
    ]);
  }
}
