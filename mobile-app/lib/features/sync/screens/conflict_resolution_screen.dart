import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/medical_records_dao.dart';
import 'package:hms_offline/data/database/daos/patients_dao.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/sync/screens/conflict_freetext_editor_screen.dart';
import 'package:hms_offline/features/sync/widgets/conflict_bulk_actions.dart';
import 'package:hms_offline/features/sync/widgets/conflict_field_card.dart';
import 'package:hms_offline/features/sync/widgets/conflict_freetext_diff.dart';
import 'package:hms_offline/features/sync/widgets/conflict_provenance_row.dart';

/// Wire-stable source-table identifiers — must match
/// `ConflictResolutionService` and the rest of the sync stack.
const String _kTablePatients = 'patients';
const String _kTableMedicalRecords = 'medical_records';

/// Stable label assigned to the device-local branch. Used both in the
/// provenance row chip and as the [_selection] map's value for any
/// field where the user kept the local copy.
@visibleForTesting
const String kLocalBranchKey = 'mine';

/// Fields rendered with the diff/full-screen-editor flow rather than as
/// inline cards. Long free-form text where cards would visually
/// overflow.
const Set<String> _kFreetextFields = {
  'allergies',
  'chronicConditions',
  'admissionNotes',
  'recordData',
};

/// Fields excluded from the diff grid entirely. These are sync metadata
/// or system-managed columns the user does not choose values for: they
/// are always taken from the local row (the service overwrites them with
/// the merge-commit's freshly-computed values anyway).
const Set<String> _kHiddenFields = {
  // Primary keys — the local `_*ToEntry` builders omit them from the
  // local fields map, but remote branch payloads (decoded from
  // `payload_json`) include them. Without filtering, the field-set
  // union flagged the PK as "conflicting" with the local card
  // rendering as "(empty)" — see Bug C, hardware retest 2026-05-19.
  // PKs are immutable by definition; never surface them as a choice.
  'patientId',
  'recordId',
  'vitalId',
  'lamportTimestamp',
  'originDeviceId',
  'lastModifiedDeviceId',
  'lastModifiedAt',
  'parentLamport',
  'parentRowHash',
  'rowLeafHash',
  'conflictPending',
  // `isDeleted` is handled specially via the deletion-conflict path —
  // when it differs the modal renders a binary "keep vs delete" choice
  // and short-circuits the grid; when it agrees there is nothing to
  // choose, so don't surface it.
  'isDeleted',
};

/// One source of values for a conflicted row — either the device-local
/// row or a peer branch from `conflict_branches`. The screen builds one
/// of these per branch and consults them when assembling the merged
/// content for [ConflictResolutionService].
@visibleForTesting
class BranchEntry {
  BranchEntry({
    required this.key,
    required this.label,
    required this.isLocal,
    required this.deviceId,
    required this.modifiedAt,
    required this.fields,
    required this.isDeleted,
  });

  /// Stable identifier used as the [_selection] map's value. For the
  /// local row this is [kLocalBranchKey]; for remote branches it's the
  /// branch row UUID.
  final String key;

  /// Human-readable label rendered in the provenance row and card
  /// subtitles — "mine" for local, "Phone-B"-style for remotes.
  final String label;

  /// True for the device-local row; false for remote branches.
  final bool isLocal;

  /// Authoring device id — drives the bulk-action button labels and
  /// any future per-user attribution.
  final String deviceId;

  /// Wall-clock at which the branch was authored. Plumbed through to
  /// [BranchProvenance] for display.
  final DateTime modifiedAt;

  /// Field → display value. NULL values are kept as null so the merge
  /// path can faithfully restore a "cleared" optional column rather than
  /// writing the literal string `"null"`.
  final Map<String, Object?> fields;

  /// True if this branch represents a deletion of the row.
  final bool isDeleted;
}

