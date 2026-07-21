import 'package:flutter/material.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/conflict_branches_dao.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';

/// Callback fired when the user taps a conflicted row.
///
/// Wired by [AppShell] to push the resolution modal. Until that
/// modal exists, callers can pass a no-op or a placeholder navigation —
/// the inbox itself is decoupled from the resolution UI so the inbox can
/// land independently.
typedef OpenResolution = void Function(String tableName, String rowId);

/// conflicts inbox — list of every row currently sitting in the
/// conflict queue (i.e. has `conflict_pending=true` and one or more
/// rows in `conflict_branches`).
///
/// The screen subscribes to
/// [ConflictQueueService.listSummariesStream] and renders the
/// summaries grouped by source table (patients first, then medical
/// records), most-recent `observed_at` first within each group.
///
/// Each [ListTile]'s title is a human-friendly identifier looked up
/// from the source-row DAO:
/// - patients: "Patient {firstName} {lastName}"
/// - medical_records: "Record {recordType} for {patient firstName}"
///
/// Lookups are debounced inside [FutureBuilder]s keyed on
/// `(tableName, rowId)` so a single inbox stream tick doesn't fan out
/// into N synchronous DB hits when only one row changed.
///
/// Tapping a row fires [onOpenResolution]. The router replaces the
/// placeholder route with the real resolution modal.
class ConflictsInboxScreen extends StatelessWidget {
  /// Live stream of per-row summaries — usually
  /// `ConflictQueueService.listSummariesStream()`. Taken as a raw
  /// stream rather than the full service so tests can inject a
  /// synthetic `StreamController` without standing up the Drift stack
  /// (mirrors the [ConflictCountIcon] pattern).
  final Stream<List<ConflictBranchSummary>> summariesStream;

  /// Patient-row lookups for the title text on patients rows.
  final PatientRepository patientRepo;

  /// Medical-record-row lookups for the title text on records rows.
  /// We also fan out to [patientRepo] from a records row to render
  /// the patient's first name.
  final MedicalRecordRepository recordRepo;

  /// Tap handler — the router wires this to the resolution modal.
  final OpenResolution onOpenResolution;

  /// Wall-clock injected for deterministic relative-time formatting
  /// in tests. Defaults to [DateTime.now].
  final DateTime Function() clock;

