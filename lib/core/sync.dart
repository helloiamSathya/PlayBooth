import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'progress.dart';
import 'store.dart';

/// Syncs watch progress between PlayBooth devices on the same Wi-Fi.
/// Only progress travels: no video files, nothing leaves the home network.
/// Both devices must share the same 6-digit sync code.
class SyncService {
  SyncService(this.store);

  static const port = 47821;
  static const discoveryPort = 47822;
  static const _ask = 'PLAYBOOTH?';
  static const _answer = 'PLAYBOOTH!';

  final AppStore store;
  HttpServer? _server;
  RawDatagramSocket? _udp;
  Timer? _timer;
  String status = 'Not synced yet';
  final Set<String> _ownAddresses = {'127.0.0.1'};
  void Function()? onChanged;

  /// Re-reads this device's own addresses. They change when Wi-Fi changes,
  /// and a stale list makes a device mistake its own broadcasts for a peer's.
  Future<void> _refreshOwnAddresses() async {
    try {
      final list = await NetworkInterface.list(includeLoopback: true);
      _ownAddresses
        ..clear()
        ..add('127.0.0.1')
        ..addAll(list.expand((i) => i.addresses).map((a) => a.address));
    } catch (_) {
      // Without the list, a device may briefly see itself; harmless.
    }
    if (store.peers.keys.any(_ownAddresses.contains)) {
      store.update(() => store.peers.removeWhere((k, _) => _ownAddresses.contains(k)));
    }
  }

  Future<void> start() async {
    await _refreshOwnAddresses();
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
      _server!.listen(_handle);
    } catch (e) {
      status = 'Sync is off: port $port is busy';
    }
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort, reuseAddress: true);
      _udp!.broadcastEnabled = true;
      _udp!.listen(_onDatagram);
    } catch (_) {
      // Discovery off; a manually added address still works.
    }
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => syncAll());
    unawaited(Future.delayed(const Duration(seconds: 3), syncAll));
  }

  void dispose() {
    _timer?.cancel();
    _server?.close(force: true);
    _udp?.close();
  }

  /// Asks every PlayBooth on the network to answer. Sent three times, a second
  /// apart: phones saving power on Wi-Fi often miss a single broadcast.
  Future<void> discover() async {
    await _refreshOwnAddresses();
    for (var i = 0; i < 3; i++) {
      if (i > 0) await Future.delayed(const Duration(seconds: 1));
      _udp?.send(utf8.encode(_ask), InternetAddress('255.255.255.255'), discoveryPort);
    }
  }

  void _onDatagram(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final d = _udp?.receive();
    if (d == null) return;
    if (_ownAddresses.contains(d.address.address)) return; // Our own broadcast.
    final text = utf8.decode(d.data, allowMalformed: true);
    if (text == _ask) {
      _udp?.send(utf8.encode('$_answer${store.deviceName}'), d.address, d.port);
      // Whoever asks is a PlayBooth too: answer, and sync back if it is new to us.
      // The asker's own reply carries its real name; until then it is listed by address.
      if (!store.peers.containsKey(d.address.address)) {
        store.update(() => store.peers[d.address.address] = d.address.address);
        unawaited(syncWith(d.address.address));
      }
    } else if (text.startsWith(_answer)) {
      final name = text.substring(_answer.length);
      if (store.peers[d.address.address] != name) {
        store.update(() => store.peers[d.address.address] = name);
        unawaited(syncWith(d.address.address));
      }
    }
  }

  Map<String, Object> _mine() => {
    'name': store.deviceName,
    'progress': {for (final e in store.progress.entries) e.key: e.value.toJson()},
  };

  Map<String, Progress> _read(Map<String, dynamic> body) => {
    for (final e in (body['progress'] as Map? ?? {}).entries)
      e.key as String: Progress.fromJson(Map<String, dynamic>.from(e.value)),
  };

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      if (req.method != 'POST' || req.uri.path != '/sync') {
        res.statusCode = HttpStatus.notFound;
      } else if (req.headers.value('x-playbooth-code') != store.syncCode) {
        res.statusCode = HttpStatus.forbidden;
      } else {
        final body = jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
        store.mergeProgress(_read(body));
        final name = body['name'];
        if (name is String) {
          store.update(() => store.peers[req.connectionInfo!.remoteAddress.address] = name);
        }
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(_mine()));
        _set('Synced with ${name ?? 'a device'}');
      }
    } catch (_) {
      res.statusCode = HttpStatus.badRequest;
    }
    await res.close();
  }

  Future<bool> syncWith(String address) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client.post(address, port, '/sync');
      req.headers
        ..contentType = ContentType.json
        ..set('x-playbooth-code', store.syncCode);
      req.write(jsonEncode(_mine()));
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode == HttpStatus.forbidden) {
        _set('${store.peers[address] ?? address} has a different sync code');
        return false;
      }
      if (res.statusCode != HttpStatus.ok) return false;
      final body = jsonDecode(await utf8.decodeStream(res)) as Map<String, dynamic>;
      store.mergeProgress(_read(body));
      final name = body['name'];
      if (name is String && store.peers[address] != name) {
        store.update(() => store.peers[address] = name);
      }
      _set('Synced with ${name ?? address}');
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> syncAll() async {
    unawaited(discover());
    for (final address in store.peers.keys.toList()) {
      await syncWith(address);
    }
  }

  void _set(String s) {
    final t = _Clock.now();
    status = '$s at $t';
    onChanged?.call();
  }
}

/// Small clock helper so this file stays free of Flutter imports.
class _Clock {
  _Clock.now() : _t = DateTime.now();
  final DateTime _t;
  @override
  String toString() => '${_t.hour.toString().padLeft(2, '0')}:${_t.minute.toString().padLeft(2, '0')}';
}