/// Build the agreed/conflicted map from the union of every branch's
/// fields. Sync-metadata + `isDeleted` are filtered out (see
/// [_kHiddenFields]). Visible-for-testing so the grouping algorithm
/// can be exercised without spinning up a widget tree.
@visibleForTesting
FieldSet computeFieldSet(List<BranchEntry> branches) {
  // Union of all field names across every branch — covers the case
  // where one branch's payload JSON is missing a column the others
  // have (e.g. a peer running an older schema).
  final allFields = <String>{};
  for (final b in branches) {
    allFields.addAll(b.fields.keys);
  }
  allFields.removeWhere(_kHiddenFields.contains);

  final agreed = <String, Object?>{};
  final conflicted = <String, List<BranchEntry>>{};
  for (final f in allFields) {
    final values = branches.map((b) => b.fields[f]).toList(growable: false);
    final first = values.first;
    final allSame = values.every((v) => _valueEquals(v, first));
    if (allSame) {
      agreed[f] = first;
    } else {
      conflicted[f] = branches.toList(growable: false);
    }
  }
  return FieldSet(agreed: agreed, conflicted: conflicted);
}

/// `is_deleted` differs across at least two of [branches]. The screen
/// then surfaces a binary keep-vs-delete choice instead of the field
/// grid.
@visibleForTesting
bool isDeletionConflict(List<BranchEntry> branches) {
  if (branches.length < 2) return false;
  final first = branches.first.isDeleted;
  return branches.any((b) => b.isDeleted != first);
}

// Two nullable values are equal if both null or both non-null and ==.
bool _valueEquals(Object? a, Object? b) {
  if (a == null && b == null) return true;
  if (a == null || b == null) return false;
  return a == b;
}

/// Result of bucketing every field-name across every branch into
/// agreed/conflicted groups. Built once on load and passed to the
/// builder.
@visibleForTesting
class FieldSet {
  FieldSet({required this.agreed, required this.conflicted});

  /// Fields where every branch (including local) holds the same value.
  /// Rendered as compact [ConflictAgreedFieldRow]s — no decision needed.
  final Map<String, Object?> agreed;

  /// Fields where at least two branches disagree. Each value is the
  /// list of branches that the user can pick between — the screen
  /// renders one [ConflictFieldCard] per entry.
  final Map<String, List<BranchEntry>> conflicted;
}

/// Bottom-sheet modal that composes the conflict field cards, provenance
/// rows, diff sheet, and bulk actions into the canonical conflict-resolution
/// UX. Hands the assembled
/// merged row to [ConflictResolutionService] when the user taps
/// "Save merge".
///
/// **Lifecycle:**
///   1. `initState` kicks off a one-shot load of the local row + every
///      branch via the supplied DAOs / [ConflictQueueService].
///   2. The load resolves into a [BranchEntry] list and a [FieldSet];
///      the default per-field selection is `kLocalBranchKey` for every
///      conflicted field (i.e. "keep mine as starting point").
///   3. The user taps cards to flip selection or "Keep all from {label}"
///      to bulk-apply a branch. "Keep all mine" resets selections.
///   4. "Save merge" assembles the merged data class, calls
///      `resolutionService.resolvePatient` / `resolveMedicalRecord`, and
///      closes the sheet on success.
///   5. Deletion conflicts (one branch's `is_deleted` differs from
///      another's) bypass the grid entirely — the user sees two large
///      buttons: "Keep this record (with edits)" or "Confirm deletion".
class ConflictResolutionScreen extends StatefulWidget {
  const ConflictResolutionScreen({
    super.key,
    required this.tableName,
    required this.rowId,
    required this.resolutionService,
    required this.patientsDao,
    required this.medicalRecordsDao,
    required this.conflictQueue,
  });

  /// Source table — must be one of `'patients'` or `'medical_records'`.
  final String tableName;

  /// Primary key of the conflicted row in [tableName].
  final String rowId;

  /// Service that commits the merge. The screen is otherwise ignorant
  /// of how the merge-commit lands on disk.
  final ConflictResolutionService resolutionService;

  /// Used to read the local row for `'patients'`.
  final PatientsDao patientsDao;

  /// Used to read the local row for `'medical_records'`.
  final MedicalRecordsDao medicalRecordsDao;

  /// Used to read branches for either table.
  final ConflictQueueService conflictQueue;

