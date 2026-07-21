/// V1 query vocabulary handlers.
///
/// Symmetric to `v1_action_handlers.dart` — registers the read-only
/// query kinds the director's `QueryDispatcher` issues. Result
/// envelopes are kind-specific, as documented in the per-kind comments below.
library;

import 'query_registry.dart';

void registerV1QueryHandlers(QueryRegistry r) {
  // Returns `{rows: [<patient row maps>]}`.
  r.register('ListPatients', (rt, _) async {
    return {'rows': await rt.listPatients()};
  });

  // Returns `{patient: <row map> | null}`.
  r.register('GetPatient', (rt, p) async {
    final patient = await rt.getPatient(p['patient_id']! as String);
    return {'patient': patient};
  });

  // Returns `{rows: [<conflict_branches row maps>]}`. Both filters
  // optional — omit to list every branch in the DB.
  r.register('ListBranches', (rt, p) async {
    return {
      'rows': await rt.listBranches(
        tableName: p['table_name'] as String?,
        rowId: p['row_id'] as String?,
      ),
    };
  });

  // Returns the digest map as-is — keys are per-table digest hashes
  // plus `lamport`. See SyncEngine.computeDigest for the canonical
  // schema.
  r.register('GetDigest', (rt, _) async {
    return await rt.getDigest();
  });

  // Returns `{rows: [<event log entries>]}`. `since_lamport` is an
  // optional filter — entries with `lamport > since_lamport` only.
  r.register('GetEventLog', (rt, p) async {
    return {
      'rows': await rt.getEventLog(sinceLamport: p['since_lamport'] as int?),
    };
  });
}
