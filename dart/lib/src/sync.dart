import 'dart:async';
import 'dart:math';

import 'transport.dart';

typedef JsonObject = Map<String, Object?>;

enum SyncMutationOperation { put, delete }

enum SyncMutationStatus { applied, duplicate, conflict, rejected }

class SyncMutation {
  const SyncMutation({
    required this.mutationId,
    required this.recordId,
    required this.operation,
    required this.baseRevision,
    this.payload,
  });

  final String mutationId;
  final String recordId;
  final SyncMutationOperation operation;
  final int baseRevision;
  final JsonObject? payload;

  JsonObject toJson() => {
        'mutationId': mutationId,
        'recordId': recordId,
        'operation': operation.name,
        'baseRevision': baseRevision,
        if (payload != null) 'payload': payload,
      };
}

class SyncChange {
  const SyncChange({
    required this.recordId,
    required this.revision,
    required this.deleted,
    required this.updatedAt,
    this.payload,
  });

  factory SyncChange.fromJson(JsonObject json) => SyncChange(
        recordId: parseString(json['recordId']),
        revision: parseInt(json['revision']),
        deleted: parseBool(json['deleted']),
        updatedAt: parseInt(json['updatedAt']),
        payload: json['payload'] == null ? null : parseMap(json['payload']),
      );

  final String recordId;
  final int revision;
  final bool deleted;
  final int updatedAt;
  final JsonObject? payload;
}

class SyncMutationError {
  const SyncMutationError({required this.code, required this.message});

  factory SyncMutationError.fromJson(JsonObject json) => SyncMutationError(
        code: parseString(json['code']),
        message: parseString(json['message']),
      );

  final String code;
  final String message;
}

class SyncMutationResult {
  const SyncMutationResult({
    required this.mutationId,
    required this.status,
    this.record,
    this.error,
  });

  factory SyncMutationResult.fromJson(JsonObject json) => SyncMutationResult(
        mutationId: parseString(json['mutationId']),
        status: SyncMutationStatus.values.byName(parseString(json['status'])),
        record: json['record'] == null
            ? null
            : SyncChange.fromJson(parseMap(json['record'])),
        error: json['error'] == null
            ? null
            : SyncMutationError.fromJson(parseMap(json['error'])),
      );

  final String mutationId;
  final SyncMutationStatus status;
  final SyncChange? record;
  final SyncMutationError? error;
}

class SyncExchangeResponse {
  const SyncExchangeResponse({
    required this.mutationResults,
    required this.changes,
    required this.nextCursor,
    required this.hasMore,
    required this.idempotencyWindowSeconds,
  });

  factory SyncExchangeResponse.fromJson(JsonObject json) =>
      SyncExchangeResponse(
        mutationResults: parseList(json['mutationResults'])
            .map((value) => SyncMutationResult.fromJson(parseMap(value)))
            .toList(growable: false),
        changes: parseList(json['changes'])
            .map((value) => SyncChange.fromJson(parseMap(value)))
            .toList(growable: false),
        nextCursor: parseString(json['nextCursor']),
        hasMore: parseBool(json['hasMore']),
        idempotencyWindowSeconds: parseInt(json['idempotencyWindowSeconds']),
      );

  final List<SyncMutationResult> mutationResults;
  final List<SyncChange> changes;
  final String nextCursor;
  final bool hasMore;
  final int idempotencyWindowSeconds;
}

class SyncApi {
  SyncApi(this._transport);

  static const maxMutationsPerExchange = 6;
  static final _collectionPattern = RegExp(r'^[a-z][a-z0-9_-]{0,62}$');
  final RuntimeTransport _transport;

  static bool isValidCollectionName(String value) =>
      _collectionPattern.hasMatch(value);

  Future<SyncExchangeResponse> exchange(
    String collection, {
    required String? cursor,
    required List<SyncMutation> mutations,
  }) async {
    if (!isValidCollectionName(collection)) {
      throw ArgumentError.value(
        collection,
        'collection',
        'Sync collection name is invalid',
      );
    }
    if (mutations.length > maxMutationsPerExchange) {
      throw ArgumentError.value(
        mutations.length,
        'mutations',
        'A sync exchange accepts at most $maxMutationsPerExchange mutations',
      );
    }
    return SyncExchangeResponse.fromJson(
      parseMap(
        await _transport.json(
          '/v1/sync/$collection',
          method: 'POST',
          body: {
            'cursor': cursor,
            'mutations': mutations.map((value) => value.toJson()).toList(),
          },
        ),
      ),
    );
  }
}

class SyncScope {
  const SyncScope({required this.projectId, required this.userId});

  final String projectId;
  final String userId;

  String get key => '$projectId\u0000$userId';
}

class SyncStoreBatch {
  const SyncStoreBatch({required this.cursor, required this.mutations});

  final String? cursor;
  final List<SyncMutation> mutations;
}