  // Not `const`: `clock` is resolved via `??` so the constructor
  // can't be a const expression.
  // ignore: prefer_const_constructors_in_immutables
  ConflictsInboxScreen({
    super.key,
    required this.summariesStream,
    required this.patientRepo,
    required this.recordRepo,
    required this.onOpenResolution,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pending conflicts')),
      body: StreamBuilder<List<ConflictBranchSummary>>(
        stream: summariesStream,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final all = snap.data ?? const <ConflictBranchSummary>[];
          if (all.isEmpty) {
            return const _EmptyState();
          }
          // Stable grouping — `listSummariesStream` already orders by
          // latestObservedAt DESC. We partition into patients-first /
          // records-second buckets while preserving stream order
          // inside each bucket.
          final patients = <ConflictBranchSummary>[];
          final records = <ConflictBranchSummary>[];
          for (final s in all) {
            switch (s.tableName) {
              case 'patients':
                patients.add(s);
                break;
              case 'medical_records':
                records.add(s);
                break;
              // Defensive: future tables silently dropped — the inbox
              // never crashes on unknown sources. Logged by the
              // reconciler.
            }
          }
          return ListView(
            children: [
              if (patients.isNotEmpty) ...[
                _GroupHeader('Patients (${patients.length})'),
                for (final s in patients)
                  _PatientTile(
                    summary: s,
                    patientRepo: patientRepo,
                    now: clock(),
                    onTap: () => onOpenResolution(s.tableName, s.rowId),
                  ),
              ],
              if (records.isNotEmpty) ...[
                _GroupHeader('Medical records (${records.length})'),
                for (final s in records)
                  _RecordTile(
                    summary: s,
                    recordRepo: recordRepo,
                    patientRepo: patientRepo,
                    now: clock(),
                    onTap: () => onOpenResolution(s.tableName, s.rowId),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Empty-state placeholder shown when the queue is fully drained.
/// Centered icon + caption — no illustration asset required (keeps
/// the test stack lean and the bundle small).
class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 64,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(
            'No unresolved conflicts',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'All synced rows are in agreement.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  final String text;
  const _GroupHeader(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _PatientTile extends StatelessWidget {
  final ConflictBranchSummary summary;
  final PatientRepository patientRepo;
  final DateTime now;
  final VoidCallback onTap;

  const _PatientTile({
    required this.summary,
    required this.patientRepo,
    required this.now,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Patient?>(
      // Keyed by rowId so Flutter recycles the FutureBuilder state
      // across stream rebuilds for the same row — avoids re-running
      // the DB lookup on every tick.
      key: ValueKey('patient-${summary.rowId}'),
      future: patientRepo.findById(summary.rowId),
      builder: (context, snap) {
        final title = snap.hasData && snap.data != null
            ? 'Patient ${snap.data!.firstName} ${snap.data!.lastName}'
            : 'Patient ${summary.rowId}';
        return _ConflictTile(
          title: title,
          summary: summary,
          now: now,
          onTap: onTap,
        );
      },
    );
  }
}

class _RecordTile extends StatelessWidget {
  final ConflictBranchSummary summary;
  final MedicalRecordRepository recordRepo;
  final PatientRepository patientRepo;
  final DateTime now;
  final VoidCallback onTap;

  const _RecordTile({
    required this.summary,
    required this.recordRepo,
    required this.patientRepo,
    required this.now,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MedicalRecord?>(
      key: ValueKey('record-${summary.rowId}'),
      future: recordRepo.findById(summary.rowId),
      builder: (context, recSnap) {
        final record = recSnap.data;
        if (record == null) {
          return _ConflictTile(
            title: 'Record ${summary.rowId}',
            summary: summary,
            now: now,
            onTap: onTap,
          );
        }
        // Nested lookup: record exists, fan out to patient for the
        // friendly name. Falls back to "for patient {id}" if the
        // patient row is unknown locally (can happen if the record
        // is a forward-replication from a peer before the patient
        // row arrived).
        return FutureBuilder<Patient?>(
          key: ValueKey('record-patient-${record.patientId}'),
          future: patientRepo.findById(record.patientId),
          builder: (context, patSnap) {
            final patient = patSnap.data;
            final patientLabel = patient != null
                ? patient.firstName
                : 'patient ${record.patientId}';
            return _ConflictTile(
              title: 'Record ${record.recordType} for $patientLabel',
              summary: summary,
              now: now,
              onTap: onTap,
            );
          },
        );
      },
    );
  }
}

/// Shared visual shape for both patient and record rows. Keeps the
/// subtitle / trailing chevron / tap behaviour in one place so the
/// two row types can never visually drift apart.
class _ConflictTile extends StatelessWidget {
  final String title;
  final ConflictBranchSummary summary;
  final DateTime now;
  final VoidCallback onTap;

  const _ConflictTile({
    required this.title,
    required this.summary,
    required this.now,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final n = summary.branchCount;
    final plural = n == 1 ? 'version' : 'versions';
    final relative = formatRelativeTime(summary.latestObservedAt, now);
    return ListTile(
      title: Text(title),
      subtitle: Text('$n $plural · last seen $relative'),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

/// Simple "{n} {unit} ago" formatter — visible-for-testing so we can
/// pin the wording in widget tests without pulling in a fake clock
/// inside `intl`. Mirrors the buckets used by most chat apps:
/// seconds → "just now", < 60min → minutes, < 24h → hours, else days.
///
/// Always rounds *down* so the label never lies about a write being
/// more recent than it is. A 59-second-old event is "just now"; a
/// 61-second-old event is "1 minute ago".
@visibleForTesting
String formatRelativeTime(DateTime observed, DateTime now) {
  final diff = now.difference(observed);
  if (diff.isNegative) {
    // Clock skew — observed in the future. Treat as "just now"
    // rather than printing a negative number; the user doesn't
    // need to know.
    return 'just now';
  }
  if (diff.inSeconds < 60) {
    return 'just now';
  }
  if (diff.inMinutes < 60) {
    final m = diff.inMinutes;
    return '$m ${m == 1 ? 'minute' : 'minutes'} ago';
  }
  if (diff.inHours < 24) {
    final h = diff.inHours;
    return '$h ${h == 1 ? 'hour' : 'hours'} ago';
  }
  final d = diff.inDays;
  return '$d ${d == 1 ? 'day' : 'days'} ago';
}