  /// Convenience entrypoint matching the rest of the app's "show as
  /// bottom sheet" pattern (cf. `ConflictDiffSheet.show`). The
  /// `isScrollControlled: true` flag is critical — without it the sheet
  /// caps at half-screen height and the field grid overflows. Returns
  /// the popped value (currently always `null`; reserved for a future
  /// "did the user save?" boolean).
  static Future<void> show(
    BuildContext context, {
    required String tableName,
    required String rowId,
    required ConflictResolutionService resolutionService,
    required PatientsDao patientsDao,
    required MedicalRecordsDao medicalRecordsDao,
    required ConflictQueueService conflictQueue,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: 0.9,
          child: ConflictResolutionScreen(
            tableName: tableName,
            rowId: rowId,
            resolutionService: resolutionService,
            patientsDao: patientsDao,
            medicalRecordsDao: medicalRecordsDao,
            conflictQueue: conflictQueue,
          ),
        ),
      ),
    );
  }

  @override
  State<ConflictResolutionScreen> createState() =>
      _ConflictResolutionScreenState();
}

class _ConflictResolutionScreenState extends State<ConflictResolutionScreen> {
  Future<_LoadResult>? _load;

  /// fieldName → branch key (kLocalBranchKey or branch UUID).
  final Map<String, String> _selection = {};

  /// fieldName → user-typed override (free-text editor). Wins over
  /// [_selection] when present.
  final Map<String, String> _manualEdits = {};

  /// Set once the user has picked the binary delete/keep option on a
  /// deletion conflict. `null` while no choice has been made.
  bool? _deletionChoiceKeepRecord;

  bool _saving = false;
  Object? _saveError;

  @override
  void initState() {
    super.initState();
    _load = _loadEverything();
  }

  Future<_LoadResult> _loadEverything() async {
    final branches =
        await widget.conflictQueue.branchesFor(widget.tableName, widget.rowId);
    if (branches.isEmpty) {
      throw StateError(
        'No conflict branches recorded for ${widget.tableName}/${widget.rowId}. '
        'The resolution screen should only be opened from the inbox, '
        'which lists rows with pending branches.',
      );
    }
    BranchEntry localEntry;
    switch (widget.tableName) {
      case _kTablePatients:
        final p = await widget.patientsDao.findById(widget.rowId);
        if (p == null) {
          throw StateError(
            'Patient row ${widget.rowId} is missing from the local DB '
            'but has pending branches — DB invariant violation.',
          );
        }
        localEntry = _patientToEntry(p);
        break;
      case _kTableMedicalRecords:
        final r = await widget.medicalRecordsDao.findById(widget.rowId);
        if (r == null) {
          throw StateError(
            'MedicalRecord row ${widget.rowId} is missing from the local DB '
            'but has pending branches — DB invariant violation.',
          );
        }
        localEntry = _medicalRecordToEntry(r);
        break;
      default:
        throw ArgumentError(
          'Unsupported tableName="${widget.tableName}" — '
          'expected "$_kTablePatients" or "$_kTableMedicalRecords".',
        );
    }
    final remoteEntries = branches.map(_branchToEntry).toList(growable: false);
    final all = <BranchEntry>[localEntry, ...remoteEntries];
    final fieldSet = computeFieldSet(all);
    // Default selection: mine for every conflicted field. Tapping a
    // card or "Keep all from {label}" flips it.
    for (final f in fieldSet.conflicted.keys) {
      _selection[f] = kLocalBranchKey;
    }
    return _LoadResult(branches: all, fieldSet: fieldSet);
  }

  // --- Selection mutation helpers ---------------------------------------

  void _selectBranchForField(String field, String branchKey) {
    setState(() {
      _selection[field] = branchKey;
      // A fresh card-tap discards any manual free-text override for
      // that field — the user is explicitly picking a branch value.
      _manualEdits.remove(field);
    });
  }

  void _keepAllMine(FieldSet fieldSet) {
    setState(() {
      for (final f in fieldSet.conflicted.keys) {
        _selection[f] = kLocalBranchKey;
      }
      _manualEdits.clear();
    });
  }

  void _keepAllFrom(String branchKey, FieldSet fieldSet) {
    setState(() {
      for (final f in fieldSet.conflicted.keys) {
        _selection[f] = branchKey;
      }
      _manualEdits.clear();
    });
  }

  // --- Save -------------------------------------------------------------

