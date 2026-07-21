/// Registry of query-`kind` → handler functions used by the
/// `NodeDispatcher` to route a `WsQueryRequest` onto a `RuntimeFacade`.
///
/// Symmetric to `ActionRegistry` — semantics differ only in that
/// queries are read-only and their responses always carry a `result`
/// map on success (no void shape). Error envelopes use `code:
/// 'unknown_query'` and `code: 'query_error'`.
library;

import 'package:harness_shared/shared.dart';

import 'runtime_facade.dart';

typedef QueryHandler =
    Future<Map<String, Object?>> Function(
      RuntimeFacade runtime,
      Map<String, Object?> params,
    );

class QueryRegistry {
  final Map<String, QueryHandler> _handlers = {};

  void register(String kind, QueryHandler handler) {
    _handlers[kind] = handler;
  }

  bool knows(String kind) => _handlers.containsKey(kind);

  Future<WsQueryResponse> dispatch(
    WsQueryRequest req,
    RuntimeFacade runtime,
  ) async {
    final handler = _handlers[req.kind];
    if (handler == null) {
      return WsQueryResponse(
        correlationId: req.correlationId,
        ok: false,
        error: WsErrorBody(
          code: 'unknown_query',
          message: 'no handler registered for kind=${req.kind}',
        ),
      );
    }
    try {
      final result = await handler(runtime, req.params);
      return WsQueryResponse(
        correlationId: req.correlationId,
        ok: true,
        result: result,
      );
    } catch (e, st) {
      return WsQueryResponse(
        correlationId: req.correlationId,
        ok: false,
        error: WsErrorBody(
          code: 'query_error',
          message: '$e\n$st',
        ),
      );
    }
  }
}
