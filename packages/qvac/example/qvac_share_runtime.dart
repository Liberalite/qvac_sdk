// Two programs, one QVAC worker (new in QVAC 0.27.0). This program starts
// the worker, loads an embedding model, and hands a second copy of itself a
// one-time pass on its standard input. That copy connects with
// `connectSession`, embeds a text as a session limited to embeddings, and
// exits; it never starts a worker or loads a model of its own. Meanwhile
// this program watches readiness and, while the other is connected, shows
// each session's use.
//
//   dart run example/qvac_share_runtime.dart
//
// macOS and Linux. Loads EMBEDDINGGEMMA_300M_Q4_0 (280.5 MB, downloaded on
// first use).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qvac/io.dart';

import 'common.dart';

Future<void> main(List<String> args) async {
  if (args.contains('--caller')) return caller();
  final client = await startClient();
  final watch = client.watchReadiness().listen((r) {
    final ready = [
      for (final c in r.capabilities)
        if (c.isReady) c.id,
    ];
    stdout.writeln('readiness: runtime ${r.runtime.state}, ready: ${ready.isEmpty ? 'nothing' : ready.join(', ')}');
  });
  try {
    final model = await loadFor(client, 'EMBEDDINGGEMMA_300M_Q4_0', QvacModelType.llamacppEmbedding);
    final access = await client.mintSessionToken(
      grant: const ['embedding/embed'],
      limits: SessionLimits(maxActiveRequests: 1, maxQueuedRequests: 2),
      name: 'second program',
    );
    stdout.writeln('pass for session ${access.sessionId}, good until ${access.expiresAt}');

    // The pass goes over a channel only the other program reads: its stdin.
    final other = await Process.start(Platform.resolvedExecutable, [Platform.script.toFilePath(), '--caller']);
    other.stdin.writeln(jsonEncode({'descriptor': access.descriptor, 'modelId': model}));
    final connected = Completer<void>();
    final out = other.stdout.transform(utf8.decoder).transform(const LineSplitter()).forEach((line) {
      stdout.writeln('  [second] $line');
      if (line.startsWith('connected') && !connected.isCompleted) connected.complete();
    });
    final err = other.stderr.transform(utf8.decoder).forEach((s) => stderr.write('  [second] $s'));

    // While it is connected, the owner sees its session, limits and use.
    await Future.any([connected.future, other.exitCode]);
    for (final s in (await client.getSessionUsage()).sessions) {
      final limits = s.limits == null ? '' : ', limits ${s.limits!.toJson()}';
      stdout.writeln(
        'usage: ${s.sessionId}${s.name == null ? '' : ' (${s.name})'}: '
        '${s.activeRequests} active, ${s.queuedRequests} queued, ${s.models.length} model leases$limits',
      );
    }
    other.stdin.writeln('go');
    await other.stdin.close();
    final code = await other.exitCode;
    await (out, err).wait;
    stdout.writeln('the second program exited with $code');
    exitCode = code;
  } finally {
    await watch.cancel();
    await client.close();
  }
}

/// The second program: reads the pass, connects, embeds, closes.
Future<void> caller() async {
  final lines = StreamIterator(stdin.transform(utf8.decoder).transform(const LineSplitter()));
  if (!await lines.moveNext()) return;
  final handoff = jsonDecode(lines.current) as Map<String, Object?>;
  final clock = Stopwatch()..start();
  final session = await connectSession(handoff['descriptor']! as String, client: 'qvac_share_runtime example');
  stdout.writeln(
    'connected as session ${session.sessionId} in ${clock.elapsedMilliseconds} ms, grant ${session.grant}',
  );
  try {
    await lines.moveNext(); // the owner says go once it has looked
    final result = await session.embed(modelId: handoff['modelId']! as String, text: 'Two programs, one worker.');
    stdout.writeln('embedded: ${result.embedding.length} numbers, no worker or model of its own');
    try {
      await session.suspend();
    } on QvacException catch (e) {
      stdout.writeln('pausing the worker is refused: ${e.message}');
    }
  } finally {
    await session.close();
    await lines.cancel();
  }
}
