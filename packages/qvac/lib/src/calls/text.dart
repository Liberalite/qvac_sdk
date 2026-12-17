import 'dart:async';
import 'dart:convert';

import '../client.dart' show newRequestId;
import '../errors.dart';
import '../generated/api.g.dart';
import '../models.dart';
import '../results.dart';
import '../run.dart';
import 'common.dart';

/// The text calls of `@qvac/sdk` 0.27.0 beyond `completion`: `batchCompletion`,
/// `calcTokens`, `decide`, `rerank`, and the worker's tool loop,
/// `completionOrchestrate`.
mixin QvacTextCalls {
  /// The generated calls this mixin is built on.
  QvacApi get api;

  /// Runs several prompts at once through one loaded chat model, which must
  /// be loaded with `modelConfig: {'parallel': 2}` or more (the worker
  /// refuses a batch otherwise). The run streams every prompt's events, each
  /// tagged with its prompt's id; its `result` holds one [CompletionFinal]
  /// per prompt, in prompt order. A prompt without a [BatchPrompt.id] gets
  /// one from the worker (`run.ids`). As the JS `batchCompletion`.
  BatchCompletionRun batchCompletion({
    required String modelId,
    required List<BatchPrompt> prompts,
    bool? captureThinking,
    bool? emitRawDeltas,
    String? toolDialect,
  }) {
    final requestId = newRequestId();
    final folder = _BatchFolder();
    return BatchCompletionRun._(
      folder,
      requestId: requestId,
      open: () => api.batchCompletionStream(
        modelId: modelId,
        prompts: [for (final p in prompts) p.toJson()],
        stream: true,
        captureThinking: captureThinking,
        emitRawDeltas: emitRawDeltas,
        toolDialect: toolDialect,
        requestId: requestId,
      ),
      read: folder.read,
      finish: folder.finish,
    );
  }

  /// The number of tokens a prompt takes, without generating: [text] alone
  /// is counted raw; with [history] or [tools] the model's chat template is
  /// applied and [text], when given, is the last user turn. Tools count only
  /// when the model was loaded with `modelConfig: {'tools': true}`.
  Future<int> calcTokens({
    required String modelId,
    String? text,
    List<ChatMessage>? history,
    List<Map<String, Object?>>? tools,
    Map<String, Object?>? toolSearch,
  }) async {
    if (text == null && (history == null || history.isEmpty)) {
      throw ArgumentError('Pass text, or a history with at least one message');
    }
    final reply = expectReply(
      await api.calcTokens(
        modelId: modelId,
        text: text,
        history: history == null ? null : [for (final m in history) m.toJson()],
        tools: tools,
        toolSearch: toolSearch,
      ),
      'calcTokens',
    );
    final tokens = asInt(reply['tokens']);
    if (tokens == null) throw invalidReply('calcTokens has no token count', reply);
    return tokens;
  }

  /// Answers typed [questions] about one [state] or each of [states] with a
  /// loaded decision model (such as `QvacModels.LAYA_421M_Q8_0`). Returns one
  /// [DecisionResult] per state, in input order: a list of one for [state].
  /// [files] are images or audio clips as `data:` URLs, sent with every
  /// state; they need a model loaded with `projectionModelSrc` whose
  /// [DecisionModelInfo.images] or [DecisionModelInfo.audio] is true.
  /// [requestId] is what `cancel(requestId: ...)` takes. An input too long
  /// for the model fails with `REQUEST_VALIDATION_FAILED`; it is not cut to
  /// fit.
  Future<List<DecisionResult>> decide({
    required String modelId,
    required Map<String, DecisionQuestion> questions,
    Object? state,
    List<Object?>? states,
    List<String>? files,
    String? requestId,
  }) async {
    if ((state == null) == (states == null)) throw ArgumentError('Pass exactly one of state or states');
    if (files != null && files.any((f) => !f.startsWith('data:'))) {
      throw ArgumentError('Each file is a data: URL, such as data:image/png;base64,...');
    }
    final reply = expectReply(
      await api.decide(
        modelId: modelId,
        questions: {for (final MapEntry(:key, :value) in questions.entries) key: value.toJson()},
        state: state,
        states: states,
        files: files,
        requestId: requestId ?? newRequestId(),
      ),
      'decide',
    );
    final result = reply['result'];
    final list = switch (result) {
      final List<Object?> many when states != null && many.length == states.length => many,
      final Map<String, Object?> one when state != null => [one],
      _ => throw invalidReply('decide answered ${result.runtimeType} for ${states?.length ?? 1} states', reply),
    };
    return [for (final r in list) DecisionResult(asMap(r) ?? (throw invalidReply('a decision is not an object')))];
  }

  /// How well each of [documents] answers [query], as a loaded reranker
  /// scores it: one score per document, in input order (higher is better).
  /// [requestId] is what `cancel(requestId: ...)` takes.
  Future<List<double>> rerank({
    required String modelId,
    required String query,
    required List<String> documents,
    String? requestId,
  }) async {
    final reply = expectReply(
      await api.rerank(modelId: modelId, query: query, documents: documents, requestId: requestId ?? newRequestId()),
      'rerank',
    );
    final scores = asList(reply['scores']);
    if (scores.length != documents.length || scores.any((s) => s is! num)) {
      throw invalidReply('rerank sent ${scores.length} scores for ${documents.length} documents', reply);
    }
    return [for (final s in scores) (s! as num).toDouble()];
  }

  /// A chat completion in which the worker runs the tool loop: when the
  /// model calls one of [tools], the worker asks this client, the matching
  /// [toolHandlers] entry answers, and the worker starts the next turn with
  /// the result, up to [maxToolTurns] turns (8 by default, at most 32).
  ///
  /// The run streams every turn's events; its `result` is the last turn's
  /// answer with the number of turns and each tool call made. A handler that
  /// throws, or a tool with no handler, is reported to the model as the
  /// tool's error, in words. The model calls tools only when it was loaded
  /// with `modelConfig: {'tools': true}`. [kvCache] (`true`, or a key of your
  /// own) keeps the prompt cache between calls, as on [QvacClient.completion];
  /// so does [reasoningEffort]. The JS SDK 0.27.0 has no function for this
  /// contract method; the name is the contract's.
  CompletionOrchestrateRun completionOrchestrate({
    required String modelId,
    required List<ChatMessage> history,
    required List<Map<String, Object?>> tools,
    required Map<String, QvacToolHandler> toolHandlers,
    int? maxToolTurns,
    Map<String, Object?>? generationParams,
    String? reasoningEffort,
    bool? captureThinking,
    Map<String, Object?>? toolSearch,
    String? toolDialect,
    bool? emitRawDeltas,
    Object? kvCache,
    Map<String, Object?>? responseFormat,
  }) {
    final params = withReasoningEffort(generationParams, reasoningEffort);
    final requestId = newRequestId();
    final results = StreamController<List<int>>();
    final calls = <ToolCallRecord>[];
    var folder = CompletionFolder();
    var turn = 0;
    String? stopReason;

    Future<void> answer(Map<String, Object?> callback) async {
      final callId = asString(callback['callId']) ?? '';
      final name = asString(callback['name']) ?? '';
      final arguments = asMap(callback['arguments']) ?? const {};
      final handler = toolHandlers[name];
      Map<String, Object?> line;
      if (handler == null) {
        line = {'callId': callId, 'error': 'No tool named "$name" is available.'};
      } else {
        try {
          line = {'callId': callId, 'result': await handler(arguments)};
        } on Object catch (e) {
          line = {'callId': callId, 'error': '$e'};
        }
      }
      String encoded;
      try {
        encoded = jsonEncode(line);
      } on JsonUnsupportedObjectError {
        encoded = jsonEncode({'callId': callId, 'error': 'The tool "$name" returned a value that is not JSON.'});
      }
      calls.add(
        ToolCallRecord(
          callId: callId,
          name: name,
          arguments: arguments,
          result: line['result'],
          error: asString(line['error']),
        ),
      );
      if (!results.isClosed) results.add(utf8.encode('$encoded\n'));
    }

    return CompletionOrchestrateRun(
      requestId: requestId,
      open: () => api.completionOrchestrate(
        modelId: modelId,
        history: [for (final m in history) m.toJson()],
        tools: tools,
        stream: true,
        maxToolTurns: maxToolTurns,
        generationParams: params,
        captureThinking: captureThinking,
        toolSearch: toolSearch,
        toolDialect: toolDialect,
        emitRawDeltas: emitRawDeltas,
        kvCache: kvCache,
        responseFormat: responseFormat,
        requestId: requestId,
        upstream: results.stream,
      ),
      read: (frame, emit) {
        final at = asInt(frame['turn']);
        if (at != null && at != turn) {
          turn = at;
          folder = CompletionFolder();
        }
        if (frame['events'] is List) folder.read(frame, emit);
        if (asMap(frame['toolCallback']) case final callback?) {
          unawaited(answer(callback));
        }
        if (frame['done'] != true) return false;
        stopReason = asString(frame['stopReason']);
        return true;
      },
      finish: () {
        unawaited(results.close());
        return CompletionOrchestrateResult(
          completion: folder.finish(),
          turns: turn + 1,
          toolCalls: List.unmodifiable(calls),
          reachedMaxToolTurns: stopReason == 'maxToolTurns',
        );
      },
    );
  }
}