  Future<void> _save(_LoadResult load) async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final merged = _assembleMerged(load);
      switch (widget.tableName) {
        case _kTablePatients:
          await widget.resolutionService
              .resolvePatient(widget.rowId, merged as Patient);
          break;
        case _kTableMedicalRecords:
          await widget.resolutionService
              .resolveMedicalRecord(widget.rowId, merged as MedicalRecord);
          break;
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = e;
      });
    }
  }

  Object _assembleMerged(_LoadResult load) {
    // Local row is always the index-0 branch. We start from its values
    // and overlay every per-field selection so unselected (agreed)
    // fields keep their local value automatically — the service then
    // overwrites the sync-metadata columns.
    final local = load.branches.first;
    Object? pick(String field, Object? localValue) {
      if (_manualEdits.containsKey(field)) return _manualEdits[field];
      final selected = _selection[field];
      if (selected == null || selected == kLocalBranchKey) return localValue;
      final src = load.branches.firstWhere(
        (b) => b.key == selected,
        orElse: () => local,
      );
      return src.fields[field] ?? localValue;
    }

    // Deletion-conflict short-circuits: if the user picked "delete",
    // produce a tombstone; if "keep with edits", treat the local
    // (non-deleted) branch as the source.
    if (isDeletionConflict(load.branches) &&
        _deletionChoiceKeepRecord == false) {
      return _buildTombstone(load);
    }

    switch (widget.tableName) {
      case _kTablePatients:
        return _buildPatient(load, pick);
      case _kTableMedicalRecords:
        return _buildMedicalRecord(load, pick);
    }
    throw StateError('unreachable: tableName=${widget.tableName}');
  }

  Patient _buildPatient(
    _LoadResult load,
    Object? Function(String, Object?) pick,
  ) {
    final local = load.branches.first;
    final f = local.fields;
    DateTime dt(String k) {
      final v = pick(k, f[k]);
      if (v is DateTime) return v;
      if (v is String) return DateTime.parse(v);
      throw StateError('field "$k" missing valid DateTime; got $v');
    }

    String str(String k) {
      final v = pick(k, f[k]);
      return (v ?? '') as String;
    }

    String? strN(String k) {
      final v = pick(k, f[k]);
      return v as String?;
    }

    // Sync-metadata columns (lamport, parent_*, device, last_modified_at,
    // conflict_pending) are overwritten by ConflictResolutionService, so
    // the placeholder values here are only carriers — we still pass
    // `local.fields[...]` so the data class can be constructed.
    return Patient(
      patientId: widget.rowId,
      firstName: str('firstName'),
      lastName: str('lastName'),
      dateOfBirth: dt('dateOfBirth'),
      gender: str('gender'),
      phoneNumber: strN('phoneNumber'),
      emergencyContact: strN('emergencyContact'),
      bloodType: strN('bloodType'),
      allergies: strN('allergies'),
      chronicConditions: strN('chronicConditions'),
      admissionNotes: strN('admissionNotes'),
      registrationDate: dt('registrationDate'),
      currentWard: strN('currentWard'),
      assignedDoctor: strN('assignedDoctor'),
      lamportTimestamp: (f['lamportTimestamp'] as int?) ?? 0,
      originDeviceId: (f['originDeviceId'] as String?) ?? '',
      lastModifiedDeviceId: (f['lastModifiedDeviceId'] as String?) ?? '',
      lastModifiedAt: (f['lastModifiedAt'] as DateTime?) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      isDeleted: false,
      conflictPending: false,
    );
  }

  MedicalRecord _buildMedicalRecord(
    _LoadResult load,
    Object? Function(String, Object?) pick,
  ) {
    final local = load.branches.first;
    final f = local.fields;
    DateTime dt(String k) {
      final v = pick(k, f[k]);
      if (v is DateTime) return v;
      if (v is String) return DateTime.parse(v);
      throw StateError('field "$k" missing valid DateTime; got $v');
    }

    String str(String k) {
      final v = pick(k, f[k]);
      return (v ?? '') as String;
    }

    String? strN(String k) {
      final v = pick(k, f[k]);
      return v as String?;
    }

    return MedicalRecord(
      recordId: widget.rowId,
      patientId: str('patientId'),
      recordDate: dt('recordDate'),
      recordType: str('recordType'),
      recordData: str('recordData'),
      recordedBy: str('recordedBy'),
      recordedByRole: str('recordedByRole'),
      severity: strN('severity'),
      status: str('status'),
      lamportTimestamp: (f['lamportTimestamp'] as int?) ?? 0,
      originDeviceId: (f['originDeviceId'] as String?) ?? '',
      lastModifiedDeviceId: (f['lastModifiedDeviceId'] as String?) ?? '',
      lastModifiedAt: (f['lastModifiedAt'] as DateTime?) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      isDeleted: false,
      conflictPending: false,
    );
  }

  Object _buildTombstone(_LoadResult load) {
    final local = load.branches.first;
    final f = local.fields;
    DateTime dt(String k) =>
        (f[k] as DateTime?) ?? DateTime.fromMillisecondsSinceEpoch(0);
    switch (widget.tableName) {
      case _kTablePatients:
        return Patient(
          patientId: widget.rowId,
          firstName: (f['firstName'] as String?) ?? '',
          lastName: (f['lastName'] as String?) ?? '',
          dateOfBirth: dt('dateOfBirth'),
          gender: (f['gender'] as String?) ?? '',
          phoneNumber: f['phoneNumber'] as String?,
          emergencyContact: f['emergencyContact'] as String?,
          bloodType: f['bloodType'] as String?,
          allergies: f['allergies'] as String?,
          chronicConditions: f['chronicConditions'] as String?,
          admissionNotes: f['admissionNotes'] as String?,
          registrationDate: dt('registrationDate'),
          currentWard: f['currentWard'] as String?,
          assignedDoctor: f['assignedDoctor'] as String?,
          lamportTimestamp: (f['lamportTimestamp'] as int?) ?? 0,
          originDeviceId: (f['originDeviceId'] as String?) ?? '',
          lastModifiedDeviceId: (f['lastModifiedDeviceId'] as String?) ?? '',
          lastModifiedAt: dt('lastModifiedAt'),
          isDeleted: true,
          conflictPending: false,
        );
      case _kTableMedicalRecords:
        return MedicalRecord(
          recordId: widget.rowId,
          patientId: (f['patientId'] as String?) ?? '',
          recordDate: dt('recordDate'),
          recordType: (f['recordType'] as String?) ?? '',
          recordData: (f['recordData'] as String?) ?? '',
          recordedBy: (f['recordedBy'] as String?) ?? '',
          recordedByRole: (f['recordedByRole'] as String?) ?? '',
          severity: f['severity'] as String?,
          status: (f['status'] as String?) ?? '',
          lamportTimestamp: (f['lamportTimestamp'] as int?) ?? 0,
          originDeviceId: (f['originDeviceId'] as String?) ?? '',
          lastModifiedDeviceId: (f['lastModifiedDeviceId'] as String?) ?? '',
          lastModifiedAt: dt('lastModifiedAt'),
          isDeleted: true,
          conflictPending: false,
        );
    }
    throw StateError('unreachable');
  }

  // --- Entry construction ------------------------------------------------

  BranchEntry _patientToEntry(Patient p) {
    return BranchEntry(
      key: kLocalBranchKey,
      label: 'mine',
      isLocal: true,
      deviceId: p.lastModifiedDeviceId,
      modifiedAt: p.lastModifiedAt,
      isDeleted: p.isDeleted,
      fields: {
        'firstName': p.firstName,
        'lastName': p.lastName,
        'dateOfBirth': p.dateOfBirth,
        'gender': p.gender,
        'phoneNumber': p.phoneNumber,
        'emergencyContact': p.emergencyContact,
        'bloodType': p.bloodType,
        'allergies': p.allergies,
        'chronicConditions': p.chronicConditions,
        'admissionNotes': p.admissionNotes,
        'registrationDate': p.registrationDate,
        'currentWard': p.currentWard,
        'assignedDoctor': p.assignedDoctor,
        'lamportTimestamp': p.lamportTimestamp,
        'originDeviceId': p.originDeviceId,
        'lastModifiedDeviceId': p.lastModifiedDeviceId,
        'lastModifiedAt': p.lastModifiedAt,
        'isDeleted': p.isDeleted,
      },
    );
  }

  BranchEntry _medicalRecordToEntry(MedicalRecord r) {
    return BranchEntry(
      key: kLocalBranchKey,
      label: 'mine',
      isLocal: true,
      deviceId: r.lastModifiedDeviceId,
      modifiedAt: r.lastModifiedAt,
      isDeleted: r.isDeleted,
      fields: {
        'patientId': r.patientId,
        'recordDate': r.recordDate,
        'recordType': r.recordType,
        'recordData': r.recordData,
        'recordedBy': r.recordedBy,
        'recordedByRole': r.recordedByRole,
        'severity': r.severity,
        'status': r.status,
        'lamportTimestamp': r.lamportTimestamp,
        'originDeviceId': r.originDeviceId,
        'lastModifiedDeviceId': r.lastModifiedDeviceId,
        'lastModifiedAt': r.lastModifiedAt,
        'isDeleted': r.isDeleted,
      },
    );
  }

  BranchEntry _branchToEntry(ConflictBranch b) {
    Map<String, Object?> parsed;
    try {
      final decoded = jsonDecode(b.payloadJson);
      parsed = (decoded is Map<String, Object?>)
          ? decoded
          : Map<String, Object?>.from(decoded as Map);
    } catch (_) {
      parsed = const <String, Object?>{};
    }
    // Normalise ISO-8601 strings back to DateTime so the union/equality
    // logic in [computeFieldSet] compares like with like against the
    // local row's typed columns.
    final fields = <String, Object?>{...parsed};
    for (final dateKey in const [
      'dateOfBirth',
      'registrationDate',
      'recordDate',
      'lastModifiedAt',
    ]) {
      final v = fields[dateKey];
      if (v is String) {
        try {
          fields[dateKey] = DateTime.parse(v);
        } catch (_) {
          // Leave the malformed string in place; downstream code will
          // surface a clearer error than a silent corruption.
        }
      }
    }
    return BranchEntry(
      key: b.id,
      label: _shortDeviceLabel(b.lastModifiedDeviceId),
      isLocal: false,
      deviceId: b.lastModifiedDeviceId,
      modifiedAt: b.lastModifiedAt,
      isDeleted: b.isDeleted,
      fields: fields,
    );
  }

  /// Trim a UUID-ish device id to its first 8 characters. The full id
  /// would crowd the chip; the short prefix is unique enough across
  /// the handful of phones in any one hospital deployment.
  static String _shortDeviceLabel(String deviceId) {
    if (deviceId.length <= 12) return deviceId;
    return deviceId.substring(0, 8);
  }

  // --- Build -------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_LoadResult>(
      future: _load,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return _ErrorState(error: snap.error!);
        }
        final load = snap.data!;
        return _buildLoaded(context, load);
      },
    );
  }

  Widget _buildLoaded(BuildContext context, _LoadResult load) {
    final theme = Theme.of(context);
    final isDeletion = isDeletionConflict(load.branches);
    final provenance = load.branches
        .map((b) => BranchProvenance(
              deviceName: b.label,
              userName: b.isLocal ? 'you' : b.deviceId,
              modifiedAt: b.modifiedAt,
            ))
        .toList(growable: false);
    final headerText = isDeletion
        ? 'This row was deleted on one device and edited on another. '
            'Pick which version wins.'
        : '${load.branches.length} versions — pick which to keep for each field';

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.tableName == _kTablePatients
                        ? 'Resolve patient conflict'
                        : 'Resolve record conflict',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Review later',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          ConflictProvenanceRow(branches: provenance),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              headerText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (_saveError != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                'Save failed: $_saveError',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          Expanded(
            child: isDeletion
                ? _buildDeletionChoice(context, load)
                : _buildFieldList(context, load),
          ),
          ConflictBulkActions(
            branchOptions: [
              for (final b in load.branches.where((b) => !b.isLocal))
                BranchActionLabel(
                  label: b.label,
                  onTap: () => _keepAllFrom(b.key, load.fieldSet),
                ),
            ],
            onKeepMine: () => _keepAllMine(load.fieldSet),
            onSaveMerge: _saving ? () {} : () => _save(load),
            onReviewLater: () => Navigator.of(context).pop(),
            enabled:
                !_saving && (!isDeletion || _deletionChoiceKeepRecord != null),
          ),
        ],
      ),
    );
  }

  Widget _buildFieldList(BuildContext context, _LoadResult load) {
    final theme = Theme.of(context);
    final conflicted = load.fieldSet.conflicted.entries.toList(growable: false);
    final agreed = load.fieldSet.agreed.entries.toList(growable: false);

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      children: [
        for (final entry in conflicted) _buildConflictedField(load, entry),
        if (agreed.isNotEmpty) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Agreed (${agreed.length})',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final a in agreed)
            ConflictAgreedFieldRow(
              fieldLabel: a.key,
              value: _formatValue(a.value),
            ),
        ],
      ],
    );
  }

  Widget _buildConflictedField(
    _LoadResult load,
    MapEntry<String, List<BranchEntry>> entry,
  ) {
    final field = entry.key;
    final branches = entry.value;
    final isFreetext = _kFreetextFields.contains(field);
    if (isFreetext) {
      return _FreetextFieldSection(
        fieldName: field,
        branches: branches,
        selectedKey: _selection[field] ?? kLocalBranchKey,
        manualEdit: _manualEdits[field],
        onPickBranch: (k) => _selectBranchForField(field, k),
        onOpenEditor: () => _openFreetextEditor(field, branches),
      );
    }
    return _CardRowSection(
      fieldName: field,
      branches: branches,
      selectedKey: _selection[field] ?? kLocalBranchKey,
      onPickBranch: (k) => _selectBranchForField(field, k),
    );
  }

  Future<void> _openFreetextEditor(
    String field,
    List<BranchEntry> branches,
  ) async {
    // Convention: free-text editor compares the local ("mine") branch
    // against the *currently selected* remote (or the first remote if
    // local is selected). Pre-fills the editor with whichever is
    // currently chosen.
    final local = branches.firstWhere((b) => b.isLocal);
    final remote = branches.firstWhere(
      (b) => !b.isLocal,
      orElse: () => local,
    );
    final currentSelKey = _selection[field] ?? kLocalBranchKey;
    final currentSel = branches.firstWhere(
      (b) => b.key == currentSelKey,
      orElse: () => local,
    );
    final initialEdit =
        _manualEdits[field] ?? (currentSel.fields[field] as String? ?? '');

    final result = await Navigator.of(context).push<String?>(
      MaterialPageRoute<String?>(
        builder: (editorContext) => ConflictFreetextEditor(
          fieldLabel: field,
          initialMine: (local.fields[field] as String?) ?? '',
          initialTheirs: (remote.fields[field] as String?) ?? '',
          initialEdit: initialEdit,
          onSave: (txt) => Navigator.of(editorContext).pop(txt),
          onCancel: () => Navigator.of(editorContext).pop(null),
        ),
        fullscreenDialog: true,
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _manualEdits[field] = result;
      });
    }
  }

  Widget _buildDeletionChoice(BuildContext context, _LoadResult load) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.restore),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 20),
              foregroundColor: _deletionChoiceKeepRecord == true
                  ? theme.colorScheme.primary
                  : null,
              side: BorderSide(
                color: _deletionChoiceKeepRecord == true
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outline,
                width: _deletionChoiceKeepRecord == true ? 2 : 1,
              ),
            ),
            onPressed: () => setState(() => _deletionChoiceKeepRecord = true),
            label: const Text('Keep this record (with edits)'),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.delete_outline),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 20),
              foregroundColor: _deletionChoiceKeepRecord == false
                  ? theme.colorScheme.error
                  : null,
              side: BorderSide(
                color: _deletionChoiceKeepRecord == false
                    ? theme.colorScheme.error
                    : theme.colorScheme.outline,
                width: _deletionChoiceKeepRecord == false ? 2 : 1,
              ),
            ),
            onPressed: () => setState(() => _deletionChoiceKeepRecord = false),
            label: const Text('Confirm deletion'),
          ),
        ],
      ),
    );
  }
}

