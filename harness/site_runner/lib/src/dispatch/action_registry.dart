/// Registry of action-`kind` → handler functions used by the
/// `NodeDispatcher` to route a `WsActionRequest` onto a `RuntimeFacade`.
///
/// The registry owns three responsibilities:
///   1. Storage of `kind → handler` bindings (`register`, `knows`).
///   2. Routing of a `WsActionRequest` to the matching handler
///      (`dispatch`), returning a fully-formed `WsActionResponse`.
///   3. Uniform error envelopes for unknown kinds and handler-thrown
///      exceptions — `code: 'unknown_action'` and `code:
///      'handler_error'` respectively, so the director can rely on a
///      single shape regardless of which laptop handled the request.
library;

import 'package:harness_shared/shared.dart';

import 'runtime_facade.dart';

/// Action handler — receives a runtime + the request's params map and
/// returns an optional `result` map for the `WsActionResponse`. Return
/// `null` (or an empty map) for void-returning actions; return a non-
/// null map to surface ids/payloads in the response. Handlers may
/// throw — the registry catches and reports.
typedef ActionHandler =
    Future<Map<String, Object?>?> Function(
      RuntimeFacade runtime,
      Map<String, Object?> params,
    );

class ActionRegistry {
  final Map<String, ActionHandler> _handlers = {};

  /// Register [handler] under [kind]. A second `register` with the same
  /// kind silently replaces the previous binding — intentional so test
  /// helpers can re-wire individual entries.
  void register(String kind, ActionHandler handler) {
    _handlers[kind] = handler;
  }

  /// True when [kind] has a registered handler. Used by the dispatcher
  /// in fast-path filtering and by tests to assert vocabulary coverage.
  bool knows(String kind) => _handlers.containsKey(kind);

  /// Route [req] onto the matching handler. Always resolves to a
  /// `WsActionResponse` — never throws.
  Future<WsActionResponse> dispatch(
    WsActionRequest req,
    RuntimeFacade runtime,
  ) async {
    final handler = _handlers[req.kind];
    if (handler == null) {
      return WsActionResponse(
        correlationId: req.correlationId,
        ok: false,
        error: WsErrorBody(
          code: 'unknown_action',
          message: 'no handler registered for kind=${req.kind}',
        ),
      );
    }
    try {
      final result = await handler(runtime, req.params);
      return WsActionResponse(
        correlationId: req.correlationId,
        ok: true,
        result: result,
      );
    } catch (e, st) {
      return WsActionResponse(
        correlationId: req.correlationId,
        ok: false,
        error: WsErrorBody(
          code: 'handler_error',
          message: '$e\n$st',
        ),
      );
    }
  }
}
