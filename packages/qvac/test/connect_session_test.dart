// connectSession against a stand-in runtime on a Unix domain socket. The
// stand-in proves and checks the pass with the HMAC of @qvac/inference
// 0.27.0's endpoint/protocol.js; the first test pins that HMAC to values
// Tether's own code computed, so the client is checked against Tether's
// bytes, not against itself. The real worker is the live test.
@TestOn('!windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:qvac/io.dart';
import 'package:test/test.dart';

Matcher _code(String code) => isA<QvacException>().having((e) => e.code, 'code', code);

/// A plain sentence: no error codes, no five-digit numbers.
final _plain = isA<QvacException>().having(
  (e) => e.message,
  'message',
  allOf(isNot(matches(RegExp(r'[A-Z]{2,}_[A-Z]|\b\d{5}\b'))), endsWith('.')),
);

const _protocol = 'qvac-runtime-endpoint';
final _token = Uint8List.fromList([for (var i = 0; i < 32; i++) (i * 17 + 1) & 0xff]);
String _hex(List<int> b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
List<int> _hmac(List<int> key, String text) => Hmac(sha256, key).convert(utf8.encode(text)).bytes;
String _proof(List<int> token, String role, String address, String callerNonce, String runtimeNonce) =>
    _hex(_hmac(_hmac(token, '$_protocol proof key'), '$_protocol proof\n$role\n$address\n$callerNonce\n$runtimeNonce'));
String _descriptor(String address, {List<int>? token, String runtimeId = 'rt-1'}) =>
    'qvac-session-1:${_hex(utf8.encode(jsonEncode({'address': address, 'token': _hex(token ?? _token), 'runtimeId': runtimeId})))}';

/// A runtime that serves one caller connection as 0.27.0's
/// `serveCallerConnection` does, with [behave] choosing how it answers.
class _Runtime {
  _Runtime._(this.server, this.address);

  static Future<_Runtime> start(Directory dir) async {
    final address = '${dir.path}/r.sock';
    final server = await ServerSocket.bind(InternetAddress(address, type: InternetAddressType.unix), 0);
    final runtime = _Runtime._(server, address);
    server.listen(runtime._serve);
    return runtime;
  }

  final ServerSocket server;
  final String address;
  final List<Map<String, Object?>> requests = [];
  final runtimeNonce = 'bb' * 32;

  /// `ok`, `reject` (unknown pass), `wrong-proof`, `silent` or `hangup`.
  String behave = 'ok';
  Socket? peer;

  void _serve(Socket socket) {
    peer = socket;
    final splitter = FrameSplitter();
    String? callerNonce;
    void reply(int id, Map<String, Object?> body) =>
        socket.add(encodeResponse(id, data: utf8.encode(jsonEncode(body))));
    socket.listen((chunk) {
      for (final frame in splitter.add(chunk)) {
        final m = decodeFrame(frame);
        if (m is! RequestMessage) continue;
        final body = jsonDecode(utf8.decode(m.data!)) as Map<String, Object?>;
        requests.add(body);
        if (behave == 'silent') continue;
        if (behave == 'hangup') {
          socket.destroy();
          return;
        }
        switch (body['type']) {
          case '__endpointHello':
            if (behave == 'reject') {
              reply(m.id, {
                'type': 'error',
                'name': 'SessionTokenRejectedError',
                'code': qvacErrorCodes['server']!['SESSION_TOKEN_REJECTED'],
                'message': 'Session token rejected',
              });
              unawaited(socket.close());
              return;
            }
            callerNonce = body['nonce'] as String;
            reply(m.id, {
              'type': '__endpointHello',
              'version': 1,
              'runtimeId': 'rt-1',
              'nonce': runtimeNonce,
              'proof': behave == 'wrong-proof'
                  ? 'ff' * 32
                  : _proof(_token, 'runtime', address, callerNonce!, runtimeNonce),
            });
          case '__endpointProve':
            final expected = _proof(_token, 'caller', address, callerNonce!, runtimeNonce);
            if (body['proof'] != expected) {
              reply(m.id, {'type': 'error', 'code': qvacErrorCodes['server']!['SESSION_TOKEN_REJECTED']});
              return;
            }
            reply(m.id, {
              'type': '__endpointProve',
              'sessionId': 's-7',
              'grant': ['embedding/embed'],
            });
          case 'heartbeat':
            reply(m.id, {'type': 'heartbeat', 'number': 3});
        }
      }
    }, onError: (_) {});
  }

  Future<void> close() async {
    await server.close();
    peer?.destroy();
  }
}

void main() {
  late Directory dir;
  late _Runtime runtime;
  setUp(() async {
    // Short: a Unix socket path holds at most 103 bytes on macOS.
    dir = await Directory('/tmp').createTemp('qvac-cs-');
    runtime = await _Runtime.start(dir);
  });
  tearDown(() async {
    await runtime.close();
    await dir.delete(recursive: true);
  });

  test("the stand-in's HMAC matches what Tether's protocol.js computed", () {
    // node: deriveTokenKeys, computeProof and encodeSessionDescriptor of
    // @qvac/inference 0.27.0 dist/endpoint/protocol.js, for this token,
    // address and pair of nonces.
    final token = Uint8List.fromList(
      List.generate(
        32,
        (i) => int.parse('00112233445566778899aabbccddeeff'.substring((i % 16) * 2, (i % 16) * 2 + 2), radix: 16),
      ),
    );
    const address = '/Users/someone/.qvac/runtimes/4242.sock';
    expect(
      _hex(_hmac(token, '$_protocol token id')),
      '1fdad664da9e43e6a68c37dccb3b78813626977775991187cff170eb2ba35bdc',
    );
    expect(
      _proof(token, 'runtime', address, 'aa' * 32, 'bb' * 32),
      'c8d26127f9ef922ecbd990285b05a16ce16be3ee0be5bc1283401cba9b2c2fc7',
    );
    expect(
      _proof(token, 'caller', address, 'aa' * 32, 'bb' * 32),
      '82a6f165b062db0db7c69f408c134c2bdca21dd7cd95b5b05e8069926835f549',
    );
    expect(
      _descriptor(address, token: token),
      'qvac-session-1:7b2261646472657373223a222f55736572732f736f6d656f6e652f2e717661632f72756e74696d65732f343234322e'
      '736f636b222c22746f6b656e223a223030313132323333343435353636373738383939616162626363646465656666303031313232'
      '3333343435353636373738383939616162626363646465656666222c2272756e74696d654964223a2272742d31227d',
    );
  });

  test('connects: hello, prove, then calls run as the session over the socket', () async {
    final session = await connectSession(_descriptor(runtime.address), client: 'indexer');
    expect(session.sessionId, 's-7');
    expect(session.grant, ['embedding/embed']);
    expect(session.runtimeId, 'rt-1');
    expect(session.ownsRuntime, isFalse);
    final [hello, prove] = runtime.requests;
    expect(hello['type'], '__endpointHello');
    expect(hello['protocol'], _protocol);
    expect(hello['version'], 1);
    expect(hello['client'], 'indexer');
    expect(hello['tokenId'], _hex(_hmac(_token, '$_protocol token id')));
    expect(hello['nonce'], matches(RegExp(r'^[0-9a-f]{64}$')));
    // The pass itself never crosses the socket.
    expect(jsonEncode(runtime.requests), isNot(contains(_hex(_token))));
    expect(prove['type'], '__endpointProve');

    expect(await session.heartbeat(), 3);
    // The runtime stamps the session; the caller sends the plain request.
    expect(runtime.requests.last, {'type': 'heartbeat'});
    await session.close();
    expect(session.isClosed, isTrue);
    await expectLater(session.heartbeat(), throwsA(allOf(_code('SESSION_INVALIDATED'), _plain)));
  });

  test('a used, expired or unknown pass is refused in a plain sentence', () async {
    runtime.behave = 'reject';
    await expectLater(
      connectSession(_descriptor(runtime.address)),
      throwsA(allOf(_code('SESSION_TOKEN_REJECTED'), _plain)),
    );
  });

  test('a program that cannot prove it minted the pass gets no proof back', () async {
    runtime.behave = 'wrong-proof';
    await expectLater(
      connectSession(_descriptor(runtime.address)),
      throwsA(
        allOf(
          _code('ENDPOINT_CONNECT_FAILED'),
          _plain,
          isA<QvacException>().having((e) => e.details['reason'], 'reason', 'wrong-runtime'),
        ),
      ),
    );
    expect(runtime.requests.map((r) => r['type']), ['__endpointHello']);
  });

  test('a runtime that never answers runs out the time limit', () async {
    runtime.behave = 'silent';
    final clock = Stopwatch()..start();
    await expectLater(
      connectSession(_descriptor(runtime.address), timeout: const Duration(milliseconds: 300)),
      throwsA(
        allOf(
          _code('ENDPOINT_CONNECT_FAILED'),
          isA<QvacException>().having((e) => e.details['reason'], 'reason', 'timeout'),
        ),
      ),
    );
    expect(clock.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('a runtime that hangs up during the handshake', () async {
    runtime.behave = 'hangup';
    await expectLater(
      connectSession(_descriptor(runtime.address)),
      throwsA(
        allOf(
          _code('ENDPOINT_CONNECT_FAILED'),
          isA<QvacException>().having((e) => e.details['reason'], 'reason', 'unreachable'),
        ),
      ),
    );
  });

  test('nothing listening at the address', () async {
    await expectLater(
      connectSession(_descriptor('${dir.path}/none.sock')),
      throwsA(
        allOf(
          _code('ENDPOINT_CONNECT_FAILED'),
          _plain,
          isA<QvacException>().having((e) => e.details['reason'], 'reason', 'unreachable'),
        ),
      ),
    );
  });

  test('text that is not a pass, or of another version, never quotes the pass', () async {
    for (final text in [
      'hello',
      'qvac-session-2:7b7d',
      'qvac-session-1:zz',
      'qvac-session-1:${_hex(utf8.encode('{"address":"/a","token":"12","runtimeId":"r"}'))}',
      'qvac-session-${_hex(_token)}:00',
    ]) {
      await expectLater(
        connectSession(text),
        throwsA(
          allOf(
            _code('ENDPOINT_PROTOCOL_INCOMPATIBLE'),
            _plain,
            isA<QvacException>().having((e) => '$e ${e.details}', 'text', isNot(contains(_hex(_token)))),
          ),
        ),
        reason: text,
      );
    }
  });

  test('when the runtime ends the connection, later calls say the session is closed', () async {
    final session = await connectSession(_descriptor(runtime.address));
    runtime.peer!.destroy();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(session.isClosed, isTrue);
    await expectLater(session.heartbeat(), throwsA(allOf(_code('SESSION_INVALIDATED'), _plain)));
    await session.close();
  });
}