/// Owns the local transaction boundary for one application database.
///
/// [applyExchange] must apply business rows, mutation results, conflicts,
/// revisions, tombstones, and [SyncExchangeResponse.nextCursor] atomically.
abstract interface class SyncStoreAdapter {
  Future<SyncStoreBatch> readBatch(
    SyncScope scope,
    String collection, {
    required int maxMutations,
  });

  Future<void> applyExchange(
    SyncScope scope,
    String collection,
    SyncStoreBatch sent,
    SyncExchangeResponse response,
  );
}

class SyncRunResult {
  const SyncRunResult({required this.exchanges, required this.changes});

  final int exchanges;
  final int changes;
}

class SyncScopeInactive implements Exception {
  const SyncScopeInactive();

  @override
  String toString() => 'SyncScopeInactive: the user scope is no longer active';
}

typedef SyncScopeGuard = bool Function(SyncScope scope);
typedef SyncDelay = Future<void> Function(Duration duration);

class SyncEngine {
  SyncEngine({
    required this.api,
    required this.store,
    this.maxMutations = SyncApi.maxMutationsPerExchange,
    this.maxAttempts = 3,
    this.scopeGuard,
    SyncDelay? delay,
    Random? random,
  })  : _delay = delay ?? Future<void>.delayed,
        _random = random ?? Random.secure() {
    if (maxMutations < 1) {
      throw ArgumentError.value(
          maxMutations, 'maxMutations', 'Must be positive');
    }
    if (maxMutations > SyncApi.maxMutationsPerExchange) {
      throw ArgumentError.value(
        maxMutations,
        'maxMutations',
        'Exceeds the Runtime exchange limit',
      );
    }
    if (maxAttempts < 1) {
      throw ArgumentError.value(maxAttempts, 'maxAttempts', 'Must be positive');
    }
  }

  final SyncApi api;
  final SyncStoreAdapter store;
  final int maxMutations;
  final int maxAttempts;
  final SyncScopeGuard? scopeGuard;
  final SyncDelay _delay;
  final Random _random;
  final _active = <String, Future<SyncRunResult>>{};
  final _rerun = <String>{};

  Future<SyncRunResult> syncNow(SyncScope scope, String collection) {
    if (!SyncApi.isValidCollectionName(collection)) {
      return Future.error(
        ArgumentError.value(
          collection,
          'collection',
          'Sync collection name is invalid',
        ),
      );
    }
    final key = '${scope.key}\u0000$collection';
    final existing = _active[key];
    if (existing != null) {
      _rerun.add(key);
      return existing;
    }
    final future = _run(scope, collection, key);
    _active[key] = future;
    unawaited(
      future.then<void>(
        (_) {
          _active.remove(key);
          _rerun.remove(key);
        },
        onError: (Object _, StackTrace __) {
          _active.remove(key);
          _rerun.remove(key);
        },
      ),
    );
    return future;
  }

  Future<SyncRunResult> _run(
    SyncScope scope,
    String collection,
    String key,
  ) async {
    var exchanges = 0;
    var changes = 0;
    while (true) {
      if (exchanges >= 1000) {
        throw const IndiebaseError(
          'Sync exceeded the maximum number of pages',
          'sync_page_limit_exceeded',
          0,
        );
      }
      _requireActive(scope);
      final batch = await store.readBatch(
        scope,
        collection,
        maxMutations: maxMutations,
      );
      final response = await _exchangeWithRetry(scope, collection, batch);
      _requireActive(scope);
      await store.applyExchange(scope, collection, batch, response);
      exchanges += 1;
      changes += response.changes.length;
      if (response.hasMore || batch.mutations.isNotEmpty) {
        _rerun.remove(key);
        continue;
      }
      if (!_rerun.remove(key)) break;
    }
    return SyncRunResult(exchanges: exchanges, changes: changes);
  }

  Future<SyncExchangeResponse> _exchangeWithRetry(
    SyncScope scope,
    String collection,
    SyncStoreBatch batch,
  ) async {
    Object? lastError;
    for (var attempt = 0; attempt < maxAttempts; attempt += 1) {
      _requireActive(scope);
      try {
        return await api.exchange(
          collection,
          cursor: batch.cursor,
          mutations: batch.mutations,
        );
      } on Object catch (error) {
        lastError = error;
        if (!_retryable(error) || attempt + 1 >= maxAttempts) rethrow;
        final baseMilliseconds = 250 * (1 << attempt);
        final jitter = _random.nextInt(baseMilliseconds + 1);
        final retryAfterSeconds =
            error is IndiebaseError ? error.retryAfterSeconds : null;
        await _delay(retryAfterSeconds == null
            ? Duration(milliseconds: baseMilliseconds + jitter)
            : Duration(seconds: retryAfterSeconds));
      }
    }
    throw lastError!;
  }

  void _requireActive(SyncScope scope) {
    if (scopeGuard?.call(scope) == false) throw const SyncScopeInactive();
  }

  bool _retryable(Object error) =>
      error is! ArgumentError &&
      error is! FormatException &&
      (error is! IndiebaseError || error.status == 429 || error.status >= 500);
}
