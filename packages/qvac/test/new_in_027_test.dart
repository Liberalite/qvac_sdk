// What QVAC SDK 0.27.0 added or changed, each against a scripted worker:
// readiness, session passes and limits, the usage report, vector index
// threads and incremental sync, init image modes and reasoning effort.
// Payloads follow what @qvac/sdk 0.27.0 sends (its dist); replies follow
// contract/0.27.0/schema.json.
import 'dart:async';

import 'package:qvac/qvac.dart';
import 'package:test/test.dart';

import 'scripted_transport.dart';

Matcher _code(String code) => isA<QvacException>().having((e) => e.code, 'code', code);

/// A plain sentence: no error codes, no five-digit numbers.
final _plain = isA<QvacException>().having(
  (e) => e.message,
  'message',
  allOf(isNot(matches(RegExp(r'[A-Z]{2,}_[A-Z]|\b\d{5}\b'))), endsWith('.')),
);

Map<String, Object?> _readiness({String modelState = 'ready', String runtimeState = 'active'}) => {
  'runtime': {'runtimeId': 'rt-1', 'state': runtimeState},
  'capabilities': [
    {
      'id': 'completion',
      'version': 1,
      'state': modelState == 'ready' ? 'ready' : 'registered',
      'modelIds': modelState == 'ready' ? ['m1'] : <String>[],
    },
    {
      'id': 'transcription',
      'version': 1,
      'state': 'registered',
      'modelIds': <String>[],
      'reason': 'load-failed',
      'errorCode': 52200,
    },
  ],
  'models': [
    {
      'modelId': 'm1',
      'runtimeId': 'rt-1',
      'modelType': 'llamacpp-completion',
      'state': modelState,
      'changedAt': 1765900000000,
    },
    {'modelId': 'w1', 'runtimeId': 'rt-1', 'state': 'failed', 'reason': 'load-failed', 'errorCode': 52200},
  ],
};

/// A worker whose readiness watch sends [frames], then fails with [error]
/// (or ends, when null).
class _WatchTransport extends ScriptedTransport {
  _WatchTransport(this.script, {this.error});
  final List<Map<String, Object?>> script;
  final Object? error;

  @override
  Stream<Map<String, Object?>> callStream(Map<String, Object?> payload) async* {
    sent.add(payload);
    for (final f in script) {
      await Future<void>.delayed(Duration.zero);
      yield f;
    }
    if (error case final e?) throw e;
  }
}

/// The last payload without its generated request id.
Map<String, Object?> _lastOf(ScriptedTransport t) => Map.of(t.sent.last)..remove('requestId');

