import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../services/voice_log.dart';

/// Which NeuroLink mode a person in a Connect room is using.
enum ConnectMode { vocal, eye, deaf }

extension ConnectModeX on ConnectMode {
  String get id => switch (this) {
    ConnectMode.vocal => 'vocal',
    ConnectMode.eye => 'eye',
    ConnectMode.deaf => 'deaf',
  };

  String get label => switch (this) {
    ConnectMode.vocal => 'Vocal Mode',
    ConnectMode.eye => 'EyeUnlock Mode',
    ConnectMode.deaf => 'Deaf Mode',
  };

  /// How this person sends and receives messages.
  String get medium => switch (this) {
    ConnectMode.vocal => 'speaks · hears replies',
    ConnectMode.eye => 'eye-typing · hears replies',
    ConnectMode.deaf => 'types · reads replies',
  };

  static ConnectMode parse(String? id) => switch (id) {
    'vocal' => ConnectMode.vocal,
    'eye' => ConnectMode.eye,
    _ => ConnectMode.deaf,
  };
}

class ConnectMember {
  const ConnectMember({
    required this.id,
    required this.name,
    required this.mode,
    required this.online,
  });

  final String id;
  final String name;
  final ConnectMode mode;
  final bool online;

  factory ConnectMember.fromJson(Map<String, dynamic> j) => ConnectMember(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? ''}',
    mode: ConnectModeX.parse(j['mode'] as String?),
    online: j['online'] == true,
  );
}

class ConnectMessage {
  const ConnectMessage({
    required this.id,
    required this.memberId,
    required this.name,
    required this.mode,
    required this.text,
    required this.system,
    required this.time,
  });

  final int id;
  final String memberId;
  final String name;
  final ConnectMode mode;
  final String text;

  /// "Payal joined", "Rupesh left" …
  final bool system;
  final DateTime time;