/// Answers one tool call of [QvacTextCalls.completionOrchestrate]: gets the
/// call's arguments and returns any JSON value, which the model reads.
typedef QvacToolHandler = FutureOr<Object?> Function(Map<String, Object?> arguments);

/// How hard a reasoning model thinks, the `reasoningEffort` of
/// [QvacClient.completion], [QvacTextCalls.completionOrchestrate] and
/// [BatchPrompt]. Each model takes only some of these.
abstract final class QvacReasoningEffort {
  static const String minimal = 'minimal';
  static const String low = 'low';
  static const String medium = 'medium';
  static const String high = 'high';
  static const String xhigh = 'xhigh';
  static const String max = 'max';
  static const List<String> values = [minimal, low, medium, high, xhigh, max];
}

// ----------------------------------------------------------------- batches

/// One prompt of a [QvacTextCalls.batchCompletion], the JS `BatchPrompt`.
class BatchPrompt {
  const BatchPrompt({
    required this.history,
    this.id,
    this.generationParams,
    this.reasoningEffort,
    this.responseFormat,
    this.tools,
    this.toolSearch,
  });

  /// The id its events and result carry; the worker picks one when null.
  final String? id;
  final List<ChatMessage> history;
  final Map<String, Object?>? generationParams;

  /// How hard a reasoning model thinks for this prompt, as on
  /// [QvacClient.completion].
  final String? reasoningEffort;
  final Map<String, Object?>? responseFormat;
  final List<Map<String, Object?>>? tools;
  final Map<String, Object?>? toolSearch;

