import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../client.dart';
import '../errors.dart';
import '../rpc/frames.dart';
import '../rpc/rpc_client.dart';
import '../transport.dart';

/// Opens the session another program's QVAC worker minted [descriptor] for
/// (with `mintSessionToken`), without starting a worker here: the JS
/// `connectSession`. The session has the grant and limits that program
/// chose; calls only the owner may make are refused by the worker.
///
/// The connection is a socket only this user can open, on macOS and Linux;
/// [client] labels this program in the worker's log. Connecting, with its
/// handshake, must finish within [timeout]. The pass never crosses the
/// socket: each side proves it holds it with an HMAC over both sides'
/// random values and the socket's address, and this side checks the
/// worker's proof before it sends its own.
///
/// Fails with `SESSION_TOKEN_REJECTED` (the pass is unknown, used or
/// expired), `ENDPOINT_PROTOCOL_INCOMPATIBLE` (another QVAC version, or text
/// that is not a pass), `ENDPOINT_CONNECT_FAILED` (nothing listens there,
/// the worker holds its 16 connections, the time ran out, or the program
/// there could not prove it minted the pass) or
/// `SESSION_CONNECT_UNAVAILABLE` (Windows, iOS, Android).
Future<QvacConnectedSession> connectSession(
  String descriptor, {
  Duration timeout = const Duration(seconds: 5),
  String? client,
}) async {
  final pass = _parseDescriptor(descriptor);
  if (!Platform.isMacOS && !Platform.isLinux) {
    throw QvacException.plain(
      'SESSION_CONNECT_UNAVAILABLE',
      details: {'platform': Platform.operatingSystem, 'reason': 'connectSession reaches Unix domain sockets only'},
    );
  }
  Socket? socket;
  var abandoned = false;
  Future<QvacConnectedSession> attempt() async {
    final Socket opened;
    try {
      opened = await Socket.connect(InternetAddress(pass.address, type: InternetAddressType.unix), 0);
    } on SocketException catch (e) {
      throw _connectFailed('unreachable', 'nothing accepts connections at ${pass.address}', e.message);
    }
    if (abandoned) {
      opened.destroy();
      throw _connectFailed('timeout', 'the socket opened after the time limit');
    }
    socket = opened;
    final rpc = RpcClient(opened.add);
    opened.listen(
      rpc.receive,
      onError: (Object e) => rpc.close(RpcException('$e', 'ENDPOINT_CONNECTION_LOST')),
      onDone: () => rpc.close(const RpcException('The worker ended the connection', 'ENDPOINT_CONNECTION_LOST')),
      cancelOnError: true,
    );
    final opening = RpcJsonTransport(rpc);
    final session = await _handshake(opening, pass, client);
    return QvacConnectedSession._(_ConnectedTransport(rpc, opened), session.$1, session.$2, session.$3);
  }

  try {
    return await attempt().timeout(
      timeout,
      onTimeout: () => throw _connectFailed('timeout', 'no session within ${timeout.inMilliseconds} ms'),
    );
  } on Object {
    abandoned = true;
    socket?.destroy();
    rethrow;
  }
}

/// A session on another program's worker, from [connectSession]: a
/// [QvacClient] whose calls run as that session.
class QvacConnectedSession extends QvacClient {
  QvacConnectedSession._(this._connection, this.sessionId, this.grant, this.runtimeId) : super(_connection);

  final _ConnectedTransport _connection;

  /// The session's id on the worker.
  final String sessionId;

  /// The permissions the worker's owner granted it.
  final List<String> grant;

  /// The worker run it belongs to.
  final String runtimeId;

  /// Whether the connection is gone: closed here, or ended by the worker
  /// (its owner closed the session, or the worker stopped).
  bool get isClosed => _connection.rpc.isClosed;

  /// Its watch ends with the session; the other program's worker keeps
  /// running.
  @override
  bool get ownsRuntime => false;

  /// Ends the session: the worker cancels its requests and releases its
  /// model leases. Waits up to 2 seconds for the worker to end its side.
  @override
  Future<void> close() => _connection.close();
}

/// A connected session's transport: after the connection ends, calls fail
/// with `SESSION_INVALIDATED` (a call in flight when it ended fails with
/// `ENDPOINT_CONNECTION_LOST`).
class _ConnectedTransport implements QvacTransport {
  _ConnectedTransport(this.rpc, this.socket) : _json = RpcJsonTransport(rpc);

  final RpcClient rpc;
  final Socket socket;
  final RpcJsonTransport _json;
  bool _closing = false;

  void _ensureOpen() {
    if (rpc.isClosed || _closing) {
      throw QvacException.plain('SESSION_INVALIDATED', details: const {'reason': 'disconnected'});
    }
  }

  @override
  Future<Map<String, Object?>> call(Map<String, Object?> payload) async {
    _ensureOpen();
    return _json.call(payload);
  }

  @override
  Stream<Map<String, Object?>> callStream(Map<String, Object?> payload) {
    _ensureOpen();
    return _json.callStream(payload);
  }

  @override
  Stream<Map<String, Object?>> callDuplex(Map<String, Object?> payload, Stream<List<int>> upstream) {
    _ensureOpen();
    return _json.callDuplex(payload, upstream);
  }

  @override
  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    // Ending this side tells the worker the session is over; a worker that
    // never ends its side would hold close() forever, so it is bounded.
    try {
      await socket.close().timeout(const Duration(seconds: 2));
    } on Object {
      socket.destroy();
    }
    rpc.close(const RpcException('Session closed', 'CHANNEL_CLOSED'));
  }
}