  factory ConnectMessage.fromJson(Map<String, dynamic> j) => ConnectMessage(
    id: (j['id'] as num?)?.toInt() ?? 0,
    memberId: '${j['memberId'] ?? ''}',
    name: '${j['name'] ?? ''}',
    mode: ConnectModeX.parse(j['mode'] as String?),
    text: '${j['text'] ?? ''}',
    system: j['system'] == true,
    time: DateTime.fromMillisecondsSinceEpoch(
      (j['ts'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
    ),
  );
}

enum ConnectStatus { idle, joining, connected, reconnecting, failed }

/// Cross-mode chat room shared by two (or more) devices through the NeuroLink
/// server (server/neurolink_server.py). Everything travels as text; each mode
/// turns it into its own medium (speech, eye-typing, captions).
class ConnectService extends ChangeNotifier {
  ConnectService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  /// Server for non-web builds: --dart-define=CONNECT_SERVER=https://host
  static const String _configuredServer = String.fromEnvironment(
    'CONNECT_SERVER',
  );

  ConnectStatus _status = ConnectStatus.idle;
  String? _error;
  String? _roomCode;
  String? _memberId;
  String _myName = '';
  ConnectMode _myMode = ConnectMode.deaf;
  final List<ConnectMessage> _messages = [];
  List<ConnectMember> _members = const [];
  int _lastId = 0;
  final Set<int> _seen = <int>{};
  int _session = 0;
  List<String> _lanUrls = const [];

  final StreamController<ConnectMessage> _incoming =
      StreamController<ConnectMessage>.broadcast();

  ConnectStatus get status => _status;
  String? get error => _error;
  String? get roomCode => _roomCode;
  String? get memberId => _memberId;
  String get myName => _myName;
  ConnectMode get myMode => _myMode;
  bool get inRoom => _roomCode != null && _memberId != null;
  List<ConnectMessage> get messages => List.unmodifiable(_messages);
  List<ConnectMember> get members => _members;

  /// Other people in the room.
  List<ConnectMember> get others =>
      _members.where((m) => m.id != _memberId).toList(growable: false);

  /// New messages from *other* people (and join/leave notices), for speaking
  /// them aloud or flashing the screen.
  Stream<ConnectMessage> get incoming => _incoming.stream;

  bool get isAvailable => _base != null;

  Uri? get _base {
    if (kIsWeb) {
      final b = Uri.base;
      if (b.scheme == 'http' || b.scheme == 'https') {
        return Uri(scheme: b.scheme, host: b.host, port: b.port);
      }
      return null;
    }
    if (_configuredServer.isEmpty) return null;
    return Uri.tryParse(_configuredServer);
  }

  bool get _onLocalhost {
    final host = _base?.host ?? '';
    return host == 'localhost' || host == '127.0.0.1' || host == '::1';
  }

  /// Link another device opens to join [roomCode] directly.
  String? get shareLink {
    final code = _roomCode;
    final base = _base;
    if (code == null || base == null) return null;
    return base.replace(path: '/', queryParameters: {'room': code}).toString();
  }

  /// Same-Wi-Fi alternatives when this device opened the app via localhost
  /// (a "localhost" link only works on this laptop).
  List<String> get lanShareLinks {
    final code = _roomCode;
    if (code == null || !_onLocalhost) return const [];
    return [for (final u in _lanUrls) '$u/?room=$code'];
  }

  bool get sharingFromLocalhost => _onLocalhost;

  Uri _api(String path, [Map<String, String>? query]) =>
      _base!.replace(path: '/api/$path', queryParameters: query);

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    final res = await _client
        .post(
          _api(path),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 12));
    final data = res.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode != 200) {
      throw ConnectException(
        res.statusCode == 404
            ? 'That room code was not found. Check the code and try again.'
            : '${data['error'] ?? 'Server error ${res.statusCode}'}',
      );
    }
    return data;
  }

  void _setError(String message) {
    _error = message;
    _status = ConnectStatus.failed;
    notifyListeners();
  }

  /// Creates a new room and joins it. Returns false (and sets [error]) on failure.
  Future<bool> createAndJoin({
    required String name,
    required ConnectMode mode,
  }) async {
    if (!isAvailable) {
      _setError('Connect needs the NeuroLink server. Open the app from the NeuroLink link.');
      return false;
    }
    _status = ConnectStatus.joining;
    _error = null;
    notifyListeners();
    try {
      final data = await _post('rooms', const {});
      return await join(code: '${data['code']}', name: name, mode: mode);
    } catch (e) {
      VoiceLog.error('connect create failed', error: e);
      _setError(_friendly(e));
      return false;
    }
  }

  /// Joins room [code]. Leaves any room this device was in first.
  Future<bool> join({
    required String code,
    required String name,
    required ConnectMode mode,
  }) async {
    if (!isAvailable) {
      _setError('Connect needs the NeuroLink server. Open the app from the NeuroLink link.');
      return false;
    }
    final cleanCode = code.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanCode.length != 4) {
      _setError('Room codes have 4 digits.');
      return false;
    }
    if (inRoom) await leave();
    _status = ConnectStatus.joining;
    _error = null;
    notifyListeners();
    try {
      final data = await _post('rooms/$cleanCode/join', {
        'name': name.trim().isEmpty ? 'Guest' : name.trim(),
        'mode': mode.id,
      });
      final session = ++_session;
      _roomCode = cleanCode;
      _memberId = '${data['memberId']}';
      _myName = '${data['name']}';
      _myMode = mode;
      _messages.clear();
      _seen.clear();
      _lastId = 0;
      _applySnapshot(data['room'] as Map<String, dynamic>, announce: false);
      _status = ConnectStatus.connected;
      notifyListeners();
      unawaited(_loadLanUrls());
      unawaited(_pollLoop(session));
      return true;
    } catch (e) {
      VoiceLog.error('connect join failed', error: e);
      _setError(_friendly(e));
      return false;
    }
  }

  Future<void> _loadLanUrls() async {
    if (!_onLocalhost) return;
    try {
      final res = await _client
          .get(_api('info'))
          .timeout(const Duration(seconds: 5));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      _lanUrls = [for (final u in (data['lanUrls'] as List? ?? [])) '$u'];
      notifyListeners();
    } catch (_) {}
  }

  /// Sends [text] to everyone in the room.
  Future<bool> send(String text) async {
    final t = text.trim();
    if (t.isEmpty || !inRoom) return false;
    try {
      final data = await _post('rooms/$_roomCode/send', {
        'memberId': _memberId,
        'text': t,
      });
      final msg = ConnectMessage.fromJson(
        data['message'] as Map<String, dynamic>,
      );
      _addMessages([msg], announce: false, fromServerPoll: false);
      notifyListeners();
      return true;
    } catch (e) {
      VoiceLog.error('connect send failed', error: e);
      _error = 'Message not sent: ${_friendly(e)}';
      notifyListeners();
      return false;
    }
  }

  Future<void> leave() async {
    final code = _roomCode;
    final id = _memberId;
    _session++; // stops the poll loop
    _roomCode = null;
    _memberId = null;
    _members = const [];
    _messages.clear();
    _seen.clear();
    _lastId = 0;
    _status = ConnectStatus.idle;
    _error = null;
    notifyListeners();
    if (code != null && id != null && isAvailable) {
      try {
        await _post('rooms/$code/leave', {'memberId': id});
      } catch (_) {}
    }
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    if (_status == ConnectStatus.failed) {
      _status = inRoom ? ConnectStatus.connected : ConnectStatus.idle;
    }
    notifyListeners();
  }

  Future<void> _pollLoop(int session) async {
    var failures = 0;
    while (session == _session && inRoom) {
      try {
        final res = await _client
            .get(
              _api('rooms/$_roomCode/poll', {
                'member': _memberId!,
                'after': '$_lastId',
              }),
            )
            .timeout(const Duration(seconds: 30));
        if (session != _session) return;
        if (res.statusCode == 404 || res.statusCode == 403) {
          // Server restarted or we were dropped: the room is gone.
          _roomCode = null;
          _memberId = null;
          _members = const [];
          _setError('The room was closed. Create or join a room again.');
          return;
        }
        if (res.statusCode != 200) throw ConnectException('HTTP ${res.statusCode}');
        _applySnapshot(jsonDecode(res.body) as Map<String, dynamic>);
        failures = 0;
        if (_status != ConnectStatus.connected) {
          _status = ConnectStatus.connected;
          _error = null;
        }
        notifyListeners();
      } catch (e) {
        if (session != _session) return;
        failures++;
        _status = ConnectStatus.reconnecting;
        notifyListeners();
        await Future<void>.delayed(
          Duration(milliseconds: 500 * failures.clamp(1, 10)),
        );
      }
    }
  }

  void _applySnapshot(Map<String, dynamic> data, {bool announce = true}) {
    _members = [
      for (final m in (data['members'] as List? ?? []))
        ConnectMember.fromJson(m as Map<String, dynamic>),
    ];
    _addMessages([
      for (final m in (data['messages'] as List? ?? []))
        ConnectMessage.fromJson(m as Map<String, dynamic>),
    ], announce: announce);
  }

  /// Adds messages not seen before, in id order. [fromServerPoll] messages
  /// move the poll cursor; our own just-sent message does not (a message
  /// someone else sent a moment earlier may still be on its way).
  void _addMessages(
    List<ConnectMessage> list, {
    required bool announce,
    bool fromServerPoll = true,
  }) {
    for (final m in list) {
      if (fromServerPoll && m.id > _lastId) _lastId = m.id;
      if (!_seen.add(m.id)) continue;
      var i = _messages.length;
      while (i > 0 && _messages[i - 1].id > m.id) {
        i--;
      }
      _messages.insert(i, m);
      if (announce && m.memberId != _memberId) _incoming.add(m);
    }
    if (_messages.length > 300) {
      _messages.removeRange(0, _messages.length - 300);
    }
  }

  String _friendly(Object e) {
    if (e is ConnectException) return e.message;
    if (e is TimeoutException) return 'The server did not answer. Check the connection.';
    return 'Could not reach the NeuroLink server. Check the connection.';
  }

  @override
  void dispose() {
    _session++;
    _incoming.close();
    _client.close();
    super.dispose();
  }
}

class ConnectException implements Exception {
  ConnectException(this.message);
  final String message;
  @override
  String toString() => message;
}