  Map<String, Object?> toJson() => {
    'id': ?id,
    'history': [for (final m in history) m.toJson()],
    'generationParams': ?withReasoningEffort(generationParams, reasoningEffort),
    'responseFormat': ?responseFormat,
    if (tools != null && tools!.isNotEmpty) 'tools': tools,
    'toolSearch': ?toolSearch,
  };
}

/// One event of a batch, tagged with the id of the prompt it belongs to.
class BatchCompletionEvent {
  const BatchCompletionEvent(this.id, this.event);
  final String id;
  final CompletionEvent event;

  @override
  String toString() => 'BatchCompletionEvent($id, ${event.type.name})';
}

/// One prompt's whole answer, the JS `BatchCompletionResult` (its `final`
/// is [completion]: `final` is a reserved word in Dart).
class BatchCompletionResult {
  const BatchCompletionResult({required this.id, required this.completion});
  final String id;
  final CompletionFinal completion;
}

/// The whole batch: each prompt's answer in prompt order, and the batch's
/// own numbers (the worker reports none per prompt).
class BatchCompletionSummary {
  const BatchCompletionSummary({required this.ids, required this.results, this.stats});
  final List<String> ids;
  final List<BatchCompletionResult> results;
  final CompletionStats? stats;
}

/// A running batch: every prompt's events as they come (the JS `events`) and
/// the [BatchCompletionSummary]. One prompt that fails or is cancelled fails
/// [results]; [byId] still answers for every other prompt.
class BatchCompletionRun extends QvacRun<BatchCompletionEvent, BatchCompletionSummary> {
  BatchCompletionRun._(
    this._folder, {
    required super.requestId,
    required super.open,
    required super.read,
    required super.finish,
  });