// ---------------------------------------------------------------- protocol

const _protocol = 'qvac-runtime-endpoint';
const _version = 1;
const _hello = '__endpointHello';
const _prove = '__endpointProve';
const _prefix = 'qvac-session-';

/// The pass inside a descriptor: `qvac-session-1:<hex of UTF-8 JSON>`.
typedef _Pass = ({String address, Uint8List token, String runtimeId});

_Pass _parseDescriptor(String text) {
  final trimmed = text.trim();
  final colon = trimmed.indexOf(':');
  if (!trimmed.startsWith(_prefix) || colon == -1) throw _incompatible('unknown');
  final version = trimmed.substring(_prefix.length, colon);
  // Only a short number is reported: malformed text can hold pass bytes.
  final short = RegExp(r'^\d{1,4}$').hasMatch(version);
  if (!short || int.parse(version) != _version) throw _incompatible(short ? version : 'unknown');
  // The text holds the pass, so no error quotes it.
  Object? json;
  try {
    json = jsonDecode(utf8.decode(_fromHex(trimmed.substring(colon + 1)) ?? (throw const FormatException())));
  } on FormatException {
    throw _incompatible('unreadable');
  }
  if (json case {
    'address': final String address,
    'token': final String token,
    'runtimeId': final String runtimeId,
  } when address.isNotEmpty && token.length == 64) {
    final bytes = _fromHex(token);
    if (bytes != null) return (address: address, token: bytes, runtimeId: runtimeId);
  }
  throw _incompatible('unreadable');
}

/// Runs `hello` then `prove`; returns the session id, grant and runtime id.
Future<(String, List<String>, String)> _handshake(RpcJsonTransport rpc, _Pass pass, String? client) async {
  final tokenId = _hmac(pass.token, utf8.encode('$_protocol token id'));
  final key = _hmac(pass.token, utf8.encode('$_protocol proof key'));
  final random = Random.secure();
  final callerNonce = _toHex(List<int>.generate(32, (_) => random.nextInt(256)));

  final hello = await _step(rpc, {
    'type': _hello,
    'protocol': _protocol,
    'version': _version,
    if (client != null && client.isNotEmpty) 'client': client.length > 128 ? client.substring(0, 128) : client,
    'tokenId': _toHex(tokenId),
    'nonce': callerNonce,
  });
  final runtimeNonce = hello['nonce'], proof = hello['proof'], runtimeId = hello['runtimeId'];
  if (hello['type'] != _hello ||
      hello['version'] is! int ||
      runtimeNonce is! String ||
      proof is! String ||
      runtimeId is! String ||
      !_isHex(runtimeNonce) ||
      !_isHex(proof)) {
    throw _incompatible('unreadable');
  }
  final expected = _proof(key, 'runtime', pass.address, callerNonce, runtimeNonce);
  if (!_equal(proof, expected)) {
    throw _connectFailed('wrong-runtime', 'the program at the address did not prove that it holds the pass');
  }

  final proved = await _step(rpc, {
    'type': _prove,
    'proof': _proof(key, 'caller', pass.address, callerNonce, runtimeNonce),
  });
  final sessionId = proved['sessionId'], grant = proved['grant'];
  if (proved['type'] != _prove || sessionId is! String || grant is! List || grant.any((g) => g is! String)) {
    throw _incompatible('unreadable');
  }
  return (sessionId, List<String>.unmodifiable(grant.cast<String>()), runtimeId);
}

/// One handshake request. A refusal comes back as the worker's error
/// envelope, which [RpcJsonTransport] turns into its [QvacException]; a lost
/// connection means the worker closed it during the handshake.
Future<Map<String, Object?>> _step(RpcJsonTransport rpc, Map<String, Object?> body) async {
  try {
    return await rpc.call(body);
  } on QvacException {
    rethrow;
  } on RpcException catch (e) {
    throw _connectFailed('unreachable', 'the worker closed the connection during the handshake', e.detail);
  } on FormatException {
    throw _incompatible('unreadable');
  }
}

/// HMAC-SHA256 with the pass's key over
/// `<protocol> proof\n<role>\n<address>\n<caller nonce>\n<runtime nonce>`.
String _proof(List<int> key, String role, String address, String callerNonce, String runtimeNonce) =>
    _toHex(_hmac(key, utf8.encode('$_protocol proof\n$role\n$address\n$callerNonce\n$runtimeNonce')));

List<int> _hmac(List<int> key, List<int> data) => Hmac(sha256, key).convert(data).bytes;

/// Compares in time that does not depend on where the texts differ.
bool _equal(String a, String b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return difference == 0;
}

String _toHex(List<int> bytes) => [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

bool _isHex(String s) => RegExp(r'^[0-9a-f]+$').hasMatch(s);

Uint8List? _fromHex(String hex) {
  if (hex.length.isOdd || !RegExp(r'^[0-9a-f]*$').hasMatch(hex)) return null;
  return Uint8List.fromList([for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);
}

QvacException _incompatible(String offered) => QvacException.plain(
  'ENDPOINT_PROTOCOL_INCOMPATIBLE',
  details: {
    'offered': offered,
    'supported': const [_version],
  },
);

QvacException _connectFailed(String reason, String detail, [String? cause]) =>
    QvacException.plain('ENDPOINT_CONNECT_FAILED', details: {'reason': reason, 'detail': detail, 'cause': ?cause});