/// In-memory loader result: every branch entry (local first) plus the
/// agreed/conflicted partition.
class _LoadResult {
  _LoadResult({required this.branches, required this.fieldSet});
  final List<BranchEntry> branches;
  final FieldSet fieldSet;
}

/// A horizontal row of [ConflictFieldCard]s for one conflicted field —
/// one card per branch. Wrap so narrow phones spill onto a second row.
class _CardRowSection extends StatelessWidget {
  const _CardRowSection({
    required this.fieldName,
    required this.branches,
    required this.selectedKey,
    required this.onPickBranch,
  });

  final String fieldName;
  final List<BranchEntry> branches;
  final String selectedKey;
  final ValueChanged<String> onPickBranch;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final b in branches)
            ConflictFieldCard(
              fieldLabel: fieldName,
              value: _formatValue(b.fields[fieldName]),
              subtitle: b.isLocal ? 'mine' : 'from ${b.label}',
              isSelected: b.key == selectedKey,
              onTap: () => onPickBranch(b.key),
              width: 160,
            ),
        ],
      ),
    );
  }
}

/// Compact display for a free-text conflict — shows the line count and
/// a "edit" button. Tapping expand swaps in a [ConflictFreetextDiff];
/// tapping edit opens the full-screen editor.
class _FreetextFieldSection extends StatefulWidget {
  const _FreetextFieldSection({
    required this.fieldName,
    required this.branches,
    required this.selectedKey,
    required this.manualEdit,
    required this.onPickBranch,
    required this.onOpenEditor,
  });

