import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/api.dart';
import '../domain/models.dart';

final session = NotifierProvider<Session, Ui>(Session.new);

class Ui {
  final Snapshot? snap;
  final bool busy, offline;
  final String error;
  Ui(this.snap, {this.busy = false, this.error = '', this.offline = false});
}

class Session extends Notifier<Ui> {
  final api = Api();
  Json? uncertain;
  bool reading = false;
  int epoch = 0;
  @override
  Ui build() {
    final timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (api.token != null && !state.busy && !state.offline) {
        refresh(background: true);
      }
    });
    ref.onDispose(timer.cancel);
    return Ui(null);
  }

  void fail(Object e) {
    if (e is DioException && e.response != null) {
      final expired = e.response!.statusCode == 401;
      if (expired) {
        api.token = null;
        epoch++;
      }
      state = Ui(
        expired ? null : state.snap,
        error: e.response?.data is Map
            ? e.response!.data['detail'].toString()
            : 'Request failed',
      );
    } else {
      state = Ui(
        state.snap,
        error: 'Cannot reach ${api.address}. Check the backend and Wi-Fi.',
        offline: true,
      );
    }
  }

  Future<void> refresh({bool background = false}) async {
    if (reading || state.busy) return;
    final id = epoch;
    reading = true;
    try {
      final data = await api.call(background ? '/state?poll=true' : '/state');
      if (epoch == id) {
        state = Ui(Snapshot(data), error: state.offline ? '' : state.error);
      }
    } catch (e) {
      if (epoch == id) fail(e);
    } finally {
      reading = false;
    }
  }

  String get server => api.address;
  String? validateServer(String? value) => Api.localUrl(value ?? '') == null
      ? 'Enter a private IPv4 address, e.g. 192.168.1.10'
      : null;
  void setServer(String value) {
    final url = Api.localUrl(value);
    if (url == null || url == api.address) return;
    epoch++;
    uncertain = null;
    api.changeServer(url);
  }

  Future<void> login(String user, String password) async {
    state = Ui(null, busy: true);
    try {
      api.token = (await api.call('/login', {
        'user': user,
        'password': password,
      }))['token'];
      state = Ui(null);
      await refresh();
    } catch (e) {
      fail(e);
    }
  }

  Future<void> logout() async {
    epoch++;
    state = Ui(state.snap, busy: true);
    try {
      await api.call('/logout', {});
    } catch (e) {
      fail(e);
      return;
    }
    api.token = null;
    uncertain = null;
    state = Ui(null);
  }

  Future<void> send(
    String action,
    String target, [
    Json fields = const {},
  ]) async {
    if (state.busy || state.offline) return;
    epoch++;
    final body = {'action': action, 'target': target, ...fields};
    final pending = uncertain;
    final key = pending != null && pending['body'].toString() == body.toString()
        ? pending['key']
        : 'E${DateTime.now().microsecondsSinceEpoch}';
    uncertain = {'body': body, 'key': key};
    state = Ui(state.snap, busy: true);
    try {
      await api.call('/command', {'key': key, ...body});
      uncertain = null;
      state = Ui(Snapshot(await api.call('/state')));
    } catch (e) {
      fail(e);
    }
  }
}