  final _BatchFolder _folder;

  Stream<BatchCompletionEvent> get events => this;
  Future<List<String>> get ids => result.then((s) => s.ids, onError: (Object _) => _folder.ids);
  Future<List<BatchCompletionResult>> get results => result.then((s) => s.results);
  Future<CompletionStats?> get stats => result.then((s) => s.stats);

  /// The answer to the prompt with [id] (the JS `byId(id).final`). Its
  /// events are the run's events with that id.
  Future<CompletionFinal> byId(String id) => result.then(
    (_) => _folder.finalOf(id),
    onError: (Object e, StackTrace st) => _folder.finalOf(id, runError: e, runStack: st),
  );
}

class _BatchFolder {
  final _folders = <String, CompletionFolder>{};
  final _failures = <String, Object>{};
  final _finals = <String, CompletionFinal>{};
  List<String> ids = const [];
  CompletionStats? _stats;
  bool _settled = false;

  bool read(Map<String, Object?> frame, void Function(BatchCompletionEvent) emit) {
    if (frame['ids'] case final List<Object?> list) ids = List.unmodifiable(list.whereType<String>());
    for (final item in asList(frame['events'])) {
      final id = asString(asMap(item)?['id']);
      final event = asMap(asMap(item)?['event']);
      if (id == null || event == null) throw invalidReply('a batch event has no id or event', frame);
      emit(BatchCompletionEvent(id, CompletionEvent.fromJson(event)));
      if (_failures.containsKey(id)) continue;
      try {
        (_folders[id] ??= CompletionFolder()).read({
          'events': [event],
        }, (_) {});
      } on Object catch (e) {
        _failures[id] = e;
      }
    }
    if (asMap(frame['stats']) case final stats?) _stats = CompletionStats(stats);
    return frame['done'] == true;
  }

  BatchCompletionSummary finish() {
    final order = ids.isEmpty ? _folders.keys.toList() : ids;
    Object? first;
    final results = <BatchCompletionResult>[];
    for (final id in order) {
      if (_failures[id] case final failure?) {
        first ??= failure;
        continue;
      }
      final done = (_folders[id] ?? CompletionFolder()).finish();
      if (done.stopReason == 'cancelled') {
        first ??= _failures[id] = QvacException.plain('CANCELLED', details: {'promptId': id});
        continue;
      }
      _finals[id] = done;
      results.add(BatchCompletionResult(id: id, completion: done));
    }
    if (ids.isEmpty) ids = List.unmodifiable(order);
    _settled = true;
    if (first != null) throw first;
    return BatchCompletionSummary(ids: ids, results: List.unmodifiable(results), stats: _stats);
  }

  CompletionFinal finalOf(String id, {Object? runError, StackTrace? runStack}) {
    if (_finals[id] case final done?) return done;
    if (_failures[id] case final failure?) throw failure;
    // Before the batch settled, the stream itself failed: that is the answer.
    if (!_settled && runError != null) Error.throwWithStackTrace(runError, runStack ?? StackTrace.current);
    throw QvacException.plain('BATCH_PROMPT_NOT_FOUND', details: {'promptId': id, 'ids': ids});
  }
}

// ---------------------------------------------------------------- the tool loop

/// One tool call the worker asked this client to run, and what it answered.
class ToolCallRecord {
  const ToolCallRecord({required this.callId, required this.name, required this.arguments, this.result, this.error});
  final String callId;
  final String name;
  final Map<String, Object?> arguments;

  /// What the handler returned; null when it failed.
  final Object? result;

  /// Why the call failed, as the model read it; null when it worked.
  final String? error;
}

/// The end of a [QvacTextCalls.completionOrchestrate] run.
class CompletionOrchestrateResult {
  const CompletionOrchestrateResult({
    required this.completion,
    required this.turns,
    required this.toolCalls,
    required this.reachedMaxToolTurns,
  });

  /// The last turn's answer.
  final CompletionFinal completion;

  /// How many turns the worker ran.
  final int turns;

  /// Every tool call answered on the way, in order.
  final List<ToolCallRecord> toolCalls;

