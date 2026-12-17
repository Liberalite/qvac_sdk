import 'dart:async';

import 'calls/common.dart';
import 'client.dart';
import 'errors.dart';
import 'transport.dart';

/// A caller session on the worker, the JS `QvacSession` from `openSession`.
///
/// Several parts of an app (a chat, a background job, a plugin) can share
/// one worker through their own sessions: each session's models are leased
/// to it, its requests are its own (another session cannot cancel them), and
/// [close] cancels what is still running and releases its leases, while a
/// model another session holds stays loaded. [grant] limits what the session
/// may do, and [limits] how many of its requests run and wait at once.
///
/// A session is a [QvacClient]: every call made on it runs as the session.
/// It is usable at once; calls wait for [opened]. Calls only the worker's
/// owner may make (`openSession`, `suspend`, `resume`, `deleteCache`,
/// `cleanupStorage`, `startRpcServer`, `stopRpcServer`) fail with code
/// `OWNER_ONLY`.
class QvacSession extends QvacClient {
  QvacSession._(this._session, this.name, this.grant, this.limits) : super(_session);

  /// Opens a session over [owner], the worker's own transport.
  factory QvacSession.open(QvacTransport owner, {String? name, List<String>? grant, SessionLimits? limits}) {
    final transport = _SessionTransport(owner, newRequestId());
    transport.opened = owner
        .call({
          'type': 'openSession',
          'sessionId': transport.sessionId,
          if (name != null && name.isNotEmpty) 'name': name,
          'grant': ?grant,
          'limits': ?limits?.toJson(),
        })
        .then((reply) {
          expectReply(reply, 'openSession');
          if (reply['success'] != true) throw QvacException.plain('SESSION_NOT_OPEN', details: reply);
        });
    transport.opened.ignore(); // each call reports a failed open itself
    return QvacSession._(transport, name, grant == null ? null : List.unmodifiable(grant), limits);
  }

  final _SessionTransport _session;

  /// The session's id; every call made on it carries it.
  String get sessionId => _session.sessionId;

  /// Labels the session in the worker's logs.
  final String? name;

  /// The permissions the session was limited to; null for all of them.
  final List<String>? grant;

  /// How many of its requests may run and wait at once; null for no limit.
  /// A request over it fails with code `SESSION_LIMIT_EXCEEDED`.
  final SessionLimits? limits;

  /// A session's [watchReadiness] ends when the session closes; the worker
  /// keeps running.
  @override
  bool get ownsRuntime => false;

  /// Completes when the worker has opened the session, or fails with why it
  /// would not (`SESSION_ID_CONFLICT`, `SESSION_GRANT_INVALID`).
  Future<void> get opened => _session.opened;

  /// Whether [close] was called.
  bool get isClosed => _session.closed;

  /// A session cannot open another one; open it on the worker's own client.
  @override
  QvacSession openSession({String? name, List<String>? grant, SessionLimits? limits}) =>
      throw QvacException.plain('OWNER_ONLY', details: const {'call': 'openSession'});

  /// Only the worker's owner hands out passes.
  @override
  Future<SessionAccess> mintSessionToken({required List<String> grant, SessionLimits? limits, String? name}) =>
      throw QvacException.plain('OWNER_ONLY', details: const {'call': 'mintSessionToken'});

  /// Only the worker's owner sees every session's use.
  @override
  Future<SessionUsageReport> getSessionUsage() =>
      throw QvacException.plain('OWNER_ONLY', details: const {'call': 'getSessionUsage'});

  /// Closes the session on the worker: its running requests are cancelled
  /// and its model leases released (a model another session holds stays
  /// loaded). The worker itself keeps running. Later calls on this session
  /// fail with code `SESSION_INVALIDATED`.
  @override
  Future<SessionClosed> close() async {
    if (_session.closed) throw QvacException.plain('SESSION_INVALIDATED', details: {'sessionId': sessionId});
    try {
      await _session.opened;
      final reply = expectReply(
        await _session.owner.call({'type': 'closeSession', 'sessionId': sessionId}),
        'closeSession',
      );
      if (reply['success'] != true) throw QvacException.plain('SESSION_NOT_OPEN', details: reply);
      return SessionClosed(
        cancelled: asInt(reply['cancelled']) ?? 0,
        releasedModels: asStrings(reply['releasedModels']),
      );
    } finally {
      // The worker stops taking the session as soon as the close reaches it,
      // so a close whose reply was lost still ends it here too, as in the JS.
      _session.closed = true;
    }
  }
}

/// What closing a session ended.
class SessionClosed {
  const SessionClosed({required this.cancelled, required this.releasedModels});

  /// Requests that were still running and were cancelled.
  final int cancelled;

  /// Models whose lease this session held, by id.
  final List<String> releasedModels;
}

/// How many requests of a session may run and wait at once, the JS
/// `SessionLimits`. A request over them fails with `SESSION_LIMIT_EXCEEDED`,
/// and another session's request takes a free slot first.
class SessionLimits {
  SessionLimits({this.maxActiveRequests, this.maxQueuedRequests}) {
    if (maxActiveRequests case final n? when n < 1) {
      throw ArgumentError.value(n, 'maxActiveRequests', 'must be 1 or more');
    }
    if (maxQueuedRequests case final n? when n < 0) {
      throw ArgumentError.value(n, 'maxQueuedRequests', 'must be 0 or more');
    }
  }

