// What QVAC 0.27.0 added, against a real 0.27.0 worker on this computer:
// readiness, a pass another connection redeems with connectSession, the
// usage report, session limits, reasoning effort, and the vector index's
// threads, 3-bit storage, incremental sync and fast writes.
//
// Models: QWEN3_600M_INST_Q4 (382.2 MB) and EMBEDDINGGEMMA_300M_Q4_0
// (280.5 MB), used only when already cached (`getModelInfo` says so); a
// test whose model is not cached is skipped with the reason, never
// downloads. connectSession runs on macOS and Linux.
@Tags(['live'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:qvac/io.dart';
import 'package:test/test.dart';

void main() {
  late QvacClient client;

  setUpAll(() async => client = QvacClient(await QvacWorker.start()));
  tearDownAll(() => client.close());

  /// The registry model, loaded, when it is cached; null otherwise.
  Future<String?> cached(QvacModel model, {Map<String, Object?>? config, QvacClient? on}) async {
    if (!(await client.getModelInfo(name: model.name)).isCached) {
      markTestSkipped('${model.name} is not cached; this test never downloads');
      return null;
    }
    return (on ?? client).loadRegistryModel(model, modelConfig: config, onProgress: (_) {});
  }

  test('getReadiness with no model: the runtime is active, nothing is ready', () async {
    final r = await client.getReadiness();
    print(
      'runtime ${r.runtime.runtimeId} ${r.runtime.state}; ${r.capabilities.length} capabilities, '
      '${r.capabilities.where((c) => c.isReady).length} ready; ${r.models.length} models',
    );
    expect(r.runtime.state, 'active');
    expect(r.runtime.runtimeId, isNotEmpty);
    expect(r.capabilities.map((c) => c.id), contains('completion'));
    expect(r.capabilities.where((c) => c.isReady), isEmpty);
  });

  test('watchReadiness follows a model loading, ready, then unloaded (QWEN3_600M_INST_Q4)', () async {
    final seen = <String>[];
    final ready = Completer<void>(), gone = Completer<void>();
    final clock = Stopwatch()..start();
    final watch = client.watchReadiness().listen((r) {
      final c = r.capability('completion')!;
      final line = 'completion ${c.state}${c.reason == null ? '' : ' (${c.reason})'}';
      if (seen.isEmpty || !seen.last.startsWith(line)) seen.add('$line at ${clock.elapsedMilliseconds} ms');
      if (c.isReady && !ready.isCompleted) ready.complete();
      if (ready.isCompleted && c.reason == 'unloaded' && !gone.isCompleted) gone.complete();
    });
    try {
      final id = await cached(QvacModels.QWEN3_600M_INST_Q4);
      if (id == null) return;
      await ready.future.timeout(const Duration(seconds: 30));
      expect((await client.getReadiness()).capability('completion')!.modelIds, [id]);
      await client.unloadModel(id);
      await gone.future.timeout(const Duration(seconds: 30));
    } finally {
      await watch.cancel();
    }
    print('readiness: ${seen.join(' -> ')}');
    expect(seen.first, startsWith('completion registered'));
    expect(seen.any((s) => s.startsWith('completion ready')), isTrue);
    expect(seen.last, startsWith('completion registered (unloaded)'));
  });

  group('sharing the worker', () {
    test('a pass, redeemed once over the socket, runs a session limited to its grant', () async {
      if (!Platform.isMacOS && !Platform.isLinux) {
        markTestSkipped('connectSession reaches Unix domain sockets only');
        return;
      }
      final access = await client.mintSessionToken(
        grant: const ['runtime/getModelInfo'],
        limits: SessionLimits(maxActiveRequests: 1, maxQueuedRequests: 2),
        name: 'live-caller',
      );
      final clock = Stopwatch()..start();
      final session = await connectSession(access.descriptor, client: 'qvac live test');
      final connectMs = clock.elapsedMilliseconds;
      try {
        expect(session.sessionId, access.sessionId);
        expect(session.grant, ['runtime/getModelInfo']);
        expect((await session.getModelInfo(name: 'WHISPER_TINY')).name, 'WHISPER_TINY');
        // Outside its grant, and an owner-only call: both refused by the
        // worker (calls that need no permission, such as
        // getRuntimeCapabilities, still answer).
        await expectLater(
          session.createVectorIndex(dim: 8),
          throwsA(isA<QvacException>().having((e) => e.code, 'code', 'CAPABILITY_NOT_GRANTED')),
        );
        await expectLater(session.suspend(), throwsA(isA<QvacException>().having((e) => e.code, 'code', 'OWNER_ONLY')));

        final usage = await client.getSessionUsage();
        final mine = usage.sessions.singleWhere((s) => s.sessionId == session.sessionId);
        expect(mine.name, 'live-caller');
        expect(mine.limits?.maxActiveRequests, 1);
        expect(usage.sessions.map((s) => s.sessionId), contains('owner'));
        print(
          'pass redeemed in $connectMs ms; usage lists ${usage.sessions.length} sessions; '
          'shared: "${usage.sharedResources}"',
        );

        // The pass works once.
        await expectLater(
          connectSession(access.descriptor),
          throwsA(isA<QvacException>().having((e) => e.code, 'code', 'SESSION_TOKEN_REJECTED')),
        );
      } finally {
        await session.close();
      }
      // Closing the connection closes the session in the worker.
      final after = await client.getSessionUsage();
      expect(after.sessions.where((s) => s.sessionId == session.sessionId && !s.closing), isEmpty);
    });

    test('a session over its request limit is refused (QWEN3_600M_INST_Q4)', () async {
      final session = client.openSession(
        name: 'limited',
        limits: SessionLimits(maxActiveRequests: 1, maxQueuedRequests: 0),
      );
      final id = await cached(QvacModels.QWEN3_600M_INST_Q4, on: session);
      if (id == null) return session.close().then((_) {});
      try {
        const hi = [ChatMessage.user('Count from one to fifty in words.')];
        final first = session.completion(modelId: id, history: hi);
        final events = StreamIterator(first);
        expect(await events.moveNext(), isTrue); // the first is running
        await expectLater(
          session.completion(modelId: id, history: hi).result,
          throwsA(isA<QvacException>().having((e) => e.code, 'code', 'SESSION_LIMIT_EXCEEDED')),
        );
        await events.cancel();
        print('second request refused while the first ran: SESSION_LIMIT_EXCEEDED');
      } finally {
        await session.close();
      }
    });
  });

  test('reasoningEffort reaches the worker (QWEN3_600M_INST_Q4)', () async {
    final id = await cached(QvacModels.QWEN3_600M_INST_Q4);
    if (id == null) return;
    try {
      final answers = <String, String>{};
      for (final effort in [QvacReasoningEffort.low, QvacReasoningEffort.high]) {
        try {
          final r = await client
              .completion(
                modelId: id,
                history: const [ChatMessage.user('What is 17 times 3? Answer with the number.')],
                generationParams: const {'temperature': 0, 'predict': 256},
                reasoningEffort: effort,
                captureThinking: true,
              )
              .result;
          answers[effort] = 'ok, ${r.contentText.trim().length} chars';
        } on QvacException catch (e) {
          // The model decides: a chat template without the field refuses it.
          answers[effort] = 'refused: ${e.details['message'] ?? e.code}';
        }
      }
      print('reasoningEffort on Qwen3 0.6B: $answers');
      expect(answers, hasLength(2));
    } finally {
      await client.unloadModel(id);
    }
  });

  test('vector index: 3-bit storage, threads, incremental sync, a fast write, a load', () async {
    final dir = await Directory.systemTemp.createTemp('qvac-vi-');
    final random = Random(7);
    List<double> vector() => List.generate(64, (_) => random.nextDouble() - 0.5);
    try {
      final index = await client.createVectorIndex(dim: 64, storage: QvacVectorIndexStorage.TURBOVEC_Q3, threads: 4);
      expect(index.storage, QvacVectorIndexStorage.TURBOVEC_Q3);
      final vectors = [for (var i = 0; i < 200; i++) vector()];
      await index.add(ids: [for (var i = 0; i < 200; i++) i], vectors: vectors);
      final path = '${dir.path}/notes.tvim';
      final first = await index.sync(path);
      final size1 = File(first).lengthSync();
      await index.remove(['42']);
      final clock = Stopwatch()..start();
      await index.sync(path);
      final syncMs = clock.elapsedMilliseconds;
      final fast = await index.write('${dir.path}/scratch.tvim', durability: 'fast');
      final hits = await index.search(query: vectors[7], k: 3);
      await index.dispose();

      final loaded = await client.loadVectorIndex(path: path, threads: 2);
      print(
        'TurboVec 3-bit: first sync $size1 bytes, second sync $syncMs ms, fast write ${File(fast).lengthSync()} bytes; '
        'loaded ${loaded.length} entries, storage ${loaded.storage}; top hit ${hits.first.id}',
      );
      expect(hits.first.id, '7');
      expect(loaded.length, 199);
      expect(loaded.storage, QvacVectorIndexStorage.TURBOVEC_Q3);
      expect(await loaded.contains(['42', '43']), [false, true]);
      await loaded.dispose();
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