  /// True when the loop stopped at `maxToolTurns` with the model still
  /// asking for a tool.
  final bool reachedMaxToolTurns;
}

/// A running tool loop: every turn's events (text deltas, tool calls, stats)
/// and the [CompletionOrchestrateResult].
class CompletionOrchestrateRun extends QvacRun<CompletionEvent, CompletionOrchestrateResult> {
  CompletionOrchestrateRun({required super.requestId, required super.open, required super.read, required super.finish});

  Stream<CompletionEvent> get events => this;
}

// ---------------------------------------------------------------- decisions

/// One question of [QvacTextCalls.decide], keyed by its name in the map.
/// [instructions] say what the question asks: most decision models need
/// them, a few have a default or refuse them.
class DecisionQuestion {
  /// Pick one of [criteria]: each option's key mapped to what it means.
  /// The answer's [DecisionAnswer.choice] is the key picked.
  DecisionQuestion.choice({Object? instructions, required Map<String, Object?> criteria})
    : _json = {'type': 'choice', 'instructions': ?instructions, 'criteria': criteria};

  /// Score against [criteria], the levels of the scale, lowest first. The
  /// model's [DecisionModelInfo.scoreLevels] bounds how many it takes.
  DecisionQuestion.score({Object? instructions, required List<Object> criteria})
    : _json = {'type': 'score', 'instructions': ?instructions, 'criteria': criteria};

  /// A yes-or-no question answered as a number from 0 to 1 ("noul"): the
  /// probability of true, or a normalized rating, as the model's
  /// [DecisionModelInfo.noul] says. [whenTrue] and [whenFalse] say what each
  /// answer means.
  DecisionQuestion.noul({Object? instructions, Object? whenTrue, Object? whenFalse})
    : _json = {
        'type': 'noul',
        'instructions': ?instructions,
        if (whenTrue != null || whenFalse != null) 'criteria': {'true': ?whenTrue, 'false': ?whenFalse},
      };

  final Map<String, Object?> _json;
  Map<String, Object?> toJson() => _json;
}

/// One answer of a [DecisionResult]. [type] says which fields are set:
/// `choice` ([choice], [probabilities], [confidence]), `score` ([score],
/// [legend], [probabilities], [confidence]) or `noul` ([noul]).
class DecisionAnswer {
  const DecisionAnswer(this.raw);

  /// Every field the worker sent.
  final Map<String, Object?> raw;

  String get type => asString(raw['type']) ?? '';

  /// How sure the model is, for `choice` and `score` answers.
  double? get confidence => asDouble(raw['confidence']);

  /// The key of the option picked, for a `choice` question.
  String? get choice => asString(raw['choice']);

  /// The expected level (or the median level, as the model's
  /// [DecisionModelInfo.score] says), for a `score` question.
  double? get score => asDouble(raw['score']);

  /// Each level's description as the model read it, by level index, for a
  /// `score` question.
  Map<String, Object?> get legend => asMap(raw['legend']) ?? const {};

  /// Each option's probability, for `choice` and `score` questions.
  Map<String, double> get probabilities => {
    for (final MapEntry(:key, :value) in (asMap(raw['probabilities']) ?? const {}).entries)
      if (value is num) key: value.toDouble(),
  };

  /// The answer to a `noul` question, from 0 to 1.
  double? get noul => asDouble(raw['noul']);
}

/// The token use of one decision.
class DecisionUsage {
  const DecisionUsage(this.raw);
  final Map<String, Object?> raw;

  int get inputTokens => asInt(raw['inputTokens']) ?? 0;
  int get outputTokens => asInt(raw['outputTokens']) ?? 0;
}

/// The answers about one state, the JS `DecisionResult`.
class DecisionResult {
  const DecisionResult(this.raw);
  final Map<String, Object?> raw;

  /// The model that answered.
  String get model => asString(raw['model']) ?? '';

  /// Each question's answer, by the question's name.
  Map<String, DecisionAnswer> get answers => {
    for (final MapEntry(:key, :value) in (asMap(raw['answers']) ?? const {}).entries)
      if (asMap(value) case final a?) key: DecisionAnswer(a),
  };
  DecisionUsage get usage => DecisionUsage(asMap(raw['usage']) ?? const {});
}
