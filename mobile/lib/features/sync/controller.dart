import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../settings/presentation/providers.dart';
import 'client.dart';
import 'store.dart';

final syncProvider = ChangeNotifierProvider(
  (ref) => SyncController(
    SyncClient(
      SyncStore(ref.watch(databaseProvider)),
      profile: ref.watch(activeLedger),
    ),
  ),
);

class SyncController extends ChangeNotifier with WidgetsBindingObserver {
  SyncController(this.client) {
    WidgetsBinding.instance.addObserver(this);
    unawaited(run(before: client.resume));
  }
  final SyncClient client;
  Timer? _timer;
  bool _disposed = false;
  bool _active = true;
  int _delay = 5;
  bool busy = false;
  String? error;
  int pending = 0;
  DateTime? completed;
  List<Json> issues = [];
  bool bound = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    _timer?.cancel();
    if (_active && client.signedIn) unawaited(run());
  }

  Future<void> run({Future<void> Function()? before}) async {
    if (busy || _disposed) return;
    busy = true;
    error = null;
    _timer?.cancel();
    notifyListeners();
    try {
      await before?.call();
      if (client.signedIn && !_disposed) await client.sync();
      _delay = 5;
    } on FormatException catch (e) {
      error = e.message;
    } on DioException catch (e) {
      error = switch (e.response?.statusCode) {
        401 => 'Check your email and password.',
        409 => 'Email already registered. Try signing in.',
        422 => 'Check your details and try again.',
        429 => 'Too many attempts. Try again later.',
        _ =>
          client.signedIn
              ? 'Sync interrupted. Changes are saved here. Retrying automatically.'
              : 'Cannot reach the server. Your device data is safe.',
      };
    } catch (_) {
      error = 'Could not complete sync. Local data is still available.';
    } finally {
      try {
        final row = await client.store.state();
        bound = row != null;
        if (row?['completed'] != null) {
          completed = DateTime.fromMillisecondsSinceEpoch(row!['completed']);
        }
        pending = await client.store.pending();
        issues = await client.store.issues();
      } catch (_) {
        error = 'Could not read sync status.';
      }
      busy = false;
      if (!_disposed) {
        if (_active && client.signedIn) {
          _timer = Timer(Duration(seconds: error == null ? 60 : _delay), run);
          if (error != null) _delay = (_delay * 2).clamp(5, 300);
        }
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    client.http.close(force: true);
    super.dispose();
  }
}