  /// Requests that may run at once: from when a model takes one until its
  /// native work stops.
  final int? maxActiveRequests;

  /// Requests that may wait at once, for a free place or for a model.
  final int? maxQueuedRequests;

  Map<String, Object?> toJson() => {'maxActiveRequests': ?maxActiveRequests, 'maxQueuedRequests': ?maxQueuedRequests};

  static SessionLimits? fromJson(Object? json) => switch (asMap(json)) {
    final m? => SessionLimits(
      maxActiveRequests: asInt(m['maxActiveRequests']),
      maxQueuedRequests: asInt(m['maxQueuedRequests']),
    ),
    null => null,
  };
}

/// A one-time pass from [QvacClient.mintSessionToken], the JS `SessionAccess`.
class SessionAccess {
  const SessionAccess({
    required this.descriptor,
    required this.sessionId,
    required this.runtimeId,
    required this.expiresAt,
  });

  /// What the other program passes to `connectSession`. It holds the pass:
  /// hand it over a channel only that program reads, never log it.
  final String descriptor;

  /// The id the session gets once the other program connects.
  final String sessionId;
  final String runtimeId;

  /// After this the pass opens nothing.
  final DateTime expiresAt;

  @override
  String toString() => 'SessionAccess(sessionId: $sessionId, expiresAt: $expiresAt)';
}

/// What [QvacClient.getSessionUsage] reports, the JS `SessionUsageReport`.
class SessionUsageReport {
  const SessionUsageReport(this.raw);
  final Map<String, Object?> raw;

  /// One entry for the owner (session id `owner`) and one per open session.
  List<SessionUsage> get sessions => [for (final u in asList(raw['sessions'])) SessionUsage(asMap(u) ?? const {})];

  /// What the worker cannot divide by session, such as the memory of a
  /// model several sessions use.
  String get sharedResources => asString(raw['sharedResources']) ?? '';
}

/// One session's use, the JS `SessionUsage`.
class SessionUsage {
  const SessionUsage(this.raw);
  final Map<String, Object?> raw;

  /// The session's id; `owner` for the worker's owner.
  String get sessionId => asString(raw['sessionId']) ?? '';
  String? get name => asString(raw['name']);

  /// When it opened; null for the owner.
  DateTime? get openedAt => switch (raw['openedAt']) {
    final num ms => DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
    _ => null,
  };
  SessionLimits? get limits => SessionLimits.fromJson(raw['limits']);

  /// True while it closes: its requests are being cancelled.
  bool get closing => asBool(raw['closing']) ?? false;
  int get activeRequests => asInt(raw['activeRequests']) ?? 0;
  int get queuedRequests => asInt(raw['queuedRequests']) ?? 0;
  List<SessionRequestUsage> get requests => [
    for (final r in asList(raw['requests'])) SessionRequestUsage(asMap(r) ?? const {}),
  ];

  /// The models it holds a lease on.
  List<SessionModelUsage> get models => [
    for (final m in asList(raw['models'])) SessionModelUsage(asMap(m) ?? const {}),
  ];
}

/// One request of a [SessionUsage], the JS `SessionRequestUsage`.
class SessionRequestUsage {
  const SessionRequestUsage(this.raw);
  final Map<String, Object?> raw;

  String get requestId => asString(raw['requestId']) ?? '';

  /// The kind of work, such as `completion` or `loadModel`.
  String get kind => asString(raw['kind']) ?? '';
  String? get modelId => asString(raw['modelId']);

  /// `queued` or `active`.
  String get state => asString(raw['state']) ?? '';

  /// When it entered [state].
  DateTime get since => DateTime.fromMillisecondsSinceEpoch(asInt(raw['since']) ?? 0);
}

/// One model lease of a [SessionUsage], the JS `SessionModelUsage`.
class SessionModelUsage {
  const SessionModelUsage(this.raw);
  final Map<String, Object?> raw;

  String get modelId => asString(raw['modelId']) ?? '';

  /// Sessions, the owner included, holding a lease on it: it stays loaded
  /// until the last one is released.
  int get leases => asInt(raw['leases']) ?? 0;
}

/// Stamps every payload with the session's id, after the session is open.
class _SessionTransport implements QvacTransport {
  _SessionTransport(this.owner, this.sessionId);

  final QvacTransport owner;
  final String sessionId;
  late Future<void> opened;
  bool closed = false;

  Map<String, Object?> _stamp(Map<String, Object?> payload) => {...payload, 'sessionId': sessionId};

  Future<void> _ready() async {
    if (closed) throw QvacException.plain('SESSION_INVALIDATED', details: {'sessionId': sessionId});
    await opened;
  }

  @override
  Future<Map<String, Object?>> call(Map<String, Object?> payload) async {
    await _ready();
    return owner.call(_stamp(payload));
  }

  @override
  Stream<Map<String, Object?>> callStream(Map<String, Object?> payload) =>
      Stream.fromFuture(_ready()).asyncExpand((_) => owner.callStream(_stamp(payload)));

  @override
  Stream<Map<String, Object?>> callDuplex(Map<String, Object?> payload, Stream<List<int>> upstream) =>
      Stream.fromFuture(_ready()).asyncExpand((_) => owner.callDuplex(_stamp(payload), upstream));

  /// A session never closes the worker's transport.
  @override
  Future<void> close() async {}
}