void main() {
  group('readiness', () {
    test('getReadiness: the runtime, each capability and each model, typed', () async {
      final t = ScriptedTransport(reply: (_) => {'type': 'getReadiness', 'readiness': _readiness()});
      final r = await QvacClient(t).getReadiness();
      expect(t.sent.single, {'type': 'getReadiness'});
      expect(r.runtime.runtimeId, 'rt-1');
      expect(r.runtime.state, 'active');
      expect(r.runtime.reason, isNull);
      expect(r.capability('completion')!.isReady, isTrue);
      expect(r.capability('completion')!.modelIds, ['m1']);
      final asr = r.capability('transcription')!;
      expect(asr.isReady, isFalse);
      expect(asr.reason, 'load-failed');
      expect(asr.errorCode, 52200);
      expect(r.capability('ocr'), isNull);
      expect(r.models.first.isReady, isTrue);
      expect(r.models.first.modelType, 'llamacpp-completion');
      expect(r.models.first.changedAt, DateTime.fromMillisecondsSinceEpoch(1765900000000));
      expect(r.models.last.state, 'failed');
    });

    test('getReadiness answered with another type fails plainly', () async {
      final t = ScriptedTransport(reply: (_) => {'type': 'heartbeat'});
      await expectLater(QvacClient(t).getReadiness(), throwsA(allOf(_code('INVALID_REPLY'), _plain)));
    });

    test('watchReadiness: each state, then a stopped one when the worker shuts down', () async {
      final t = ScriptedTransport(
        frames: (_) => [
          {'type': 'watchReadiness', 'readiness': _readiness(modelState: 'loading')},
          {'type': 'watchReadiness', 'readiness': _readiness()},
        ],
      );
      final states = await QvacClient(t).watchReadiness().toList();
      expect(t.sent.single, {'type': 'watchReadiness'});
      expect([for (final s in states) s.runtime.state], ['active', 'active', 'stopped']);
      expect(states[0].models.first.state, 'loading');
      expect(states[1].models.first.isReady, isTrue);
      final last = states.last;
      expect(last.runtime.reason, 'runtime-shutdown');
      expect(last.runtime.runtimeId, 'rt-1');
      expect(last.capabilities.every((c) => c.state == 'registered' && c.modelIds.isEmpty), isTrue);
      expect(last.capabilities.every((c) => c.reason == 'runtime-shutdown'), isTrue);
      expect(last.models.first.state, 'unloaded');
      expect(last.models.first.reason, 'runtime-shutdown');
      // A model that had already failed keeps its own state and reason.
      expect(last.models.last.state, 'failed');
      expect(last.models.last.reason, 'load-failed');
    });

    test('watchReadiness: a crashed worker ends the watch with runtime-crashed and its code', () async {
      final t = _WatchTransport([
        {'type': 'watchReadiness', 'readiness': _readiness()},
      ], error: const RpcException('Worker exited (code 134)', 'WORKER_CRASHED'));
      final states = await QvacClient(t).watchReadiness().toList();
      expect(states, hasLength(2));
      expect(states.last.runtime.state, 'stopped');
      expect(states.last.runtime.reason, 'runtime-crashed');
      expect(states.last.runtime.errorCode, qvacErrorCodes['client']!['WORKER_CRASHED']);
    });

    test('watchReadiness: an error before any state, or of another kind, reaches the listener', () async {
      final early = _WatchTransport(const [], error: const RpcException('gone', 'WORKER_CRASHED'));
      await expectLater(QvacClient(early).watchReadiness().toList(), throwsA(isA<RpcException>()));
      final other = _WatchTransport([
        {'type': 'watchReadiness', 'readiness': _readiness()},
      ], error: QvacException.plain('CAPABILITY_NOT_GRANTED'));
      await expectLater(QvacClient(other).watchReadiness().toList(), throwsA(_code('CAPABILITY_NOT_GRANTED')));
    });

    test('watchReadiness on a session ends with the session: no stopped state', () async {
      final t = ScriptedTransport(
        reply: (p) => {'type': p['type'], 'success': true, 'sessionId': p['sessionId']},
        frames: (_) => [
          {'type': 'watchReadiness', 'readiness': _readiness()},
        ],
      );
      final session = QvacClient(t).openSession(grant: ['completion/completion']);
      expect(session.ownsRuntime, isFalse);
      final states = await session.watchReadiness().toList();
      expect(states.map((s) => s.runtime.state), ['active']);
      expect(t.sent.last, {'type': 'watchReadiness', 'sessionId': session.sessionId});
    });

    test('cancelling the watch stops it in the worker', () async {
      final t = ScriptedTransport(frames: (_) => null);
      final sub = QvacClient(t).watchReadiness().listen((_) {});
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(t.cancelled, 1);
    });
  });

  group('sessions', () {
    ScriptedTransport worker() => ScriptedTransport(
      reply: (p) => switch (p['type']) {
        'openSession' => {'type': 'openSession', 'success': true, 'sessionId': p['sessionId']},
        'mintSessionToken' => {
          'type': 'mintSessionToken',
          'descriptor': 'qvac-session-1:7b7d',
          'sessionId': 's-9',
          'runtimeId': 'rt-1',
          'expiresAt': 1765900060000,
        },
        'getSessionUsage' => {
          'type': 'getSessionUsage',
          'sessions': [
            {
              'sessionId': 'owner',
              'activeRequests': 1,
              'queuedRequests': 0,
              'requests': [
                {'requestId': 'r1', 'kind': 'completion', 'modelId': 'm1', 'state': 'active', 'since': 1765900000000},
              ],
              'models': [
                {'modelId': 'm1', 'leases': 2},
              ],
            },
            {
              'sessionId': 's-2',
              'name': 'indexer',
              'openedAt': 1765899990000,
              'limits': {'maxActiveRequests': 1, 'maxQueuedRequests': 4},
              'closing': true,
              'activeRequests': 0,
              'queuedRequests': 3,
              'requests': <Object?>[],
              'models': <Object?>[],
            },
          ],
          'sharedResources': 'Memory of a model is shared by its sessions.',
        },
        final type => {'type': type},
      },
    );

    test('openSession sends its limits', () async {
      final t = worker();
      final session = QvacClient(t).openSession(
        grant: const ['embedding/embed'],
        limits: SessionLimits(maxActiveRequests: 2, maxQueuedRequests: 4),
      );
      await session.opened;
      expect(t.sent.single['limits'], {'maxActiveRequests': 2, 'maxQueuedRequests': 4});
      expect(session.limits!.maxActiveRequests, 2);
      expect(QvacClient(t).openSession().limits, isNull);
    });

    test('limits out of range are refused before anything is sent', () {
      expect(() => SessionLimits(maxActiveRequests: 0), throwsArgumentError);
      expect(() => SessionLimits(maxQueuedRequests: -1), throwsArgumentError);
      expect(SessionLimits(maxQueuedRequests: 0).toJson(), {'maxQueuedRequests': 0});
    });

    test('mintSessionToken sends grant, limits and name; returns the pass', () async {
      final t = worker();
      final access = await QvacClient(t).mintSessionToken(
        grant: const ['embedding/embed'],
        limits: SessionLimits(maxActiveRequests: 1),
        name: 'indexer',
      );
      expect(t.sent.single, {
        'type': 'mintSessionToken',
        'grant': ['embedding/embed'],
        'limits': {'maxActiveRequests': 1},
        'name': 'indexer',
      });
      expect(access.descriptor, 'qvac-session-1:7b7d');
      expect(access.sessionId, 's-9');
      expect(access.runtimeId, 'rt-1');
      expect(access.expiresAt, DateTime.fromMillisecondsSinceEpoch(1765900060000));
      // The pass never shows up in logs by accident.
      expect('$access', isNot(contains('qvac-session-1')));
    });

    test('an empty grant is sent as an empty list: only what needs no permission', () async {
      final t = worker();
      await QvacClient(t).mintSessionToken(grant: const []);
      expect(t.sent.single, {'type': 'mintSessionToken', 'grant': <String>[]});
    });

    test('getSessionUsage: the owner and each session, typed', () async {
      final report = await QvacClient(worker()).getSessionUsage();
      expect(report.sharedResources, startsWith('Memory'));
      final [owner, indexer] = report.sessions;
      expect(owner.sessionId, 'owner');
      expect(owner.openedAt, isNull);
      expect(owner.limits, isNull);
      expect(owner.closing, isFalse);
      expect(owner.requests.single.kind, 'completion');
      expect(owner.requests.single.state, 'active');
      expect(owner.requests.single.since, DateTime.fromMillisecondsSinceEpoch(1765900000000));
      expect(owner.models.single.leases, 2);
      expect(indexer.name, 'indexer');
      expect(indexer.limits!.maxQueuedRequests, 4);
      expect(indexer.closing, isTrue);
      expect(indexer.queuedRequests, 3);
    });

    test('a session may not hand out passes or see every session', () {
      final session = QvacClient(worker()).openSession();
      expect(() => session.mintSessionToken(grant: const []), throwsA(allOf(_code('OWNER_ONLY'), _plain)));
      expect(() => session.getSessionUsage(), throwsA(allOf(_code('OWNER_ONLY'), _plain)));
    });

    test('the new refusals read as plain sentences', () {
      for (final code in [
        'SESSION_LIMIT_EXCEEDED',
        'SESSION_ENDPOINT_UNAVAILABLE',
        'SESSION_CONNECT_UNAVAILABLE',
        'SESSION_TOKEN_REJECTED',
        'ENDPOINT_CONNECT_FAILED',
        'ENDPOINT_CONNECTION_LOST',
        'ENDPOINT_PROTOCOL_INCOMPATIBLE',
      ]) {
        expect(QvacException.plain(code), allOf(_code(code), _plain), reason: code);
      }
      final limit = QvacException.fromEnvelope({
        'type': 'error',
        'code': qvacErrorCodes['server']!['SESSION_LIMIT_EXCEEDED'],
        'message': 'limit',
      });
      expect(limit.code, 'SESSION_LIMIT_EXCEEDED');
    });
  });

  group('decision models', () {
    test('getLoadedModelInfo reports what a decision model accepts', () async {
      final t = ScriptedTransport(
        reply: (_) => {
          'type': 'getLoadedModelInfo',
          'info': {
            'modelId': 'd1',
            'modelType': 'llamacpp-decision',
            'handlers': ['decide'],
            'decision': {
              'decisionType': 'laya',
              'noul': 'probability',
              'joint': false,
              'sharedPrefix': true,
              'images': false,
              'audio': false,
              'scoreLevels': {'min': 2, 'max': 10},
              'score': 'expected_level',
              'maxJsonDepth': 8,
              'ctxSize': 4096,
              'maxInputTokens': 512,
              'model': 'laya-multilingual',
            },
          },
        },
      );
      final info = await QvacClient(t).getLoadedModelInfo(modelId: 'd1');
      final d = info.decision!;
      expect(d.decisionType, 'laya');
      expect(d.noul, 'probability');
      expect(d.images, isFalse);
      expect(d.scoreLevels, (min: 2, max: 10));
      expect(d.score, 'expected_level');
      expect(d.maxInputTokens, 512);
      expect(d.ctxSize, 4096);
    });

    test('a chat model has no decision info', () async {
      final t = ScriptedTransport(
        reply: (_) => {
          'type': 'getLoadedModelInfo',
          'info': {'modelId': 'm1', 'modelType': 'llamacpp-completion', 'handlers': <String>[]},
        },
      );
      expect((await QvacClient(t).getLoadedModelInfo(modelId: 'm1')).decision, isNull);
    });
  });

  group('vector index', () {
    ScriptedTransport worker() => ScriptedTransport(
      reply: (p) => switch (p['operation']) {
        'create' || 'load' => {
          'type': 'vectorIndex',
          'operation': p['operation'],
          'indexId': 'ix1',
          'dim': 8,
          'storage': 'turbovec-q3',
          'length': 0,
        },
        'write' || 'sync' => {'type': 'vectorIndex', 'operation': p['operation'], 'path': '/abs/notes.tvim'},
        _ => throw StateError('unexpected ${p['operation']}'),
      },
    );

    test('threads on create and load; 3-bit TurboVec storage', () async {
      final t = worker();
      final c = QvacClient(t);
      final index = await c.createVectorIndex(dim: 8, storage: QvacVectorIndexStorage.TURBOVEC_Q3, threads: 8);
      expect(_lastOf(t), {
        'type': 'vectorIndex',
        'operation': 'create',
        'dim': 8,
        'storage': 'turbovec-q3',
        'threads': 8,
      });
      expect(index.storage, 'turbovec-q3');
      final loaded = await c.loadVectorIndex(path: 'notes.tvim', threads: 2);
      expect(_lastOf(t), {'type': 'vectorIndex', 'operation': 'load', 'path': 'notes.tvim', 'threads': 2});
      // A loaded index reports the storage its snapshot was written with.
      expect(loaded.storage, 'turbovec-q3');
      expect(() => c.createVectorIndex(dim: 8, threads: 0), throwsArgumentError);
      expect(() => c.loadVectorIndex(path: 'x', threads: 257), throwsArgumentError);
    });

    test('sync saves the change; write takes fast durability', () async {
      final t = worker();
      final index = await QvacClient(t).createVectorIndex(dim: 8);
      expect(await index.sync('notes.tvim'), '/abs/notes.tvim');
      expect(_lastOf(t), {'type': 'vectorIndex', 'operation': 'sync', 'indexId': 'ix1', 'path': 'notes.tvim'});
      await index.write('scratch.tvim', durability: 'fast');
      expect(t.sent.last, containsPair('durability', 'fast'));
      await index.write('plain.tvim');
      expect(t.sent.last.containsKey('durability'), isFalse);
      expect(() => index.write('x', durability: 'eventually'), throwsArgumentError);
    });
  });

  group('image generation', () {
    test('initImageMode goes with the init image', () async {
      final t = ScriptedTransport(
        frames: (_) => [
          {'type': 'diffusionStream', 'done': true},
        ],
      );
      final c = QvacClient(t);
      await c
          .diffusion(modelId: 'f1', prompt: 'a red door', initImage: const [1, 2], initImageMode: 'reference')
          .result;
      expect(t.sent.single['initImageMode'], 'reference');
      expect(t.sent.single['initImage'], 'AQI=');
      expect(() => c.diffusion(modelId: 'f1', prompt: 'x', initImageMode: 'initial'), throwsArgumentError);
      expect(
        () => c.diffusion(modelId: 'f1', prompt: 'x', initImage: const [1], initImageMode: 'sideways'),
        throwsArgumentError,
      );
    });
  });

  group('reasoning effort', () {
    test('completion, completionOrchestrate and a batch prompt send it in generationParams', () async {
      final t = ScriptedTransport(
        frames: (p) => [
          {'type': p['type'], 'done': true},
        ],
      );
      final c = QvacClient(t);
      final run = c.completion(
        modelId: 'm1',
        history: const [ChatMessage.user('Explain the tradeoffs.')],
        generationParams: const {'temperature': 0.2},
        reasoningEffort: QvacReasoningEffort.low,
      );
      await run.drain<void>();
      expect(t.sent.single['generationParams'], {'temperature': 0.2, 'reasoningEffort': 'low'});

      final batch = const BatchPrompt(history: [ChatMessage.user('hi')], reasoningEffort: QvacReasoningEffort.max);
      expect(batch.toJson()['generationParams'], {'reasoningEffort': 'max'});
      expect(const BatchPrompt(history: [ChatMessage.user('hi')]).toJson().containsKey('generationParams'), isFalse);

      final t2 = ScriptedTransport(duplex: (p, up) => Stream.value({'type': 'completionOrchestrate', 'done': true}));
      await QvacClient(t2)
          .completionOrchestrate(
            modelId: 'm1',
            history: const [ChatMessage.user('hi')],
            tools: const [],
            toolHandlers: const {},
            reasoningEffort: 'xhigh',
          )
          .drain<void>();
      expect(t2.sent.single['generationParams'], {'reasoningEffort': 'xhigh'});
    });

    test('an unknown level is refused before sending', () {
      final c = QvacClient(ScriptedTransport());
      expect(
        () => c.completion(modelId: 'm1', history: const [ChatMessage.user('hi')], reasoningEffort: 'extreme'),
        throwsArgumentError,
      );
      expect(QvacReasoningEffort.values, ['minimal', 'low', 'medium', 'high', 'xhigh', 'max']);
    });
  });
}
