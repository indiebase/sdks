import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:indiebase/indiebase.dart';
import 'package:test/test.dart';

const scope = SyncScope(projectId: 'project-1', userId: 'user-1');

Map<String, Object?> response({
  String cursor = 'cursor-1',
  bool hasMore = false,
  List<Map<String, Object?>> changes = const [],
  List<Map<String, Object?>> results = const [],
}) =>
    {
      'mutationResults': results,
      'changes': changes,
      'nextCursor': cursor,
      'hasMore': hasMore,
      'idempotencyWindowSeconds': 2592000,
    };

class MemorySyncStore implements SyncStoreAdapter {
  String? cursor;
  var mutations = <SyncMutation>[];
  var appliedChanges = <SyncChange>[];
  var failApply = false;
  var reads = 0;

  @override
  Future<SyncStoreBatch> readBatch(
    SyncScope value,
    String collection, {
    required int maxMutations,
  }) async {
    expect(value.key, scope.key);
    reads += 1;
    return SyncStoreBatch(
      cursor: cursor,
      mutations: mutations.take(maxMutations).toList(),
    );
  }

  @override
  Future<void> applyExchange(
    SyncScope value,
    String collection,
    SyncStoreBatch sent,
    SyncExchangeResponse valueResponse,
  ) async {
    if (failApply) throw StateError('transaction rolled back');
    appliedChanges.addAll(valueResponse.changes);
    cursor = valueResponse.nextCursor;
    final completed = valueResponse.mutationResults
        .where((result) =>
            result.status == SyncMutationStatus.applied ||
            result.status == SyncMutationStatus.duplicate)
        .map((result) => result.mutationId)
        .toSet();
    mutations
        .removeWhere((mutation) => completed.contains(mutation.mutationId));
  }
}