  final String fieldName;
  final List<BranchEntry> branches;
  final String selectedKey;
  final String? manualEdit;
  final ValueChanged<String> onPickBranch;
  final VoidCallback onOpenEditor;

  @override
  State<_FreetextFieldSection> createState() => _FreetextFieldSectionState();
}

class _FreetextFieldSectionState extends State<_FreetextFieldSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final local = widget.branches.firstWhere((b) => b.isLocal);
    final remote = widget.branches.firstWhere(
      (b) => !b.isLocal,
      orElse: () => local,
    );
    final mineText = (local.fields[widget.fieldName] as String?) ?? '';
    final theirsText = (remote.fields[widget.fieldName] as String?) ?? '';
    final mineLines = _countLines(mineText);
    final theirsLines = _countLines(theirsText);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.fieldName,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.manualEdit != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    'edited',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              TextButton.icon(
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                label: Text('mine $mineLines / theirs $theirsLines'),
              ),
              IconButton(
                tooltip: 'Edit merged value',
                icon: const Icon(Icons.edit),
                onPressed: widget.onOpenEditor,
              ),
            ],
          ),
          if (_expanded) ...[
            ConflictFreetextDiff(mine: mineText, theirs: theirsText),
            const SizedBox(height: 6),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final b in widget.branches)
                ConflictFieldCard(
                  fieldLabel: widget.fieldName,
                  value: _truncate(
                      (b.fields[widget.fieldName] as String?) ?? '', 40),
                  subtitle: b.isLocal ? 'mine' : 'from ${b.label}',
                  isSelected:
                      b.key == widget.selectedKey && widget.manualEdit == null,
                  onTap: () => widget.onPickBranch(b.key),
                  width: 200,
                ),
            ],
          ),
        ],
      ),
    );
  }

  static int _countLines(String s) {
    if (s.isEmpty) return 0;
    return s.split('\n').length;
  }

  static String _truncate(String s, int max) {
    if (s.length <= max) return s;
    return '${s.substring(0, max)}…';
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error});
  final Object error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, color: theme.colorScheme.error, size: 48),
          const SizedBox(height: 12),
          Text(
            'Could not load conflict',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            '$error',
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

String _formatValue(Object? v) {
  if (v == null) return '';
  if (v is DateTime) {
    final iso = v.toIso8601String();
    // Trim sub-second precision and TZ marker for readability.
    final tIdx = iso.indexOf('T');
    if (tIdx < 0) return iso;
    final datePart = iso.substring(0, tIdx);
    final timePart = iso.substring(tIdx + 1);
    final hhmm = timePart.length >= 5 ? timePart.substring(0, 5) : timePart;
    return '$datePart $hhmm';
  }
  return v.toString();
}