void main() {
  test('sync domain sends the opaque cursor and parses changes', () async {
    late http.Request sent;
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      apiKey: 'ib_pk_public',
      sessionToken: 'opaque-session',
      httpClient: MockClient((request) async {
        sent = request;
        return http.Response(
          jsonEncode(response(changes: [
            {
              'recordId': 'trip-1',
              'revision': 2,
              'deleted': false,
              'updatedAt': 123,
              'payload': {'place': 'Shanghai'},
            },
          ])),
          200,
        );
      }),
    );

    final result = await client.sync.exchange(
      'trips',
      cursor: 'opaque-old',
      mutations: const [],
    );

    expect(sent.url.path, '/v1/sync/trips');
    expect(sent.headers['authorization'], 'Bearer opaque-session');
    expect(sent.headers['x-indiebase-key'], 'ib_pk_public');
    expect(jsonDecode(sent.body), {'cursor': 'opaque-old', 'mutations': []});
    expect(result.changes.single.payload, {'place': 'Shanghai'});
    expect(
      () => client.sync.exchange(
        '../users',
        cursor: null,
        mutations: const [],
      ),
      throwsArgumentError,
    );
    await expectLater(
      client.sync.exchange(
        'trips',
        cursor: null,
        mutations: List.generate(
          7,
          (index) => SyncMutation(
            mutationId: 'too-many-$index',
            recordId: 'trip-$index',
            operation: SyncMutationOperation.put,
            baseRevision: 0,
            payload: {'index': index},
          ),
        ),
      ),
      throwsArgumentError,
    );
  });

  test('engine advances the cursor only after the adapter transaction',
      () async {
    final store = MemorySyncStore()
      ..mutations = [
        const SyncMutation(
          mutationId: 'mutation-1',
          recordId: 'trip-1',
          operation: SyncMutationOperation.put,
          baseRevision: 0,
          payload: {'place': 'Shanghai'},
        ),
      ]
      ..failApply = true;
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      httpClient: MockClient((_) async => http.Response(
            jsonEncode(response(
              results: [
                {
                  'mutationId': 'mutation-1',
                  'status': 'applied',
                  'record': {
                    'recordId': 'trip-1',
                    'revision': 1,
                    'deleted': false,
                    'updatedAt': 123,
                    'payload': {'place': 'Shanghai'},
                  },
                },
              ],
            )),
            200,
          )),
    );
    final engine = SyncEngine(api: client.sync, store: store);

    await expectLater(engine.syncNow(scope, 'trips'), throwsStateError);
    expect(store.cursor, isNull);
    expect(store.mutations, hasLength(1));

    await Future<void>.delayed(Duration.zero);
    store.failApply = false;
    await engine.syncNow(scope, 'trips');
    expect(store.cursor, 'cursor-1');
    expect(store.mutations, isEmpty);
  });

  test('engine is single-flight per user and collection and stops on logout',
      () async {
    final gate = Completer<void>();
    var requests = 0;
    var active = true;
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      httpClient: MockClient((_) async {
        requests += 1;
        await gate.future;
        return http.Response(jsonEncode(response()), 200);
      }),
    );
    final store = MemorySyncStore();
    final engine = SyncEngine(
      api: client.sync,
      store: store,
      scopeGuard: (_) => active,
    );

    final first = engine.syncNow(scope, 'trips');
    final second = engine.syncNow(scope, 'trips');
    expect(identical(first, second), isTrue);
    gate.complete();
    await Future.wait([first, second]);
    expect(requests, 2);

    active = false;
    await expectLater(
      engine.syncNow(scope, 'trips'),
      throwsA(isA<SyncScopeInactive>()),
    );
  });

  test('engine drains every local batch before completing', () async {
    final store = MemorySyncStore()
      ..mutations = List.generate(
        8,
        (index) => SyncMutation(
          mutationId: 'mutation-$index',
          recordId: 'trip-$index',
          operation: SyncMutationOperation.put,
          baseRevision: 0,
          payload: {'index': index},
        ),
      );
    var requests = 0;
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      httpClient: MockClient((request) async {
        requests += 1;
        final body = jsonDecode(request.body) as Map<String, Object?>;
        final mutations = body['mutations']! as List;
        return http.Response(
          jsonEncode(response(
            cursor: 'cursor-$requests',
            results: mutations
                .map((value) => {
                      'mutationId':
                          (value! as Map<String, Object?>)['mutationId'],
                      'status': 'applied',
                    })
                .toList(),
          )),
          200,
        );
      }),
    );

    final result = await SyncEngine(api: client.sync, store: store)
        .syncNow(scope, 'trips');

    expect(store.mutations, isEmpty);
    expect(requests, 3);
    expect(result.exchanges, 3);
  });

  test('engine honors Retry-After before retrying a rate limit', () async {
    var requests = 0;
    final delays = <Duration>[];
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      httpClient: MockClient((request) async {
        requests += 1;
        if (requests == 1) {
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'rate_limited',
                'message': 'Try again later',
              },
            }),
            429,
            headers: {'Retry-After': '60'},
          );
        }
        return http.Response(jsonEncode(response()), 200);
      }),
    );
    final engine = SyncEngine(
      api: client.sync,
      store: MemorySyncStore(),
      delay: (duration) async => delays.add(duration),
    );

    await engine.syncNow(scope, 'trips');

    expect(requests, 2);
    expect(delays, [const Duration(seconds: 60)]);
  });

  test('a sync request made during transport schedules a catch-up pass',
      () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    final store = MemorySyncStore();
    var requests = 0;
    final client = IndiebaseClient(
      baseUrl: 'https://app.example',
      httpClient: MockClient((request) async {
        requests += 1;
        if (requests == 1) {
          started.complete();
          await gate.future;
        }
        final body = jsonDecode(request.body) as Map<String, Object?>;
        final mutations = body['mutations']! as List;
        return http.Response(
          jsonEncode(response(
            cursor: 'cursor-$requests',
            results: mutations
                .map((value) => {
                      'mutationId':
                          (value! as Map<String, Object?>)['mutationId'],
                      'status': 'applied',
                    })
                .toList(),
          )),
          200,
        );
      }),
    );
    final engine = SyncEngine(api: client.sync, store: store);

    final first = engine.syncNow(scope, 'trips');
    await started.future;
    store.mutations.add(const SyncMutation(
      mutationId: 'late-mutation',
      recordId: 'late-trip',
      operation: SyncMutationOperation.put,
      baseRevision: 0,
      payload: {'place': 'Hangzhou'},
    ));
    final second = engine.syncNow(scope, 'trips');
    gate.complete();

    await Future.wait([first, second]);
    expect(store.mutations, isEmpty);
    expect(requests, 3);
  });
}
