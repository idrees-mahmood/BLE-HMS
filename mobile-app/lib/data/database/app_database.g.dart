// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $PatientsTable extends Patients with TableInfo<$PatientsTable, Patient> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PatientsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _patientIdMeta =
      const VerificationMeta('patientId');
  @override
  late final GeneratedColumn<String> patientId = GeneratedColumn<String>(
      'patient_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _firstNameMeta =
      const VerificationMeta('firstName');
  @override
  late final GeneratedColumn<String> firstName = GeneratedColumn<String>(
      'first_name', aliasedName, false,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 1, maxTextLength: 100),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _lastNameMeta =
      const VerificationMeta('lastName');
  @override
  late final GeneratedColumn<String> lastName = GeneratedColumn<String>(
      'last_name', aliasedName, false,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 1, maxTextLength: 100),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _dateOfBirthMeta =
      const VerificationMeta('dateOfBirth');
  @override
  late final GeneratedColumn<DateTime> dateOfBirth = GeneratedColumn<DateTime>(
      'date_of_birth', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _genderMeta = const VerificationMeta('gender');
  @override
  late final GeneratedColumn<String> gender = GeneratedColumn<String>(
      'gender', aliasedName, false,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 1, maxTextLength: 20),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _phoneNumberMeta =
      const VerificationMeta('phoneNumber');
  @override
  late final GeneratedColumn<String> phoneNumber = GeneratedColumn<String>(
      'phone_number', aliasedName, true,
      additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 20),
      type: DriftSqlType.string,
      requiredDuringInsert: false);
  static const VerificationMeta _emergencyContactMeta =
      const VerificationMeta('emergencyContact');
  @override
  late final GeneratedColumn<String> emergencyContact = GeneratedColumn<String>(
      'emergency_contact', aliasedName, true,
      additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 100),
      type: DriftSqlType.string,
      requiredDuringInsert: false);
  static const VerificationMeta _bloodTypeMeta =
      const VerificationMeta('bloodType');
  @override
  late final GeneratedColumn<String> bloodType = GeneratedColumn<String>(
      'blood_type', aliasedName, true,
      additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 10),
      type: DriftSqlType.string,
      requiredDuringInsert: false);
  static const VerificationMeta _allergiesMeta =
      const VerificationMeta('allergies');
  @override
  late final GeneratedColumn<String> allergies = GeneratedColumn<String>(
      'allergies', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _chronicConditionsMeta =
      const VerificationMeta('chronicConditions');
  @override
  late final GeneratedColumn<String> chronicConditions =
      GeneratedColumn<String>('chronic_conditions', aliasedName, true,
          type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _admissionNotesMeta =
      const VerificationMeta('admissionNotes');
  @override
  late final GeneratedColumn<String> admissionNotes = GeneratedColumn<String>(
      'admission_notes', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _registrationDateMeta =
      const VerificationMeta('registrationDate');
  @override
  late final GeneratedColumn<DateTime> registrationDate =
      GeneratedColumn<DateTime>('registration_date', aliasedName, false,
          type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _currentWardMeta =
      const VerificationMeta('currentWard');
  @override
  late final GeneratedColumn<String> currentWard = GeneratedColumn<String>(
      'current_ward', aliasedName, true,
      additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 50),
      type: DriftSqlType.string,
      requiredDuringInsert: false);
  static const VerificationMeta _assignedDoctorMeta =
      const VerificationMeta('assignedDoctor');
  @override
  late final GeneratedColumn<String> assignedDoctor = GeneratedColumn<String>(
      'assigned_doctor', aliasedName, true,
      additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 100),
      type: DriftSqlType.string,
      requiredDuringInsert: false);
  static const VerificationMeta _lamportTimestampMeta =
      const VerificationMeta('lamportTimestamp');
  @override
  late final GeneratedColumn<int> lamportTimestamp = GeneratedColumn<int>(
      'lamport_timestamp', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _originDeviceIdMeta =
      const VerificationMeta('originDeviceId');
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
      'origin_device_id', aliasedName, false,
      additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 36),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _lastModifiedDeviceIdMeta =
      const VerificationMeta('lastModifiedDeviceId');
  @override
  late final GeneratedColumn<String> lastModifiedDeviceId =
      GeneratedColumn<String>('last_modified_device_id', aliasedName, false,
          additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 36),
          type: DriftSqlType.string,
          requiredDuringInsert: true);
  static const VerificationMeta _lastModifiedAtMeta =
      const VerificationMeta('lastModifiedAt');
  @override
  late final GeneratedColumn<DateTime> lastModifiedAt =
      GeneratedColumn<DateTime>('last_modified_at', aliasedName, false,
          type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _isDeletedMeta =
      const VerificationMeta('isDeleted');
  @override
  late final GeneratedColumn<bool> isDeleted = GeneratedColumn<bool>(
      'is_deleted', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("is_deleted" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _parentLamportMeta =
      const VerificationMeta('parentLamport');
  @override
  late final GeneratedColumn<int> parentLamport = GeneratedColumn<int>(
      'parent_lamport', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _parentRowHashMeta =
      const VerificationMeta('parentRowHash');
  @override
  late final GeneratedColumn<String> parentRowHash = GeneratedColumn<String>(
      'parent_row_hash', aliasedName, true,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 32, maxTextLength: 32),
      type: DriftSqlType.string,
      requiredDuringInsert: false);
  static const VerificationMeta _rowLeafHashMeta =
      const VerificationMeta('rowLeafHash');
  @override
  late final GeneratedColumn<String> rowLeafHash = GeneratedColumn<String>(
      'row_leaf_hash', aliasedName, true,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 32, maxTextLength: 32),
      type: DriftSqlType.string,
      requiredDuringInsert: false);
  static const VerificationMeta _conflictPendingMeta =
      const VerificationMeta('conflictPending');
  @override
  late final GeneratedColumn<bool> conflictPending = GeneratedColumn<bool>(
      'conflict_pending', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("conflict_pending" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _syncedAtMeta =
      const VerificationMeta('syncedAt');
  @override
  late final GeneratedColumn<DateTime> syncedAt = GeneratedColumn<DateTime>(
      'synced_at', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        patientId,
        firstName,
        lastName,
        dateOfBirth,
        gender,
        phoneNumber,
        emergencyContact,
        bloodType,
        allergies,
        chronicConditions,
        admissionNotes,
        registrationDate,
        currentWard,
        assignedDoctor,
        lamportTimestamp,
        originDeviceId,
        lastModifiedDeviceId,
        lastModifiedAt,
        isDeleted,
        parentLamport,
        parentRowHash,
        rowLeafHash,
        conflictPending,
        syncedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'patients';
  @override
  VerificationContext validateIntegrity(Insertable<Patient> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('patient_id')) {
      context.handle(_patientIdMeta,
          patientId.isAcceptableOrUnknown(data['patient_id']!, _patientIdMeta));
    } else if (isInserting) {
      context.missing(_patientIdMeta);
    }
    if (data.containsKey('first_name')) {
      context.handle(_firstNameMeta,
          firstName.isAcceptableOrUnknown(data['first_name']!, _firstNameMeta));
    } else if (isInserting) {
      context.missing(_firstNameMeta);
    }
    if (data.containsKey('last_name')) {
      context.handle(_lastNameMeta,
          lastName.isAcceptableOrUnknown(data['last_name']!, _lastNameMeta));
    } else if (isInserting) {
      context.missing(_lastNameMeta);
    }
    if (data.containsKey('date_of_birth')) {
      context.handle(
          _dateOfBirthMeta,
          dateOfBirth.isAcceptableOrUnknown(
              data['date_of_birth']!, _dateOfBirthMeta));
    } else if (isInserting) {
      context.missing(_dateOfBirthMeta);
    }
    if (data.containsKey('gender')) {
      context.handle(_genderMeta,
          gender.isAcceptableOrUnknown(data['gender']!, _genderMeta));
    } else if (isInserting) {
      context.missing(_genderMeta);
    }
    if (data.containsKey('phone_number')) {
      context.handle(
          _phoneNumberMeta,
          phoneNumber.isAcceptableOrUnknown(
              data['phone_number']!, _phoneNumberMeta));
    }
    if (data.containsKey('emergency_contact')) {
      context.handle(
          _emergencyContactMeta,
          emergencyContact.isAcceptableOrUnknown(
              data['emergency_contact']!, _emergencyContactMeta));
    }
    if (data.containsKey('blood_type')) {
      context.handle(_bloodTypeMeta,
          bloodType.isAcceptableOrUnknown(data['blood_type']!, _bloodTypeMeta));
    }
    if (data.containsKey('allergies')) {
      context.handle(_allergiesMeta,
          allergies.isAcceptableOrUnknown(data['allergies']!, _allergiesMeta));
    }
    if (data.containsKey('chronic_conditions')) {
      context.handle(
          _chronicConditionsMeta,
          chronicConditions.isAcceptableOrUnknown(
              data['chronic_conditions']!, _chronicConditionsMeta));
    }
    if (data.containsKey('admission_notes')) {
      context.handle(
          _admissionNotesMeta,
          admissionNotes.isAcceptableOrUnknown(
              data['admission_notes']!, _admissionNotesMeta));
    }
    if (data.containsKey('registration_date')) {
      context.handle(
          _registrationDateMeta,
          registrationDate.isAcceptableOrUnknown(
              data['registration_date']!, _registrationDateMeta));
    } else if (isInserting) {
      context.missing(_registrationDateMeta);
    }
    if (data.containsKey('current_ward')) {
      context.handle(
          _currentWardMeta,
          currentWard.isAcceptableOrUnknown(
              data['current_ward']!, _currentWardMeta));
    }
    if (data.containsKey('assigned_doctor')) {
      context.handle(
          _assignedDoctorMeta,
          assignedDoctor.isAcceptableOrUnknown(
              data['assigned_doctor']!, _assignedDoctorMeta));
    }
    if (data.containsKey('lamport_timestamp')) {
      context.handle(
          _lamportTimestampMeta,
          lamportTimestamp.isAcceptableOrUnknown(
              data['lamport_timestamp']!, _lamportTimestampMeta));
    } else if (isInserting) {
      context.missing(_lamportTimestampMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
          _originDeviceIdMeta,
          originDeviceId.isAcceptableOrUnknown(
              data['origin_device_id']!, _originDeviceIdMeta));
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('last_modified_device_id')) {
      context.handle(
          _lastModifiedDeviceIdMeta,
          lastModifiedDeviceId.isAcceptableOrUnknown(
              data['last_modified_device_id']!, _lastModifiedDeviceIdMeta));
    } else if (isInserting) {
      context.missing(_lastModifiedDeviceIdMeta);
    }
    if (data.containsKey('last_modified_at')) {
      context.handle(
          _lastModifiedAtMeta,
          lastModifiedAt.isAcceptableOrUnknown(
              data['last_modified_at']!, _lastModifiedAtMeta));
    } else if (isInserting) {
      context.missing(_lastModifiedAtMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(_isDeletedMeta,
          isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta));
    }
    if (data.containsKey('parent_lamport')) {
      context.handle(
          _parentLamportMeta,
          parentLamport.isAcceptableOrUnknown(
              data['parent_lamport']!, _parentLamportMeta));
    }
    if (data.containsKey('parent_row_hash')) {
      context.handle(
          _parentRowHashMeta,
          parentRowHash.isAcceptableOrUnknown(
              data['parent_row_hash']!, _parentRowHashMeta));
    }
    if (data.containsKey('row_leaf_hash')) {
      context.handle(
          _rowLeafHashMeta,
          rowLeafHash.isAcceptableOrUnknown(
              data['row_leaf_hash']!, _rowLeafHashMeta));
    }
    if (data.containsKey('conflict_pending')) {
      context.handle(
          _conflictPendingMeta,
          conflictPending.isAcceptableOrUnknown(
              data['conflict_pending']!, _conflictPendingMeta));
    }
    if (data.containsKey('synced_at')) {
      context.handle(_syncedAtMeta,
          syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {patientId};
  @override
  Patient map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Patient(
      patientId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}patient_id'])!,
      firstName: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}first_name'])!,
      lastName: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}last_name'])!,
      dateOfBirth: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}date_of_birth'])!,
      gender: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}gender'])!,
      phoneNumber: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}phone_number']),
      emergencyContact: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}emergency_contact']),
      bloodType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}blood_type']),
      allergies: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}allergies']),
      chronicConditions: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}chronic_conditions']),
      admissionNotes: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}admission_notes']),
      registrationDate: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}registration_date'])!,
      currentWard: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}current_ward']),
      assignedDoctor: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}assigned_doctor']),
      lamportTimestamp: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}lamport_timestamp'])!,
      originDeviceId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}origin_device_id'])!,
      lastModifiedDeviceId: attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}last_modified_device_id'])!,
      lastModifiedAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}last_modified_at'])!,
      isDeleted: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}is_deleted'])!,
      parentLamport: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}parent_lamport']),
      parentRowHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}parent_row_hash']),
      rowLeafHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}row_leaf_hash']),
      conflictPending: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}conflict_pending'])!,
      syncedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}synced_at']),
    );
  }

  @override
  $PatientsTable createAlias(String alias) {
    return $PatientsTable(attachedDatabase, alias);
  }
}

class Patient extends DataClass implements Insertable<Patient> {
  final String patientId;
  final String firstName;
  final String lastName;
  final DateTime dateOfBirth;
  final String gender;
  final String? phoneNumber;
  final String? emergencyContact;
  final String? bloodType;
  final String? allergies;
  final String? chronicConditions;
  final String? admissionNotes;
  final DateTime registrationDate;
  final String? currentWard;
  final String? assignedDoctor;
  final int lamportTimestamp;
  final String originDeviceId;
  final String lastModifiedDeviceId;
  final DateTime lastModifiedAt;
  final bool isDeleted;

  /// Lamport of the version the editor saw at edit time. NULL only
  /// for pre-existing rows migrated from schema v3.
  final int? parentLamport;

  /// 128-bit truncated SHA-256 of the row content the editor was
  /// looking at when they pressed save (32 hex chars). NULL only
  /// for pre-existing rows migrated from schema v3.
  final String? parentRowHash;

  /// Cached Merkle leaf hash — `sha128(id:lamport:isDeleted:content_hash)`.
  /// Recomputed transactionally by the DAO on every insert/update/delete.
  /// NULL means "not yet computed" (for example, a migrated schema-v3 row).
  /// `MerkleTreeBuilder` recomputes null hashes inline in memory without
  /// persisting them; non-NULL values must be exactly 32 hex chars.
  final String? rowLeafHash;

  /// Denormalised cache of `EXISTS(SELECT 1 FROM conflict_branches
  /// WHERE table='patients' AND row_id=patient_id)`.
  final bool conflictPending;

  /// Local wall-clock when THIS device first persisted the row via an
  /// inbound sync (null = the row was created locally here, never received).
  /// Device-LOCAL and immutable after first arrival — stamped only on the
  /// sync clean-insert path, never on local create/edit or conflict merge.
  /// Excluded from every content/leaf hash (it differs per device, so
  /// hashing it would manufacture divergence). Surfaced in the UI as
  /// "synced here" so convergence latency (lastModifiedAt → syncedAt) can be
  /// read off a record by hand. Added in schema v9.
  final DateTime? syncedAt;
  const Patient(
      {required this.patientId,
      required this.firstName,
      required this.lastName,
      required this.dateOfBirth,
      required this.gender,
      this.phoneNumber,
      this.emergencyContact,
      this.bloodType,
      this.allergies,
      this.chronicConditions,
      this.admissionNotes,
      required this.registrationDate,
      this.currentWard,
      this.assignedDoctor,
      required this.lamportTimestamp,
      required this.originDeviceId,
      required this.lastModifiedDeviceId,
      required this.lastModifiedAt,
      required this.isDeleted,
      this.parentLamport,
      this.parentRowHash,
      this.rowLeafHash,
      required this.conflictPending,
      this.syncedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['patient_id'] = Variable<String>(patientId);
    map['first_name'] = Variable<String>(firstName);
    map['last_name'] = Variable<String>(lastName);
    map['date_of_birth'] = Variable<DateTime>(dateOfBirth);
    map['gender'] = Variable<String>(gender);
    if (!nullToAbsent || phoneNumber != null) {
      map['phone_number'] = Variable<String>(phoneNumber);
    }
    if (!nullToAbsent || emergencyContact != null) {
      map['emergency_contact'] = Variable<String>(emergencyContact);
    }
    if (!nullToAbsent || bloodType != null) {
      map['blood_type'] = Variable<String>(bloodType);
    }
    if (!nullToAbsent || allergies != null) {
      map['allergies'] = Variable<String>(allergies);
    }
    if (!nullToAbsent || chronicConditions != null) {
      map['chronic_conditions'] = Variable<String>(chronicConditions);
    }
    if (!nullToAbsent || admissionNotes != null) {
      map['admission_notes'] = Variable<String>(admissionNotes);
    }
    map['registration_date'] = Variable<DateTime>(registrationDate);
    if (!nullToAbsent || currentWard != null) {
      map['current_ward'] = Variable<String>(currentWard);
    }
    if (!nullToAbsent || assignedDoctor != null) {
      map['assigned_doctor'] = Variable<String>(assignedDoctor);
    }
    map['lamport_timestamp'] = Variable<int>(lamportTimestamp);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['last_modified_device_id'] = Variable<String>(lastModifiedDeviceId);
    map['last_modified_at'] = Variable<DateTime>(lastModifiedAt);
    map['is_deleted'] = Variable<bool>(isDeleted);
    if (!nullToAbsent || parentLamport != null) {
      map['parent_lamport'] = Variable<int>(parentLamport);
    }
    if (!nullToAbsent || parentRowHash != null) {
      map['parent_row_hash'] = Variable<String>(parentRowHash);
    }
    if (!nullToAbsent || rowLeafHash != null) {
      map['row_leaf_hash'] = Variable<String>(rowLeafHash);
    }
    map['conflict_pending'] = Variable<bool>(conflictPending);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<DateTime>(syncedAt);
    }
    return map;
  }

  PatientsCompanion toCompanion(bool nullToAbsent) {
    return PatientsCompanion(
      patientId: Value(patientId),
      firstName: Value(firstName),
      lastName: Value(lastName),
      dateOfBirth: Value(dateOfBirth),
      gender: Value(gender),
      phoneNumber: phoneNumber == null && nullToAbsent
          ? const Value.absent()
          : Value(phoneNumber),
      emergencyContact: emergencyContact == null && nullToAbsent
          ? const Value.absent()
          : Value(emergencyContact),
      bloodType: bloodType == null && nullToAbsent
          ? const Value.absent()
          : Value(bloodType),
      allergies: allergies == null && nullToAbsent
          ? const Value.absent()
          : Value(allergies),
      chronicConditions: chronicConditions == null && nullToAbsent
          ? const Value.absent()
          : Value(chronicConditions),
      admissionNotes: admissionNotes == null && nullToAbsent
          ? const Value.absent()
          : Value(admissionNotes),
      registrationDate: Value(registrationDate),
      currentWard: currentWard == null && nullToAbsent
          ? const Value.absent()
          : Value(currentWard),
      assignedDoctor: assignedDoctor == null && nullToAbsent
          ? const Value.absent()
          : Value(assignedDoctor),
      lamportTimestamp: Value(lamportTimestamp),
      originDeviceId: Value(originDeviceId),
      lastModifiedDeviceId: Value(lastModifiedDeviceId),
      lastModifiedAt: Value(lastModifiedAt),
      isDeleted: Value(isDeleted),
      parentLamport: parentLamport == null && nullToAbsent
          ? const Value.absent()
          : Value(parentLamport),
      parentRowHash: parentRowHash == null && nullToAbsent
          ? const Value.absent()
          : Value(parentRowHash),
      rowLeafHash: rowLeafHash == null && nullToAbsent
          ? const Value.absent()
          : Value(rowLeafHash),
      conflictPending: Value(conflictPending),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
    );
  }

  factory Patient.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Patient(
      patientId: serializer.fromJson<String>(json['patientId']),
      firstName: serializer.fromJson<String>(json['firstName']),
      lastName: serializer.fromJson<String>(json['lastName']),
      dateOfBirth: serializer.fromJson<DateTime>(json['dateOfBirth']),
      gender: serializer.fromJson<String>(json['gender']),
      phoneNumber: serializer.fromJson<String?>(json['phoneNumber']),
      emergencyContact: serializer.fromJson<String?>(json['emergencyContact']),
      bloodType: serializer.fromJson<String?>(json['bloodType']),
      allergies: serializer.fromJson<String?>(json['allergies']),
      chronicConditions:
          serializer.fromJson<String?>(json['chronicConditions']),
      admissionNotes: serializer.fromJson<String?>(json['admissionNotes']),
      registrationDate: serializer.fromJson<DateTime>(json['registrationDate']),
      currentWard: serializer.fromJson<String?>(json['currentWard']),
      assignedDoctor: serializer.fromJson<String?>(json['assignedDoctor']),
      lamportTimestamp: serializer.fromJson<int>(json['lamportTimestamp']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      lastModifiedDeviceId:
          serializer.fromJson<String>(json['lastModifiedDeviceId']),
      lastModifiedAt: serializer.fromJson<DateTime>(json['lastModifiedAt']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
      parentLamport: serializer.fromJson<int?>(json['parentLamport']),
      parentRowHash: serializer.fromJson<String?>(json['parentRowHash']),
      rowLeafHash: serializer.fromJson<String?>(json['rowLeafHash']),
      conflictPending: serializer.fromJson<bool>(json['conflictPending']),
      syncedAt: serializer.fromJson<DateTime?>(json['syncedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'patientId': serializer.toJson<String>(patientId),
      'firstName': serializer.toJson<String>(firstName),
      'lastName': serializer.toJson<String>(lastName),
      'dateOfBirth': serializer.toJson<DateTime>(dateOfBirth),
      'gender': serializer.toJson<String>(gender),
      'phoneNumber': serializer.toJson<String?>(phoneNumber),
      'emergencyContact': serializer.toJson<String?>(emergencyContact),
      'bloodType': serializer.toJson<String?>(bloodType),
      'allergies': serializer.toJson<String?>(allergies),
      'chronicConditions': serializer.toJson<String?>(chronicConditions),
      'admissionNotes': serializer.toJson<String?>(admissionNotes),
      'registrationDate': serializer.toJson<DateTime>(registrationDate),
      'currentWard': serializer.toJson<String?>(currentWard),
      'assignedDoctor': serializer.toJson<String?>(assignedDoctor),
      'lamportTimestamp': serializer.toJson<int>(lamportTimestamp),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'lastModifiedDeviceId': serializer.toJson<String>(lastModifiedDeviceId),
      'lastModifiedAt': serializer.toJson<DateTime>(lastModifiedAt),
      'isDeleted': serializer.toJson<bool>(isDeleted),
      'parentLamport': serializer.toJson<int?>(parentLamport),
      'parentRowHash': serializer.toJson<String?>(parentRowHash),
      'rowLeafHash': serializer.toJson<String?>(rowLeafHash),
      'conflictPending': serializer.toJson<bool>(conflictPending),
      'syncedAt': serializer.toJson<DateTime?>(syncedAt),
    };
  }

  Patient copyWith(
          {String? patientId,
          String? firstName,
          String? lastName,
          DateTime? dateOfBirth,
          String? gender,
          Value<String?> phoneNumber = const Value.absent(),
          Value<String?> emergencyContact = const Value.absent(),
          Value<String?> bloodType = const Value.absent(),
          Value<String?> allergies = const Value.absent(),
          Value<String?> chronicConditions = const Value.absent(),
          Value<String?> admissionNotes = const Value.absent(),
          DateTime? registrationDate,
          Value<String?> currentWard = const Value.absent(),
          Value<String?> assignedDoctor = const Value.absent(),
          int? lamportTimestamp,
          String? originDeviceId,
          String? lastModifiedDeviceId,
          DateTime? lastModifiedAt,
          bool? isDeleted,
          Value<int?> parentLamport = const Value.absent(),
          Value<String?> parentRowHash = const Value.absent(),
          Value<String?> rowLeafHash = const Value.absent(),
          bool? conflictPending,
          Value<DateTime?> syncedAt = const Value.absent()}) =>
      Patient(
        patientId: patientId ?? this.patientId,
        firstName: firstName ?? this.firstName,
        lastName: lastName ?? this.lastName,
        dateOfBirth: dateOfBirth ?? this.dateOfBirth,
        gender: gender ?? this.gender,
        phoneNumber: phoneNumber.present ? phoneNumber.value : this.phoneNumber,
        emergencyContact: emergencyContact.present
            ? emergencyContact.value
            : this.emergencyContact,
        bloodType: bloodType.present ? bloodType.value : this.bloodType,
        allergies: allergies.present ? allergies.value : this.allergies,
        chronicConditions: chronicConditions.present
            ? chronicConditions.value
            : this.chronicConditions,
        admissionNotes:
            admissionNotes.present ? admissionNotes.value : this.admissionNotes,
        registrationDate: registrationDate ?? this.registrationDate,
        currentWard: currentWard.present ? currentWard.value : this.currentWard,
        assignedDoctor:
            assignedDoctor.present ? assignedDoctor.value : this.assignedDoctor,
        lamportTimestamp: lamportTimestamp ?? this.lamportTimestamp,
        originDeviceId: originDeviceId ?? this.originDeviceId,
        lastModifiedDeviceId: lastModifiedDeviceId ?? this.lastModifiedDeviceId,
        lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
        isDeleted: isDeleted ?? this.isDeleted,
        parentLamport:
            parentLamport.present ? parentLamport.value : this.parentLamport,
        parentRowHash:
            parentRowHash.present ? parentRowHash.value : this.parentRowHash,
        rowLeafHash: rowLeafHash.present ? rowLeafHash.value : this.rowLeafHash,
        conflictPending: conflictPending ?? this.conflictPending,
        syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
      );
  Patient copyWithCompanion(PatientsCompanion data) {
    return Patient(
      patientId: data.patientId.present ? data.patientId.value : this.patientId,
      firstName: data.firstName.present ? data.firstName.value : this.firstName,
      lastName: data.lastName.present ? data.lastName.value : this.lastName,
      dateOfBirth:
          data.dateOfBirth.present ? data.dateOfBirth.value : this.dateOfBirth,
      gender: data.gender.present ? data.gender.value : this.gender,
      phoneNumber:
          data.phoneNumber.present ? data.phoneNumber.value : this.phoneNumber,
      emergencyContact: data.emergencyContact.present
          ? data.emergencyContact.value
          : this.emergencyContact,
      bloodType: data.bloodType.present ? data.bloodType.value : this.bloodType,
      allergies: data.allergies.present ? data.allergies.value : this.allergies,
      chronicConditions: data.chronicConditions.present
          ? data.chronicConditions.value
          : this.chronicConditions,
      admissionNotes: data.admissionNotes.present
          ? data.admissionNotes.value
          : this.admissionNotes,
      registrationDate: data.registrationDate.present
          ? data.registrationDate.value
          : this.registrationDate,
      currentWard:
          data.currentWard.present ? data.currentWard.value : this.currentWard,
      assignedDoctor: data.assignedDoctor.present
          ? data.assignedDoctor.value
          : this.assignedDoctor,
      lamportTimestamp: data.lamportTimestamp.present
          ? data.lamportTimestamp.value
          : this.lamportTimestamp,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      lastModifiedDeviceId: data.lastModifiedDeviceId.present
          ? data.lastModifiedDeviceId.value
          : this.lastModifiedDeviceId,
      lastModifiedAt: data.lastModifiedAt.present
          ? data.lastModifiedAt.value
          : this.lastModifiedAt,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      parentLamport: data.parentLamport.present
          ? data.parentLamport.value
          : this.parentLamport,
      parentRowHash: data.parentRowHash.present
          ? data.parentRowHash.value
          : this.parentRowHash,
      rowLeafHash:
          data.rowLeafHash.present ? data.rowLeafHash.value : this.rowLeafHash,
      conflictPending: data.conflictPending.present
          ? data.conflictPending.value
          : this.conflictPending,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Patient(')
          ..write('patientId: $patientId, ')
          ..write('firstName: $firstName, ')
          ..write('lastName: $lastName, ')
          ..write('dateOfBirth: $dateOfBirth, ')
          ..write('gender: $gender, ')
          ..write('phoneNumber: $phoneNumber, ')
          ..write('emergencyContact: $emergencyContact, ')
          ..write('bloodType: $bloodType, ')
          ..write('allergies: $allergies, ')
          ..write('chronicConditions: $chronicConditions, ')
          ..write('admissionNotes: $admissionNotes, ')
          ..write('registrationDate: $registrationDate, ')
          ..write('currentWard: $currentWard, ')
          ..write('assignedDoctor: $assignedDoctor, ')
          ..write('lamportTimestamp: $lamportTimestamp, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('lastModifiedDeviceId: $lastModifiedDeviceId, ')
          ..write('lastModifiedAt: $lastModifiedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('parentLamport: $parentLamport, ')
          ..write('parentRowHash: $parentRowHash, ')
          ..write('rowLeafHash: $rowLeafHash, ')
          ..write('conflictPending: $conflictPending, ')
          ..write('syncedAt: $syncedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
        patientId,
        firstName,
        lastName,
        dateOfBirth,
        gender,
        phoneNumber,
        emergencyContact,
        bloodType,
        allergies,
        chronicConditions,
        admissionNotes,
        registrationDate,
        currentWard,
        assignedDoctor,
        lamportTimestamp,
        originDeviceId,
        lastModifiedDeviceId,
        lastModifiedAt,
        isDeleted,
        parentLamport,
        parentRowHash,
        rowLeafHash,
        conflictPending,
        syncedAt
      ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Patient &&
          other.patientId == this.patientId &&
          other.firstName == this.firstName &&
          other.lastName == this.lastName &&
          other.dateOfBirth == this.dateOfBirth &&
          other.gender == this.gender &&
          other.phoneNumber == this.phoneNumber &&
          other.emergencyContact == this.emergencyContact &&
          other.bloodType == this.bloodType &&
          other.allergies == this.allergies &&
          other.chronicConditions == this.chronicConditions &&
          other.admissionNotes == this.admissionNotes &&
          other.registrationDate == this.registrationDate &&
          other.currentWard == this.currentWard &&
          other.assignedDoctor == this.assignedDoctor &&
          other.lamportTimestamp == this.lamportTimestamp &&
          other.originDeviceId == this.originDeviceId &&
          other.lastModifiedDeviceId == this.lastModifiedDeviceId &&
          other.lastModifiedAt == this.lastModifiedAt &&
          other.isDeleted == this.isDeleted &&
          other.parentLamport == this.parentLamport &&
          other.parentRowHash == this.parentRowHash &&
          other.rowLeafHash == this.rowLeafHash &&
          other.conflictPending == this.conflictPending &&
          other.syncedAt == this.syncedAt);
}

class PatientsCompanion extends UpdateCompanion<Patient> {
  final Value<String> patientId;
  final Value<String> firstName;
  final Value<String> lastName;
  final Value<DateTime> dateOfBirth;
  final Value<String> gender;
  final Value<String?> phoneNumber;
  final Value<String?> emergencyContact;
  final Value<String?> bloodType;
  final Value<String?> allergies;
  final Value<String?> chronicConditions;
  final Value<String?> admissionNotes;
  final Value<DateTime> registrationDate;
  final Value<String?> currentWard;
  final Value<String?> assignedDoctor;
  final Value<int> lamportTimestamp;
  final Value<String> originDeviceId;
  final Value<String> lastModifiedDeviceId;
  final Value<DateTime> lastModifiedAt;
  final Value<bool> isDeleted;
  final Value<int?> parentLamport;
  final Value<String?> parentRowHash;
  final Value<String?> rowLeafHash;
  final Value<bool> conflictPending;
  final Value<DateTime?> syncedAt;
  final Value<int> rowid;
  const PatientsCompanion({
    this.patientId = const Value.absent(),
    this.firstName = const Value.absent(),
    this.lastName = const Value.absent(),
    this.dateOfBirth = const Value.absent(),
    this.gender = const Value.absent(),
    this.phoneNumber = const Value.absent(),
    this.emergencyContact = const Value.absent(),
    this.bloodType = const Value.absent(),
    this.allergies = const Value.absent(),
    this.chronicConditions = const Value.absent(),
    this.admissionNotes = const Value.absent(),
    this.registrationDate = const Value.absent(),
    this.currentWard = const Value.absent(),
    this.assignedDoctor = const Value.absent(),
    this.lamportTimestamp = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.lastModifiedDeviceId = const Value.absent(),
    this.lastModifiedAt = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.parentLamport = const Value.absent(),
    this.parentRowHash = const Value.absent(),
    this.rowLeafHash = const Value.absent(),
    this.conflictPending = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PatientsCompanion.insert({
    required String patientId,
    required String firstName,
    required String lastName,
    required DateTime dateOfBirth,
    required String gender,
    this.phoneNumber = const Value.absent(),
    this.emergencyContact = const Value.absent(),
    this.bloodType = const Value.absent(),
    this.allergies = const Value.absent(),
    this.chronicConditions = const Value.absent(),
    this.admissionNotes = const Value.absent(),
    required DateTime registrationDate,
    this.currentWard = const Value.absent(),
    this.assignedDoctor = const Value.absent(),
    required int lamportTimestamp,
    required String originDeviceId,
    required String lastModifiedDeviceId,
    required DateTime lastModifiedAt,
    this.isDeleted = const Value.absent(),
    this.parentLamport = const Value.absent(),
    this.parentRowHash = const Value.absent(),
    this.rowLeafHash = const Value.absent(),
    this.conflictPending = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : patientId = Value(patientId),
        firstName = Value(firstName),
        lastName = Value(lastName),
        dateOfBirth = Value(dateOfBirth),
        gender = Value(gender),
        registrationDate = Value(registrationDate),
        lamportTimestamp = Value(lamportTimestamp),
        originDeviceId = Value(originDeviceId),
        lastModifiedDeviceId = Value(lastModifiedDeviceId),
        lastModifiedAt = Value(lastModifiedAt);
  static Insertable<Patient> custom({
    Expression<String>? patientId,
    Expression<String>? firstName,
    Expression<String>? lastName,
    Expression<DateTime>? dateOfBirth,
    Expression<String>? gender,
    Expression<String>? phoneNumber,
    Expression<String>? emergencyContact,
    Expression<String>? bloodType,
    Expression<String>? allergies,
    Expression<String>? chronicConditions,
    Expression<String>? admissionNotes,
    Expression<DateTime>? registrationDate,
    Expression<String>? currentWard,
    Expression<String>? assignedDoctor,
    Expression<int>? lamportTimestamp,
    Expression<String>? originDeviceId,
    Expression<String>? lastModifiedDeviceId,
    Expression<DateTime>? lastModifiedAt,
    Expression<bool>? isDeleted,
    Expression<int>? parentLamport,
    Expression<String>? parentRowHash,
    Expression<String>? rowLeafHash,
    Expression<bool>? conflictPending,
    Expression<DateTime>? syncedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (patientId != null) 'patient_id': patientId,
      if (firstName != null) 'first_name': firstName,
      if (lastName != null) 'last_name': lastName,
      if (dateOfBirth != null) 'date_of_birth': dateOfBirth,
      if (gender != null) 'gender': gender,
      if (phoneNumber != null) 'phone_number': phoneNumber,
      if (emergencyContact != null) 'emergency_contact': emergencyContact,
      if (bloodType != null) 'blood_type': bloodType,
      if (allergies != null) 'allergies': allergies,
      if (chronicConditions != null) 'chronic_conditions': chronicConditions,
      if (admissionNotes != null) 'admission_notes': admissionNotes,
      if (registrationDate != null) 'registration_date': registrationDate,
      if (currentWard != null) 'current_ward': currentWard,
      if (assignedDoctor != null) 'assigned_doctor': assignedDoctor,
      if (lamportTimestamp != null) 'lamport_timestamp': lamportTimestamp,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (lastModifiedDeviceId != null)
        'last_modified_device_id': lastModifiedDeviceId,
      if (lastModifiedAt != null) 'last_modified_at': lastModifiedAt,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (parentLamport != null) 'parent_lamport': parentLamport,
      if (parentRowHash != null) 'parent_row_hash': parentRowHash,
      if (rowLeafHash != null) 'row_leaf_hash': rowLeafHash,
      if (conflictPending != null) 'conflict_pending': conflictPending,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PatientsCompanion copyWith(
      {Value<String>? patientId,
      Value<String>? firstName,
      Value<String>? lastName,
      Value<DateTime>? dateOfBirth,
      Value<String>? gender,
      Value<String?>? phoneNumber,
      Value<String?>? emergencyContact,
      Value<String?>? bloodType,
      Value<String?>? allergies,
      Value<String?>? chronicConditions,
      Value<String?>? admissionNotes,
      Value<DateTime>? registrationDate,
      Value<String?>? currentWard,
      Value<String?>? assignedDoctor,
      Value<int>? lamportTimestamp,
      Value<String>? originDeviceId,
      Value<String>? lastModifiedDeviceId,
      Value<DateTime>? lastModifiedAt,
      Value<bool>? isDeleted,
      Value<int?>? parentLamport,
      Value<String?>? parentRowHash,
      Value<String?>? rowLeafHash,
      Value<bool>? conflictPending,
      Value<DateTime?>? syncedAt,
      Value<int>? rowid}) {
    return PatientsCompanion(
      patientId: patientId ?? this.patientId,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      gender: gender ?? this.gender,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      emergencyContact: emergencyContact ?? this.emergencyContact,
      bloodType: bloodType ?? this.bloodType,
      allergies: allergies ?? this.allergies,
      chronicConditions: chronicConditions ?? this.chronicConditions,
      admissionNotes: admissionNotes ?? this.admissionNotes,
      registrationDate: registrationDate ?? this.registrationDate,
      currentWard: currentWard ?? this.currentWard,
      assignedDoctor: assignedDoctor ?? this.assignedDoctor,
      lamportTimestamp: lamportTimestamp ?? this.lamportTimestamp,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      lastModifiedDeviceId: lastModifiedDeviceId ?? this.lastModifiedDeviceId,
      lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      parentLamport: parentLamport ?? this.parentLamport,
      parentRowHash: parentRowHash ?? this.parentRowHash,
      rowLeafHash: rowLeafHash ?? this.rowLeafHash,
      conflictPending: conflictPending ?? this.conflictPending,
      syncedAt: syncedAt ?? this.syncedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (patientId.present) {
      map['patient_id'] = Variable<String>(patientId.value);
    }
    if (firstName.present) {
      map['first_name'] = Variable<String>(firstName.value);
    }
    if (lastName.present) {
      map['last_name'] = Variable<String>(lastName.value);
    }
    if (dateOfBirth.present) {
      map['date_of_birth'] = Variable<DateTime>(dateOfBirth.value);
    }
    if (gender.present) {
      map['gender'] = Variable<String>(gender.value);
    }
    if (phoneNumber.present) {
      map['phone_number'] = Variable<String>(phoneNumber.value);
    }
    if (emergencyContact.present) {
      map['emergency_contact'] = Variable<String>(emergencyContact.value);
    }
    if (bloodType.present) {
      map['blood_type'] = Variable<String>(bloodType.value);
    }
    if (allergies.present) {
      map['allergies'] = Variable<String>(allergies.value);
    }
    if (chronicConditions.present) {
      map['chronic_conditions'] = Variable<String>(chronicConditions.value);
    }
    if (admissionNotes.present) {
      map['admission_notes'] = Variable<String>(admissionNotes.value);
    }
    if (registrationDate.present) {
      map['registration_date'] = Variable<DateTime>(registrationDate.value);
    }
    if (currentWard.present) {
      map['current_ward'] = Variable<String>(currentWard.value);
    }
    if (assignedDoctor.present) {
      map['assigned_doctor'] = Variable<String>(assignedDoctor.value);
    }
    if (lamportTimestamp.present) {
      map['lamport_timestamp'] = Variable<int>(lamportTimestamp.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (lastModifiedDeviceId.present) {
      map['last_modified_device_id'] =
          Variable<String>(lastModifiedDeviceId.value);
    }
    if (lastModifiedAt.present) {
      map['last_modified_at'] = Variable<DateTime>(lastModifiedAt.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<bool>(isDeleted.value);
    }
    if (parentLamport.present) {
      map['parent_lamport'] = Variable<int>(parentLamport.value);
    }
    if (parentRowHash.present) {
      map['parent_row_hash'] = Variable<String>(parentRowHash.value);
    }
    if (rowLeafHash.present) {
      map['row_leaf_hash'] = Variable<String>(rowLeafHash.value);
    }
    if (conflictPending.present) {
      map['conflict_pending'] = Variable<bool>(conflictPending.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<DateTime>(syncedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PatientsCompanion(')
          ..write('patientId: $patientId, ')
          ..write('firstName: $firstName, ')
          ..write('lastName: $lastName, ')
          ..write('dateOfBirth: $dateOfBirth, ')
          ..write('gender: $gender, ')
          ..write('phoneNumber: $phoneNumber, ')
          ..write('emergencyContact: $emergencyContact, ')
          ..write('bloodType: $bloodType, ')
          ..write('allergies: $allergies, ')
          ..write('chronicConditions: $chronicConditions, ')
          ..write('admissionNotes: $admissionNotes, ')
          ..write('registrationDate: $registrationDate, ')
          ..write('currentWard: $currentWard, ')
          ..write('assignedDoctor: $assignedDoctor, ')
          ..write('lamportTimestamp: $lamportTimestamp, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('lastModifiedDeviceId: $lastModifiedDeviceId, ')
          ..write('lastModifiedAt: $lastModifiedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('parentLamport: $parentLamport, ')
          ..write('parentRowHash: $parentRowHash, ')
          ..write('rowLeafHash: $rowLeafHash, ')
          ..write('conflictPending: $conflictPending, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MedicalRecordsTable extends MedicalRecords
    with TableInfo<$MedicalRecordsTable, MedicalRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MedicalRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _recordIdMeta =
      const VerificationMeta('recordId');
  @override
  late final GeneratedColumn<String> recordId = GeneratedColumn<String>(
      'record_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _patientIdMeta =
      const VerificationMeta('patientId');
  @override
  late final GeneratedColumn<String> patientId = GeneratedColumn<String>(
      'patient_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES patients (patient_id)'));
  static const VerificationMeta _recordDateMeta =
      const VerificationMeta('recordDate');
  @override
  late final GeneratedColumn<DateTime> recordDate = GeneratedColumn<DateTime>(
      'record_date', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _recordTypeMeta =
      const VerificationMeta('recordType');
  @override
  late final GeneratedColumn<String> recordType = GeneratedColumn<String>(
      'record_type', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _recordDataMeta =
      const VerificationMeta('recordData');
  @override
  late final GeneratedColumn<String> recordData = GeneratedColumn<String>(
      'record_data', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _recordedByMeta =
      const VerificationMeta('recordedBy');
  @override
  late final GeneratedColumn<String> recordedBy = GeneratedColumn<String>(
      'recorded_by', aliasedName, false,
      additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 100),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _recordedByRoleMeta =
      const VerificationMeta('recordedByRole');
  @override
  late final GeneratedColumn<String> recordedByRole = GeneratedColumn<String>(
      'recorded_by_role', aliasedName, false,
      additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 50),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _severityMeta =
      const VerificationMeta('severity');
  @override
  late final GeneratedColumn<String> severity = GeneratedColumn<String>(
      'severity', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
      'status', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _lamportTimestampMeta =
      const VerificationMeta('lamportTimestamp');
  @override
  late final GeneratedColumn<int> lamportTimestamp = GeneratedColumn<int>(
      'lamport_timestamp', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _originDeviceIdMeta =
      const VerificationMeta('originDeviceId');
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
      'origin_device_id', aliasedName, false,
      additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 36),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _lastModifiedDeviceIdMeta =
      const VerificationMeta('lastModifiedDeviceId');
  @override
  late final GeneratedColumn<String> lastModifiedDeviceId =
      GeneratedColumn<String>('last_modified_device_id', aliasedName, false,
          additionalChecks: GeneratedColumn.checkTextLength(maxTextLength: 36),
          type: DriftSqlType.string,
          requiredDuringInsert: true);
  static const VerificationMeta _lastModifiedAtMeta =
      const VerificationMeta('lastModifiedAt');
  @override
  late final GeneratedColumn<DateTime> lastModifiedAt =
      GeneratedColumn<DateTime>('last_modified_at', aliasedName, false,
          type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _isDeletedMeta =
      const VerificationMeta('isDeleted');
  @override
  late final GeneratedColumn<bool> isDeleted = GeneratedColumn<bool>(
      'is_deleted', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("is_deleted" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _parentLamportMeta =
      const VerificationMeta('parentLamport');
  @override
  late final GeneratedColumn<int> parentLamport = GeneratedColumn<int>(
      'parent_lamport', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _parentRowHashMeta =
      const VerificationMeta('parentRowHash');
  @override
  late final GeneratedColumn<String> parentRowHash = GeneratedColumn<String>(
      'parent_row_hash', aliasedName, true,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 32, maxTextLength: 32),
      type: DriftSqlType.string,
      requiredDuringInsert: false);
  static const VerificationMeta _rowLeafHashMeta =
      const VerificationMeta('rowLeafHash');
  @override
  late final GeneratedColumn<String> rowLeafHash = GeneratedColumn<String>(
      'row_leaf_hash', aliasedName, true,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 32, maxTextLength: 32),
      type: DriftSqlType.string,
      requiredDuringInsert: false);
  static const VerificationMeta _conflictPendingMeta =
      const VerificationMeta('conflictPending');
  @override
  late final GeneratedColumn<bool> conflictPending = GeneratedColumn<bool>(
      'conflict_pending', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("conflict_pending" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _syncedAtMeta =
      const VerificationMeta('syncedAt');
  @override
  late final GeneratedColumn<DateTime> syncedAt = GeneratedColumn<DateTime>(
      'synced_at', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        recordId,
        patientId,
        recordDate,
        recordType,
        recordData,
        recordedBy,
        recordedByRole,
        severity,
        status,
        lamportTimestamp,
        originDeviceId,
        lastModifiedDeviceId,
        lastModifiedAt,
        isDeleted,
        parentLamport,
        parentRowHash,
        rowLeafHash,
        conflictPending,
        syncedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'medical_records';
  @override
  VerificationContext validateIntegrity(Insertable<MedicalRecord> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('record_id')) {
      context.handle(_recordIdMeta,
          recordId.isAcceptableOrUnknown(data['record_id']!, _recordIdMeta));
    } else if (isInserting) {
      context.missing(_recordIdMeta);
    }
    if (data.containsKey('patient_id')) {
      context.handle(_patientIdMeta,
          patientId.isAcceptableOrUnknown(data['patient_id']!, _patientIdMeta));
    } else if (isInserting) {
      context.missing(_patientIdMeta);
    }
    if (data.containsKey('record_date')) {
      context.handle(
          _recordDateMeta,
          recordDate.isAcceptableOrUnknown(
              data['record_date']!, _recordDateMeta));
    } else if (isInserting) {
      context.missing(_recordDateMeta);
    }
    if (data.containsKey('record_type')) {
      context.handle(
          _recordTypeMeta,
          recordType.isAcceptableOrUnknown(
              data['record_type']!, _recordTypeMeta));
    } else if (isInserting) {
      context.missing(_recordTypeMeta);
    }
    if (data.containsKey('record_data')) {
      context.handle(
          _recordDataMeta,
          recordData.isAcceptableOrUnknown(
              data['record_data']!, _recordDataMeta));
    } else if (isInserting) {
      context.missing(_recordDataMeta);
    }
    if (data.containsKey('recorded_by')) {
      context.handle(
          _recordedByMeta,
          recordedBy.isAcceptableOrUnknown(
              data['recorded_by']!, _recordedByMeta));
    } else if (isInserting) {
      context.missing(_recordedByMeta);
    }
    if (data.containsKey('recorded_by_role')) {
      context.handle(
          _recordedByRoleMeta,
          recordedByRole.isAcceptableOrUnknown(
              data['recorded_by_role']!, _recordedByRoleMeta));
    } else if (isInserting) {
      context.missing(_recordedByRoleMeta);
    }
    if (data.containsKey('severity')) {
      context.handle(_severityMeta,
          severity.isAcceptableOrUnknown(data['severity']!, _severityMeta));
    }
    if (data.containsKey('status')) {
      context.handle(_statusMeta,
          status.isAcceptableOrUnknown(data['status']!, _statusMeta));
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('lamport_timestamp')) {
      context.handle(
          _lamportTimestampMeta,
          lamportTimestamp.isAcceptableOrUnknown(
              data['lamport_timestamp']!, _lamportTimestampMeta));
    } else if (isInserting) {
      context.missing(_lamportTimestampMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
          _originDeviceIdMeta,
          originDeviceId.isAcceptableOrUnknown(
              data['origin_device_id']!, _originDeviceIdMeta));
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('last_modified_device_id')) {
      context.handle(
          _lastModifiedDeviceIdMeta,
          lastModifiedDeviceId.isAcceptableOrUnknown(
              data['last_modified_device_id']!, _lastModifiedDeviceIdMeta));
    } else if (isInserting) {
      context.missing(_lastModifiedDeviceIdMeta);
    }
    if (data.containsKey('last_modified_at')) {
      context.handle(
          _lastModifiedAtMeta,
          lastModifiedAt.isAcceptableOrUnknown(
              data['last_modified_at']!, _lastModifiedAtMeta));
    } else if (isInserting) {
      context.missing(_lastModifiedAtMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(_isDeletedMeta,
          isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta));
    }
    if (data.containsKey('parent_lamport')) {
      context.handle(
          _parentLamportMeta,
          parentLamport.isAcceptableOrUnknown(
              data['parent_lamport']!, _parentLamportMeta));
    }
    if (data.containsKey('parent_row_hash')) {
      context.handle(
          _parentRowHashMeta,
          parentRowHash.isAcceptableOrUnknown(
              data['parent_row_hash']!, _parentRowHashMeta));
    }
    if (data.containsKey('row_leaf_hash')) {
      context.handle(
          _rowLeafHashMeta,
          rowLeafHash.isAcceptableOrUnknown(
              data['row_leaf_hash']!, _rowLeafHashMeta));
    }
    if (data.containsKey('conflict_pending')) {
      context.handle(
          _conflictPendingMeta,
          conflictPending.isAcceptableOrUnknown(
              data['conflict_pending']!, _conflictPendingMeta));
    }
    if (data.containsKey('synced_at')) {
      context.handle(_syncedAtMeta,
          syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {recordId};
  @override
  MedicalRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MedicalRecord(
      recordId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}record_id'])!,
      patientId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}patient_id'])!,
      recordDate: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}record_date'])!,
      recordType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}record_type'])!,
      recordData: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}record_data'])!,
      recordedBy: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}recorded_by'])!,
      recordedByRole: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}recorded_by_role'])!,
      severity: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}severity']),
      status: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}status'])!,
      lamportTimestamp: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}lamport_timestamp'])!,
      originDeviceId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}origin_device_id'])!,
      lastModifiedDeviceId: attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}last_modified_device_id'])!,
      lastModifiedAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}last_modified_at'])!,
      isDeleted: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}is_deleted'])!,
      parentLamport: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}parent_lamport']),
      parentRowHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}parent_row_hash']),
      rowLeafHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}row_leaf_hash']),
      conflictPending: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}conflict_pending'])!,
      syncedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}synced_at']),
    );
  }

  @override
  $MedicalRecordsTable createAlias(String alias) {
    return $MedicalRecordsTable(attachedDatabase, alias);
  }
}

class MedicalRecord extends DataClass implements Insertable<MedicalRecord> {
  final String recordId;
  final String patientId;
  final DateTime recordDate;
  final String recordType;
  final String recordData;
  final String recordedBy;
  final String recordedByRole;
  final String? severity;
  final String status;
  final int lamportTimestamp;
  final String originDeviceId;
  final String lastModifiedDeviceId;
  final DateTime lastModifiedAt;
  final bool isDeleted;

  /// Lamport of the version the editor saw at edit time. NULL only
  /// for pre-existing rows migrated from schema v4.
  final int? parentLamport;

  /// 128-bit truncated SHA-256 of the row content the editor was
  /// looking at when they pressed save (32 hex chars). NULL only
  /// for pre-existing rows migrated from schema v4.
  final String? parentRowHash;

  /// Cached Merkle leaf hash — `sha128(id:lamport:isDeleted:content_hash)`.
  /// Recomputed transactionally by the DAO on every insert/update/delete.
  /// NULL means "not yet computed" (for example, a migrated schema-v4 row).
  /// `MerkleTreeBuilder` recomputes null hashes inline in memory without
  /// persisting them; non-NULL values must be exactly 32 hex chars.
  final String? rowLeafHash;

  /// Denormalised cache of `EXISTS(SELECT 1 FROM conflict_branches
  /// WHERE table='medical_records' AND row_id=record_id)`.
  final bool conflictPending;

  /// Local wall-clock when THIS device first persisted the row via an
  /// inbound sync (null = the row was created locally here, never received).
  /// Device-LOCAL and immutable after first arrival — stamped only on the
  /// sync clean-insert path, never on local create/edit or conflict merge.
  /// Excluded from every content/leaf hash (it differs per device, so
  /// hashing it would manufacture divergence). Surfaced in the UI as
  /// "synced here" so convergence latency (lastModifiedAt → syncedAt) can be
  /// read off a record by hand. Added in schema v9.
  final DateTime? syncedAt;
  const MedicalRecord(
      {required this.recordId,
      required this.patientId,
      required this.recordDate,
      required this.recordType,
      required this.recordData,
      required this.recordedBy,
      required this.recordedByRole,
      this.severity,
      required this.status,
      required this.lamportTimestamp,
      required this.originDeviceId,
      required this.lastModifiedDeviceId,
      required this.lastModifiedAt,
      required this.isDeleted,
      this.parentLamport,
      this.parentRowHash,
      this.rowLeafHash,
      required this.conflictPending,
      this.syncedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['record_id'] = Variable<String>(recordId);
    map['patient_id'] = Variable<String>(patientId);
    map['record_date'] = Variable<DateTime>(recordDate);
    map['record_type'] = Variable<String>(recordType);
    map['record_data'] = Variable<String>(recordData);
    map['recorded_by'] = Variable<String>(recordedBy);
    map['recorded_by_role'] = Variable<String>(recordedByRole);
    if (!nullToAbsent || severity != null) {
      map['severity'] = Variable<String>(severity);
    }
    map['status'] = Variable<String>(status);
    map['lamport_timestamp'] = Variable<int>(lamportTimestamp);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['last_modified_device_id'] = Variable<String>(lastModifiedDeviceId);
    map['last_modified_at'] = Variable<DateTime>(lastModifiedAt);
    map['is_deleted'] = Variable<bool>(isDeleted);
    if (!nullToAbsent || parentLamport != null) {
      map['parent_lamport'] = Variable<int>(parentLamport);
    }
    if (!nullToAbsent || parentRowHash != null) {
      map['parent_row_hash'] = Variable<String>(parentRowHash);
    }
    if (!nullToAbsent || rowLeafHash != null) {
      map['row_leaf_hash'] = Variable<String>(rowLeafHash);
    }
    map['conflict_pending'] = Variable<bool>(conflictPending);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<DateTime>(syncedAt);
    }
    return map;
  }

  MedicalRecordsCompanion toCompanion(bool nullToAbsent) {
    return MedicalRecordsCompanion(
      recordId: Value(recordId),
      patientId: Value(patientId),
      recordDate: Value(recordDate),
      recordType: Value(recordType),
      recordData: Value(recordData),
      recordedBy: Value(recordedBy),
      recordedByRole: Value(recordedByRole),
      severity: severity == null && nullToAbsent
          ? const Value.absent()
          : Value(severity),
      status: Value(status),
      lamportTimestamp: Value(lamportTimestamp),
      originDeviceId: Value(originDeviceId),
      lastModifiedDeviceId: Value(lastModifiedDeviceId),
      lastModifiedAt: Value(lastModifiedAt),
      isDeleted: Value(isDeleted),
      parentLamport: parentLamport == null && nullToAbsent
          ? const Value.absent()
          : Value(parentLamport),
      parentRowHash: parentRowHash == null && nullToAbsent
          ? const Value.absent()
          : Value(parentRowHash),
      rowLeafHash: rowLeafHash == null && nullToAbsent
          ? const Value.absent()
          : Value(rowLeafHash),
      conflictPending: Value(conflictPending),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
    );
  }

  factory MedicalRecord.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MedicalRecord(
      recordId: serializer.fromJson<String>(json['recordId']),
      patientId: serializer.fromJson<String>(json['patientId']),
      recordDate: serializer.fromJson<DateTime>(json['recordDate']),
      recordType: serializer.fromJson<String>(json['recordType']),
      recordData: serializer.fromJson<String>(json['recordData']),
      recordedBy: serializer.fromJson<String>(json['recordedBy']),
      recordedByRole: serializer.fromJson<String>(json['recordedByRole']),
      severity: serializer.fromJson<String?>(json['severity']),
      status: serializer.fromJson<String>(json['status']),
      lamportTimestamp: serializer.fromJson<int>(json['lamportTimestamp']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      lastModifiedDeviceId:
          serializer.fromJson<String>(json['lastModifiedDeviceId']),
      lastModifiedAt: serializer.fromJson<DateTime>(json['lastModifiedAt']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
      parentLamport: serializer.fromJson<int?>(json['parentLamport']),
      parentRowHash: serializer.fromJson<String?>(json['parentRowHash']),
      rowLeafHash: serializer.fromJson<String?>(json['rowLeafHash']),
      conflictPending: serializer.fromJson<bool>(json['conflictPending']),
      syncedAt: serializer.fromJson<DateTime?>(json['syncedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'recordId': serializer.toJson<String>(recordId),
      'patientId': serializer.toJson<String>(patientId),
      'recordDate': serializer.toJson<DateTime>(recordDate),
      'recordType': serializer.toJson<String>(recordType),
      'recordData': serializer.toJson<String>(recordData),
      'recordedBy': serializer.toJson<String>(recordedBy),
      'recordedByRole': serializer.toJson<String>(recordedByRole),
      'severity': serializer.toJson<String?>(severity),
      'status': serializer.toJson<String>(status),
      'lamportTimestamp': serializer.toJson<int>(lamportTimestamp),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'lastModifiedDeviceId': serializer.toJson<String>(lastModifiedDeviceId),
      'lastModifiedAt': serializer.toJson<DateTime>(lastModifiedAt),
      'isDeleted': serializer.toJson<bool>(isDeleted),
      'parentLamport': serializer.toJson<int?>(parentLamport),
      'parentRowHash': serializer.toJson<String?>(parentRowHash),
      'rowLeafHash': serializer.toJson<String?>(rowLeafHash),
      'conflictPending': serializer.toJson<bool>(conflictPending),
      'syncedAt': serializer.toJson<DateTime?>(syncedAt),
    };
  }

  MedicalRecord copyWith(
          {String? recordId,
          String? patientId,
          DateTime? recordDate,
          String? recordType,
          String? recordData,
          String? recordedBy,
          String? recordedByRole,
          Value<String?> severity = const Value.absent(),
          String? status,
          int? lamportTimestamp,
          String? originDeviceId,
          String? lastModifiedDeviceId,
          DateTime? lastModifiedAt,
          bool? isDeleted,
          Value<int?> parentLamport = const Value.absent(),
          Value<String?> parentRowHash = const Value.absent(),
          Value<String?> rowLeafHash = const Value.absent(),
          bool? conflictPending,
          Value<DateTime?> syncedAt = const Value.absent()}) =>
      MedicalRecord(
        recordId: recordId ?? this.recordId,
        patientId: patientId ?? this.patientId,
        recordDate: recordDate ?? this.recordDate,
        recordType: recordType ?? this.recordType,
        recordData: recordData ?? this.recordData,
        recordedBy: recordedBy ?? this.recordedBy,
        recordedByRole: recordedByRole ?? this.recordedByRole,
        severity: severity.present ? severity.value : this.severity,
        status: status ?? this.status,
        lamportTimestamp: lamportTimestamp ?? this.lamportTimestamp,
        originDeviceId: originDeviceId ?? this.originDeviceId,
        lastModifiedDeviceId: lastModifiedDeviceId ?? this.lastModifiedDeviceId,
        lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
        isDeleted: isDeleted ?? this.isDeleted,
        parentLamport:
            parentLamport.present ? parentLamport.value : this.parentLamport,
        parentRowHash:
            parentRowHash.present ? parentRowHash.value : this.parentRowHash,
        rowLeafHash: rowLeafHash.present ? rowLeafHash.value : this.rowLeafHash,
        conflictPending: conflictPending ?? this.conflictPending,
        syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
      );
  MedicalRecord copyWithCompanion(MedicalRecordsCompanion data) {
    return MedicalRecord(
      recordId: data.recordId.present ? data.recordId.value : this.recordId,
      patientId: data.patientId.present ? data.patientId.value : this.patientId,
      recordDate:
          data.recordDate.present ? data.recordDate.value : this.recordDate,
      recordType:
          data.recordType.present ? data.recordType.value : this.recordType,
      recordData:
          data.recordData.present ? data.recordData.value : this.recordData,
      recordedBy:
          data.recordedBy.present ? data.recordedBy.value : this.recordedBy,
      recordedByRole: data.recordedByRole.present
          ? data.recordedByRole.value
          : this.recordedByRole,
      severity: data.severity.present ? data.severity.value : this.severity,
      status: data.status.present ? data.status.value : this.status,
      lamportTimestamp: data.lamportTimestamp.present
          ? data.lamportTimestamp.value
          : this.lamportTimestamp,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      lastModifiedDeviceId: data.lastModifiedDeviceId.present
          ? data.lastModifiedDeviceId.value
          : this.lastModifiedDeviceId,
      lastModifiedAt: data.lastModifiedAt.present
          ? data.lastModifiedAt.value
          : this.lastModifiedAt,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      parentLamport: data.parentLamport.present
          ? data.parentLamport.value
          : this.parentLamport,
      parentRowHash: data.parentRowHash.present
          ? data.parentRowHash.value
          : this.parentRowHash,
      rowLeafHash:
          data.rowLeafHash.present ? data.rowLeafHash.value : this.rowLeafHash,
      conflictPending: data.conflictPending.present
          ? data.conflictPending.value
          : this.conflictPending,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MedicalRecord(')
          ..write('recordId: $recordId, ')
          ..write('patientId: $patientId, ')
          ..write('recordDate: $recordDate, ')
          ..write('recordType: $recordType, ')
          ..write('recordData: $recordData, ')
          ..write('recordedBy: $recordedBy, ')
          ..write('recordedByRole: $recordedByRole, ')
          ..write('severity: $severity, ')
          ..write('status: $status, ')
          ..write('lamportTimestamp: $lamportTimestamp, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('lastModifiedDeviceId: $lastModifiedDeviceId, ')
          ..write('lastModifiedAt: $lastModifiedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('parentLamport: $parentLamport, ')
          ..write('parentRowHash: $parentRowHash, ')
          ..write('rowLeafHash: $rowLeafHash, ')
          ..write('conflictPending: $conflictPending, ')
          ..write('syncedAt: $syncedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      recordId,
      patientId,
      recordDate,
      recordType,
      recordData,
      recordedBy,
      recordedByRole,
      severity,
      status,
      lamportTimestamp,
      originDeviceId,
      lastModifiedDeviceId,
      lastModifiedAt,
      isDeleted,
      parentLamport,
      parentRowHash,
      rowLeafHash,
      conflictPending,
      syncedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MedicalRecord &&
          other.recordId == this.recordId &&
          other.patientId == this.patientId &&
          other.recordDate == this.recordDate &&
          other.recordType == this.recordType &&
          other.recordData == this.recordData &&
          other.recordedBy == this.recordedBy &&
          other.recordedByRole == this.recordedByRole &&
          other.severity == this.severity &&
          other.status == this.status &&
          other.lamportTimestamp == this.lamportTimestamp &&
          other.originDeviceId == this.originDeviceId &&
          other.lastModifiedDeviceId == this.lastModifiedDeviceId &&
          other.lastModifiedAt == this.lastModifiedAt &&
          other.isDeleted == this.isDeleted &&
          other.parentLamport == this.parentLamport &&
          other.parentRowHash == this.parentRowHash &&
          other.rowLeafHash == this.rowLeafHash &&
          other.conflictPending == this.conflictPending &&
          other.syncedAt == this.syncedAt);
}

class MedicalRecordsCompanion extends UpdateCompanion<MedicalRecord> {
  final Value<String> recordId;
  final Value<String> patientId;
  final Value<DateTime> recordDate;
  final Value<String> recordType;
  final Value<String> recordData;
  final Value<String> recordedBy;
  final Value<String> recordedByRole;
  final Value<String?> severity;
  final Value<String> status;
  final Value<int> lamportTimestamp;
  final Value<String> originDeviceId;
  final Value<String> lastModifiedDeviceId;
  final Value<DateTime> lastModifiedAt;
  final Value<bool> isDeleted;
  final Value<int?> parentLamport;
  final Value<String?> parentRowHash;
  final Value<String?> rowLeafHash;
  final Value<bool> conflictPending;
  final Value<DateTime?> syncedAt;
  final Value<int> rowid;
  const MedicalRecordsCompanion({
    this.recordId = const Value.absent(),
    this.patientId = const Value.absent(),
    this.recordDate = const Value.absent(),
    this.recordType = const Value.absent(),
    this.recordData = const Value.absent(),
    this.recordedBy = const Value.absent(),
    this.recordedByRole = const Value.absent(),
    this.severity = const Value.absent(),
    this.status = const Value.absent(),
    this.lamportTimestamp = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.lastModifiedDeviceId = const Value.absent(),
    this.lastModifiedAt = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.parentLamport = const Value.absent(),
    this.parentRowHash = const Value.absent(),
    this.rowLeafHash = const Value.absent(),
    this.conflictPending = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MedicalRecordsCompanion.insert({
    required String recordId,
    required String patientId,
    required DateTime recordDate,
    required String recordType,
    required String recordData,
    required String recordedBy,
    required String recordedByRole,
    this.severity = const Value.absent(),
    required String status,
    required int lamportTimestamp,
    required String originDeviceId,
    required String lastModifiedDeviceId,
    required DateTime lastModifiedAt,
    this.isDeleted = const Value.absent(),
    this.parentLamport = const Value.absent(),
    this.parentRowHash = const Value.absent(),
    this.rowLeafHash = const Value.absent(),
    this.conflictPending = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : recordId = Value(recordId),
        patientId = Value(patientId),
        recordDate = Value(recordDate),
        recordType = Value(recordType),
        recordData = Value(recordData),
        recordedBy = Value(recordedBy),
        recordedByRole = Value(recordedByRole),
        status = Value(status),
        lamportTimestamp = Value(lamportTimestamp),
        originDeviceId = Value(originDeviceId),
        lastModifiedDeviceId = Value(lastModifiedDeviceId),
        lastModifiedAt = Value(lastModifiedAt);
  static Insertable<MedicalRecord> custom({
    Expression<String>? recordId,
    Expression<String>? patientId,
    Expression<DateTime>? recordDate,
    Expression<String>? recordType,
    Expression<String>? recordData,
    Expression<String>? recordedBy,
    Expression<String>? recordedByRole,
    Expression<String>? severity,
    Expression<String>? status,
    Expression<int>? lamportTimestamp,
    Expression<String>? originDeviceId,
    Expression<String>? lastModifiedDeviceId,
    Expression<DateTime>? lastModifiedAt,
    Expression<bool>? isDeleted,
    Expression<int>? parentLamport,
    Expression<String>? parentRowHash,
    Expression<String>? rowLeafHash,
    Expression<bool>? conflictPending,
    Expression<DateTime>? syncedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (recordId != null) 'record_id': recordId,
      if (patientId != null) 'patient_id': patientId,
      if (recordDate != null) 'record_date': recordDate,
      if (recordType != null) 'record_type': recordType,
      if (recordData != null) 'record_data': recordData,
      if (recordedBy != null) 'recorded_by': recordedBy,
      if (recordedByRole != null) 'recorded_by_role': recordedByRole,
      if (severity != null) 'severity': severity,
      if (status != null) 'status': status,
      if (lamportTimestamp != null) 'lamport_timestamp': lamportTimestamp,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (lastModifiedDeviceId != null)
        'last_modified_device_id': lastModifiedDeviceId,
      if (lastModifiedAt != null) 'last_modified_at': lastModifiedAt,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (parentLamport != null) 'parent_lamport': parentLamport,
      if (parentRowHash != null) 'parent_row_hash': parentRowHash,
      if (rowLeafHash != null) 'row_leaf_hash': rowLeafHash,
      if (conflictPending != null) 'conflict_pending': conflictPending,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MedicalRecordsCompanion copyWith(
      {Value<String>? recordId,
      Value<String>? patientId,
      Value<DateTime>? recordDate,
      Value<String>? recordType,
      Value<String>? recordData,
      Value<String>? recordedBy,
      Value<String>? recordedByRole,
      Value<String?>? severity,
      Value<String>? status,
      Value<int>? lamportTimestamp,
      Value<String>? originDeviceId,
      Value<String>? lastModifiedDeviceId,
      Value<DateTime>? lastModifiedAt,
      Value<bool>? isDeleted,
      Value<int?>? parentLamport,
      Value<String?>? parentRowHash,
      Value<String?>? rowLeafHash,
      Value<bool>? conflictPending,
      Value<DateTime?>? syncedAt,
      Value<int>? rowid}) {
    return MedicalRecordsCompanion(
      recordId: recordId ?? this.recordId,
      patientId: patientId ?? this.patientId,
      recordDate: recordDate ?? this.recordDate,
      recordType: recordType ?? this.recordType,
      recordData: recordData ?? this.recordData,
      recordedBy: recordedBy ?? this.recordedBy,
      recordedByRole: recordedByRole ?? this.recordedByRole,
      severity: severity ?? this.severity,
      status: status ?? this.status,
      lamportTimestamp: lamportTimestamp ?? this.lamportTimestamp,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      lastModifiedDeviceId: lastModifiedDeviceId ?? this.lastModifiedDeviceId,
      lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      parentLamport: parentLamport ?? this.parentLamport,
      parentRowHash: parentRowHash ?? this.parentRowHash,
      rowLeafHash: rowLeafHash ?? this.rowLeafHash,
      conflictPending: conflictPending ?? this.conflictPending,
      syncedAt: syncedAt ?? this.syncedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (recordId.present) {
      map['record_id'] = Variable<String>(recordId.value);
    }
    if (patientId.present) {
      map['patient_id'] = Variable<String>(patientId.value);
    }
    if (recordDate.present) {
      map['record_date'] = Variable<DateTime>(recordDate.value);
    }
    if (recordType.present) {
      map['record_type'] = Variable<String>(recordType.value);
    }
    if (recordData.present) {
      map['record_data'] = Variable<String>(recordData.value);
    }
    if (recordedBy.present) {
      map['recorded_by'] = Variable<String>(recordedBy.value);
    }
    if (recordedByRole.present) {
      map['recorded_by_role'] = Variable<String>(recordedByRole.value);
    }
    if (severity.present) {
      map['severity'] = Variable<String>(severity.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (lamportTimestamp.present) {
      map['lamport_timestamp'] = Variable<int>(lamportTimestamp.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (lastModifiedDeviceId.present) {
      map['last_modified_device_id'] =
          Variable<String>(lastModifiedDeviceId.value);
    }
    if (lastModifiedAt.present) {
      map['last_modified_at'] = Variable<DateTime>(lastModifiedAt.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<bool>(isDeleted.value);
    }
    if (parentLamport.present) {
      map['parent_lamport'] = Variable<int>(parentLamport.value);
    }
    if (parentRowHash.present) {
      map['parent_row_hash'] = Variable<String>(parentRowHash.value);
    }
    if (rowLeafHash.present) {
      map['row_leaf_hash'] = Variable<String>(rowLeafHash.value);
    }
    if (conflictPending.present) {
      map['conflict_pending'] = Variable<bool>(conflictPending.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<DateTime>(syncedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MedicalRecordsCompanion(')
          ..write('recordId: $recordId, ')
          ..write('patientId: $patientId, ')
          ..write('recordDate: $recordDate, ')
          ..write('recordType: $recordType, ')
          ..write('recordData: $recordData, ')
          ..write('recordedBy: $recordedBy, ')
          ..write('recordedByRole: $recordedByRole, ')
          ..write('severity: $severity, ')
          ..write('status: $status, ')
          ..write('lamportTimestamp: $lamportTimestamp, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('lastModifiedDeviceId: $lastModifiedDeviceId, ')
          ..write('lastModifiedAt: $lastModifiedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('parentLamport: $parentLamport, ')
          ..write('parentRowHash: $parentRowHash, ')
          ..write('rowLeafHash: $rowLeafHash, ')
          ..write('conflictPending: $conflictPending, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $VitalSignsTable extends VitalSigns
    with TableInfo<$VitalSignsTable, VitalSign> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $VitalSignsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _vitalIdMeta =
      const VerificationMeta('vitalId');
  @override
  late final GeneratedColumn<String> vitalId = GeneratedColumn<String>(
      'vital_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _patientIdMeta =
      const VerificationMeta('patientId');
  @override
  late final GeneratedColumn<String> patientId = GeneratedColumn<String>(
      'patient_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES patients (patient_id)'));
  static const VerificationMeta _measurementTimeMeta =
      const VerificationMeta('measurementTime');
  @override
  late final GeneratedColumn<DateTime> measurementTime =
      GeneratedColumn<DateTime>('measurement_time', aliasedName, false,
          type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _temperatureMeta =
      const VerificationMeta('temperature');
  @override
  late final GeneratedColumn<double> temperature = GeneratedColumn<double>(
      'temperature', aliasedName, true,
      type: DriftSqlType.double, requiredDuringInsert: false);
  static const VerificationMeta _heartRateMeta =
      const VerificationMeta('heartRate');
  @override
  late final GeneratedColumn<int> heartRate = GeneratedColumn<int>(
      'heart_rate', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _systolicBpMeta =
      const VerificationMeta('systolicBp');
  @override
  late final GeneratedColumn<int> systolicBp = GeneratedColumn<int>(
      'systolic_bp', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _diastolicBpMeta =
      const VerificationMeta('diastolicBp');
  @override
  late final GeneratedColumn<int> diastolicBp = GeneratedColumn<int>(
      'diastolic_bp', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _respiratoryRateMeta =
      const VerificationMeta('respiratoryRate');
  @override
  late final GeneratedColumn<int> respiratoryRate = GeneratedColumn<int>(
      'respiratory_rate', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _oxygenSaturationMeta =
      const VerificationMeta('oxygenSaturation');
  @override
  late final GeneratedColumn<int> oxygenSaturation = GeneratedColumn<int>(
      'oxygen_saturation', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _measuredByMeta =
      const VerificationMeta('measuredBy');
  @override
  late final GeneratedColumn<String> measuredBy = GeneratedColumn<String>(
      'measured_by', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
      'notes', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _lamportTimestampMeta =
      const VerificationMeta('lamportTimestamp');
  @override
  late final GeneratedColumn<int> lamportTimestamp = GeneratedColumn<int>(
      'lamport_timestamp', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _originDeviceIdMeta =
      const VerificationMeta('originDeviceId');
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
      'origin_device_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _lastModifiedDeviceIdMeta =
      const VerificationMeta('lastModifiedDeviceId');
  @override
  late final GeneratedColumn<String> lastModifiedDeviceId =
      GeneratedColumn<String>('last_modified_device_id', aliasedName, false,
          type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _lastModifiedAtMeta =
      const VerificationMeta('lastModifiedAt');
  @override
  late final GeneratedColumn<DateTime> lastModifiedAt =
      GeneratedColumn<DateTime>('last_modified_at', aliasedName, false,
          type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _isDeletedMeta =
      const VerificationMeta('isDeleted');
  @override
  late final GeneratedColumn<bool> isDeleted = GeneratedColumn<bool>(
      'is_deleted', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("is_deleted" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _rowLeafHashMeta =
      const VerificationMeta('rowLeafHash');
  @override
  late final GeneratedColumn<String> rowLeafHash = GeneratedColumn<String>(
      'row_leaf_hash', aliasedName, true,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 32, maxTextLength: 32),
      type: DriftSqlType.string,
      requiredDuringInsert: false);
  static const VerificationMeta _correctsVitalIdMeta =
      const VerificationMeta('correctsVitalId');
  @override
  late final GeneratedColumn<String> correctsVitalId = GeneratedColumn<String>(
      'corrects_vital_id', aliasedName, true,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES vital_signs (vital_id)'));
  static const VerificationMeta _syncedAtMeta =
      const VerificationMeta('syncedAt');
  @override
  late final GeneratedColumn<DateTime> syncedAt = GeneratedColumn<DateTime>(
      'synced_at', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        vitalId,
        patientId,
        measurementTime,
        temperature,
        heartRate,
        systolicBp,
        diastolicBp,
        respiratoryRate,
        oxygenSaturation,
        measuredBy,
        notes,
        lamportTimestamp,
        originDeviceId,
        lastModifiedDeviceId,
        lastModifiedAt,
        isDeleted,
        rowLeafHash,
        correctsVitalId,
        syncedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'vital_signs';
  @override
  VerificationContext validateIntegrity(Insertable<VitalSign> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('vital_id')) {
      context.handle(_vitalIdMeta,
          vitalId.isAcceptableOrUnknown(data['vital_id']!, _vitalIdMeta));
    } else if (isInserting) {
      context.missing(_vitalIdMeta);
    }
    if (data.containsKey('patient_id')) {
      context.handle(_patientIdMeta,
          patientId.isAcceptableOrUnknown(data['patient_id']!, _patientIdMeta));
    } else if (isInserting) {
      context.missing(_patientIdMeta);
    }
    if (data.containsKey('measurement_time')) {
      context.handle(
          _measurementTimeMeta,
          measurementTime.isAcceptableOrUnknown(
              data['measurement_time']!, _measurementTimeMeta));
    } else if (isInserting) {
      context.missing(_measurementTimeMeta);
    }
    if (data.containsKey('temperature')) {
      context.handle(
          _temperatureMeta,
          temperature.isAcceptableOrUnknown(
              data['temperature']!, _temperatureMeta));
    }
    if (data.containsKey('heart_rate')) {
      context.handle(_heartRateMeta,
          heartRate.isAcceptableOrUnknown(data['heart_rate']!, _heartRateMeta));
    }
    if (data.containsKey('systolic_bp')) {
      context.handle(
          _systolicBpMeta,
          systolicBp.isAcceptableOrUnknown(
              data['systolic_bp']!, _systolicBpMeta));
    }
    if (data.containsKey('diastolic_bp')) {
      context.handle(
          _diastolicBpMeta,
          diastolicBp.isAcceptableOrUnknown(
              data['diastolic_bp']!, _diastolicBpMeta));
    }
    if (data.containsKey('respiratory_rate')) {
      context.handle(
          _respiratoryRateMeta,
          respiratoryRate.isAcceptableOrUnknown(
              data['respiratory_rate']!, _respiratoryRateMeta));
    }
    if (data.containsKey('oxygen_saturation')) {
      context.handle(
          _oxygenSaturationMeta,
          oxygenSaturation.isAcceptableOrUnknown(
              data['oxygen_saturation']!, _oxygenSaturationMeta));
    }
    if (data.containsKey('measured_by')) {
      context.handle(
          _measuredByMeta,
          measuredBy.isAcceptableOrUnknown(
              data['measured_by']!, _measuredByMeta));
    } else if (isInserting) {
      context.missing(_measuredByMeta);
    }
    if (data.containsKey('notes')) {
      context.handle(
          _notesMeta, notes.isAcceptableOrUnknown(data['notes']!, _notesMeta));
    }
    if (data.containsKey('lamport_timestamp')) {
      context.handle(
          _lamportTimestampMeta,
          lamportTimestamp.isAcceptableOrUnknown(
              data['lamport_timestamp']!, _lamportTimestampMeta));
    } else if (isInserting) {
      context.missing(_lamportTimestampMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
          _originDeviceIdMeta,
          originDeviceId.isAcceptableOrUnknown(
              data['origin_device_id']!, _originDeviceIdMeta));
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('last_modified_device_id')) {
      context.handle(
          _lastModifiedDeviceIdMeta,
          lastModifiedDeviceId.isAcceptableOrUnknown(
              data['last_modified_device_id']!, _lastModifiedDeviceIdMeta));
    } else if (isInserting) {
      context.missing(_lastModifiedDeviceIdMeta);
    }
    if (data.containsKey('last_modified_at')) {
      context.handle(
          _lastModifiedAtMeta,
          lastModifiedAt.isAcceptableOrUnknown(
              data['last_modified_at']!, _lastModifiedAtMeta));
    } else if (isInserting) {
      context.missing(_lastModifiedAtMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(_isDeletedMeta,
          isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta));
    }
    if (data.containsKey('row_leaf_hash')) {
      context.handle(
          _rowLeafHashMeta,
          rowLeafHash.isAcceptableOrUnknown(
              data['row_leaf_hash']!, _rowLeafHashMeta));
    }
    if (data.containsKey('corrects_vital_id')) {
      context.handle(
          _correctsVitalIdMeta,
          correctsVitalId.isAcceptableOrUnknown(
              data['corrects_vital_id']!, _correctsVitalIdMeta));
    }
    if (data.containsKey('synced_at')) {
      context.handle(_syncedAtMeta,
          syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {vitalId};
  @override
  VitalSign map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VitalSign(
      vitalId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}vital_id'])!,
      patientId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}patient_id'])!,
      measurementTime: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}measurement_time'])!,
      temperature: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}temperature']),
      heartRate: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}heart_rate']),
      systolicBp: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}systolic_bp']),
      diastolicBp: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}diastolic_bp']),
      respiratoryRate: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}respiratory_rate']),
      oxygenSaturation: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}oxygen_saturation']),
      measuredBy: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}measured_by'])!,
      notes: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}notes']),
      lamportTimestamp: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}lamport_timestamp'])!,
      originDeviceId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}origin_device_id'])!,
      lastModifiedDeviceId: attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}last_modified_device_id'])!,
      lastModifiedAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}last_modified_at'])!,
      isDeleted: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}is_deleted'])!,
      rowLeafHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}row_leaf_hash']),
      correctsVitalId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}corrects_vital_id']),
      syncedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}synced_at']),
    );
  }

  @override
  $VitalSignsTable createAlias(String alias) {
    return $VitalSignsTable(attachedDatabase, alias);
  }
}

class VitalSign extends DataClass implements Insertable<VitalSign> {
  final String vitalId;
  final String patientId;
  final DateTime measurementTime;
  final double? temperature;
  final int? heartRate;
  final int? systolicBp;
  final int? diastolicBp;
  final int? respiratoryRate;
  final int? oxygenSaturation;
  final String measuredBy;
  final String? notes;
  final int lamportTimestamp;
  final String originDeviceId;
  final String lastModifiedDeviceId;
  final DateTime lastModifiedAt;
  final bool isDeleted;

  /// Cached Merkle leaf hash — `sha128(id:lamport:isDeleted:content_hash)`.
  /// Recomputed transactionally by the DAO on every insert. NULL means
  /// "not yet computed" (for example, a migrated schema-v5 row).
  /// `MerkleTreeBuilder` recomputes null hashes inline in memory without
  /// persisting them; non-NULL values must be exactly 32 hex chars.
  final String? rowLeafHash;

  /// G-Set correction reference. NULL for original measurements; set
  /// to an existing `vital_id` when this row supersedes that earlier
  /// (presumed-erroneous) measurement. Self-referential FK. G-Set write
  /// rejection (incoming write on existing
  /// vitalId) is enforced by the DAO insert path; this column is data
  /// infrastructure only.
  final String? correctsVitalId;

  /// Local wall-clock when THIS device first persisted the row via an
  /// inbound sync (null = the row was created locally here, never received).
  /// Device-LOCAL and immutable after first arrival — stamped only on the
  /// sync G-Set insert path, never on local create. Excluded from every
  /// content/leaf hash (it differs per device, so hashing it would
  /// manufacture divergence). Surfaced in the UI as "synced here" so
  /// convergence latency (lastModifiedAt → syncedAt) can be read off a
  /// record by hand. Added in schema v9.
  final DateTime? syncedAt;
  const VitalSign(
      {required this.vitalId,
      required this.patientId,
      required this.measurementTime,
      this.temperature,
      this.heartRate,
      this.systolicBp,
      this.diastolicBp,
      this.respiratoryRate,
      this.oxygenSaturation,
      required this.measuredBy,
      this.notes,
      required this.lamportTimestamp,
      required this.originDeviceId,
      required this.lastModifiedDeviceId,
      required this.lastModifiedAt,
      required this.isDeleted,
      this.rowLeafHash,
      this.correctsVitalId,
      this.syncedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['vital_id'] = Variable<String>(vitalId);
    map['patient_id'] = Variable<String>(patientId);
    map['measurement_time'] = Variable<DateTime>(measurementTime);
    if (!nullToAbsent || temperature != null) {
      map['temperature'] = Variable<double>(temperature);
    }
    if (!nullToAbsent || heartRate != null) {
      map['heart_rate'] = Variable<int>(heartRate);
    }
    if (!nullToAbsent || systolicBp != null) {
      map['systolic_bp'] = Variable<int>(systolicBp);
    }
    if (!nullToAbsent || diastolicBp != null) {
      map['diastolic_bp'] = Variable<int>(diastolicBp);
    }
    if (!nullToAbsent || respiratoryRate != null) {
      map['respiratory_rate'] = Variable<int>(respiratoryRate);
    }
    if (!nullToAbsent || oxygenSaturation != null) {
      map['oxygen_saturation'] = Variable<int>(oxygenSaturation);
    }
    map['measured_by'] = Variable<String>(measuredBy);
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['lamport_timestamp'] = Variable<int>(lamportTimestamp);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['last_modified_device_id'] = Variable<String>(lastModifiedDeviceId);
    map['last_modified_at'] = Variable<DateTime>(lastModifiedAt);
    map['is_deleted'] = Variable<bool>(isDeleted);
    if (!nullToAbsent || rowLeafHash != null) {
      map['row_leaf_hash'] = Variable<String>(rowLeafHash);
    }
    if (!nullToAbsent || correctsVitalId != null) {
      map['corrects_vital_id'] = Variable<String>(correctsVitalId);
    }
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<DateTime>(syncedAt);
    }
    return map;
  }

  VitalSignsCompanion toCompanion(bool nullToAbsent) {
    return VitalSignsCompanion(
      vitalId: Value(vitalId),
      patientId: Value(patientId),
      measurementTime: Value(measurementTime),
      temperature: temperature == null && nullToAbsent
          ? const Value.absent()
          : Value(temperature),
      heartRate: heartRate == null && nullToAbsent
          ? const Value.absent()
          : Value(heartRate),
      systolicBp: systolicBp == null && nullToAbsent
          ? const Value.absent()
          : Value(systolicBp),
      diastolicBp: diastolicBp == null && nullToAbsent
          ? const Value.absent()
          : Value(diastolicBp),
      respiratoryRate: respiratoryRate == null && nullToAbsent
          ? const Value.absent()
          : Value(respiratoryRate),
      oxygenSaturation: oxygenSaturation == null && nullToAbsent
          ? const Value.absent()
          : Value(oxygenSaturation),
      measuredBy: Value(measuredBy),
      notes:
          notes == null && nullToAbsent ? const Value.absent() : Value(notes),
      lamportTimestamp: Value(lamportTimestamp),
      originDeviceId: Value(originDeviceId),
      lastModifiedDeviceId: Value(lastModifiedDeviceId),
      lastModifiedAt: Value(lastModifiedAt),
      isDeleted: Value(isDeleted),
      rowLeafHash: rowLeafHash == null && nullToAbsent
          ? const Value.absent()
          : Value(rowLeafHash),
      correctsVitalId: correctsVitalId == null && nullToAbsent
          ? const Value.absent()
          : Value(correctsVitalId),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
    );
  }

  factory VitalSign.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VitalSign(
      vitalId: serializer.fromJson<String>(json['vitalId']),
      patientId: serializer.fromJson<String>(json['patientId']),
      measurementTime: serializer.fromJson<DateTime>(json['measurementTime']),
      temperature: serializer.fromJson<double?>(json['temperature']),
      heartRate: serializer.fromJson<int?>(json['heartRate']),
      systolicBp: serializer.fromJson<int?>(json['systolicBp']),
      diastolicBp: serializer.fromJson<int?>(json['diastolicBp']),
      respiratoryRate: serializer.fromJson<int?>(json['respiratoryRate']),
      oxygenSaturation: serializer.fromJson<int?>(json['oxygenSaturation']),
      measuredBy: serializer.fromJson<String>(json['measuredBy']),
      notes: serializer.fromJson<String?>(json['notes']),
      lamportTimestamp: serializer.fromJson<int>(json['lamportTimestamp']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      lastModifiedDeviceId:
          serializer.fromJson<String>(json['lastModifiedDeviceId']),
      lastModifiedAt: serializer.fromJson<DateTime>(json['lastModifiedAt']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
      rowLeafHash: serializer.fromJson<String?>(json['rowLeafHash']),
      correctsVitalId: serializer.fromJson<String?>(json['correctsVitalId']),
      syncedAt: serializer.fromJson<DateTime?>(json['syncedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'vitalId': serializer.toJson<String>(vitalId),
      'patientId': serializer.toJson<String>(patientId),
      'measurementTime': serializer.toJson<DateTime>(measurementTime),
      'temperature': serializer.toJson<double?>(temperature),
      'heartRate': serializer.toJson<int?>(heartRate),
      'systolicBp': serializer.toJson<int?>(systolicBp),
      'diastolicBp': serializer.toJson<int?>(diastolicBp),
      'respiratoryRate': serializer.toJson<int?>(respiratoryRate),
      'oxygenSaturation': serializer.toJson<int?>(oxygenSaturation),
      'measuredBy': serializer.toJson<String>(measuredBy),
      'notes': serializer.toJson<String?>(notes),
      'lamportTimestamp': serializer.toJson<int>(lamportTimestamp),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'lastModifiedDeviceId': serializer.toJson<String>(lastModifiedDeviceId),
      'lastModifiedAt': serializer.toJson<DateTime>(lastModifiedAt),
      'isDeleted': serializer.toJson<bool>(isDeleted),
      'rowLeafHash': serializer.toJson<String?>(rowLeafHash),
      'correctsVitalId': serializer.toJson<String?>(correctsVitalId),
      'syncedAt': serializer.toJson<DateTime?>(syncedAt),
    };
  }

  VitalSign copyWith(
          {String? vitalId,
          String? patientId,
          DateTime? measurementTime,
          Value<double?> temperature = const Value.absent(),
          Value<int?> heartRate = const Value.absent(),
          Value<int?> systolicBp = const Value.absent(),
          Value<int?> diastolicBp = const Value.absent(),
          Value<int?> respiratoryRate = const Value.absent(),
          Value<int?> oxygenSaturation = const Value.absent(),
          String? measuredBy,
          Value<String?> notes = const Value.absent(),
          int? lamportTimestamp,
          String? originDeviceId,
          String? lastModifiedDeviceId,
          DateTime? lastModifiedAt,
          bool? isDeleted,
          Value<String?> rowLeafHash = const Value.absent(),
          Value<String?> correctsVitalId = const Value.absent(),
          Value<DateTime?> syncedAt = const Value.absent()}) =>
      VitalSign(
        vitalId: vitalId ?? this.vitalId,
        patientId: patientId ?? this.patientId,
        measurementTime: measurementTime ?? this.measurementTime,
        temperature: temperature.present ? temperature.value : this.temperature,
        heartRate: heartRate.present ? heartRate.value : this.heartRate,
        systolicBp: systolicBp.present ? systolicBp.value : this.systolicBp,
        diastolicBp: diastolicBp.present ? diastolicBp.value : this.diastolicBp,
        respiratoryRate: respiratoryRate.present
            ? respiratoryRate.value
            : this.respiratoryRate,
        oxygenSaturation: oxygenSaturation.present
            ? oxygenSaturation.value
            : this.oxygenSaturation,
        measuredBy: measuredBy ?? this.measuredBy,
        notes: notes.present ? notes.value : this.notes,
        lamportTimestamp: lamportTimestamp ?? this.lamportTimestamp,
        originDeviceId: originDeviceId ?? this.originDeviceId,
        lastModifiedDeviceId: lastModifiedDeviceId ?? this.lastModifiedDeviceId,
        lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
        isDeleted: isDeleted ?? this.isDeleted,
        rowLeafHash: rowLeafHash.present ? rowLeafHash.value : this.rowLeafHash,
        correctsVitalId: correctsVitalId.present
            ? correctsVitalId.value
            : this.correctsVitalId,
        syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
      );
  VitalSign copyWithCompanion(VitalSignsCompanion data) {
    return VitalSign(
      vitalId: data.vitalId.present ? data.vitalId.value : this.vitalId,
      patientId: data.patientId.present ? data.patientId.value : this.patientId,
      measurementTime: data.measurementTime.present
          ? data.measurementTime.value
          : this.measurementTime,
      temperature:
          data.temperature.present ? data.temperature.value : this.temperature,
      heartRate: data.heartRate.present ? data.heartRate.value : this.heartRate,
      systolicBp:
          data.systolicBp.present ? data.systolicBp.value : this.systolicBp,
      diastolicBp:
          data.diastolicBp.present ? data.diastolicBp.value : this.diastolicBp,
      respiratoryRate: data.respiratoryRate.present
          ? data.respiratoryRate.value
          : this.respiratoryRate,
      oxygenSaturation: data.oxygenSaturation.present
          ? data.oxygenSaturation.value
          : this.oxygenSaturation,
      measuredBy:
          data.measuredBy.present ? data.measuredBy.value : this.measuredBy,
      notes: data.notes.present ? data.notes.value : this.notes,
      lamportTimestamp: data.lamportTimestamp.present
          ? data.lamportTimestamp.value
          : this.lamportTimestamp,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      lastModifiedDeviceId: data.lastModifiedDeviceId.present
          ? data.lastModifiedDeviceId.value
          : this.lastModifiedDeviceId,
      lastModifiedAt: data.lastModifiedAt.present
          ? data.lastModifiedAt.value
          : this.lastModifiedAt,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      rowLeafHash:
          data.rowLeafHash.present ? data.rowLeafHash.value : this.rowLeafHash,
      correctsVitalId: data.correctsVitalId.present
          ? data.correctsVitalId.value
          : this.correctsVitalId,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VitalSign(')
          ..write('vitalId: $vitalId, ')
          ..write('patientId: $patientId, ')
          ..write('measurementTime: $measurementTime, ')
          ..write('temperature: $temperature, ')
          ..write('heartRate: $heartRate, ')
          ..write('systolicBp: $systolicBp, ')
          ..write('diastolicBp: $diastolicBp, ')
          ..write('respiratoryRate: $respiratoryRate, ')
          ..write('oxygenSaturation: $oxygenSaturation, ')
          ..write('measuredBy: $measuredBy, ')
          ..write('notes: $notes, ')
          ..write('lamportTimestamp: $lamportTimestamp, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('lastModifiedDeviceId: $lastModifiedDeviceId, ')
          ..write('lastModifiedAt: $lastModifiedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('rowLeafHash: $rowLeafHash, ')
          ..write('correctsVitalId: $correctsVitalId, ')
          ..write('syncedAt: $syncedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      vitalId,
      patientId,
      measurementTime,
      temperature,
      heartRate,
      systolicBp,
      diastolicBp,
      respiratoryRate,
      oxygenSaturation,
      measuredBy,
      notes,
      lamportTimestamp,
      originDeviceId,
      lastModifiedDeviceId,
      lastModifiedAt,
      isDeleted,
      rowLeafHash,
      correctsVitalId,
      syncedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VitalSign &&
          other.vitalId == this.vitalId &&
          other.patientId == this.patientId &&
          other.measurementTime == this.measurementTime &&
          other.temperature == this.temperature &&
          other.heartRate == this.heartRate &&
          other.systolicBp == this.systolicBp &&
          other.diastolicBp == this.diastolicBp &&
          other.respiratoryRate == this.respiratoryRate &&
          other.oxygenSaturation == this.oxygenSaturation &&
          other.measuredBy == this.measuredBy &&
          other.notes == this.notes &&
          other.lamportTimestamp == this.lamportTimestamp &&
          other.originDeviceId == this.originDeviceId &&
          other.lastModifiedDeviceId == this.lastModifiedDeviceId &&
          other.lastModifiedAt == this.lastModifiedAt &&
          other.isDeleted == this.isDeleted &&
          other.rowLeafHash == this.rowLeafHash &&
          other.correctsVitalId == this.correctsVitalId &&
          other.syncedAt == this.syncedAt);
}

class VitalSignsCompanion extends UpdateCompanion<VitalSign> {
  final Value<String> vitalId;
  final Value<String> patientId;
  final Value<DateTime> measurementTime;
  final Value<double?> temperature;
  final Value<int?> heartRate;
  final Value<int?> systolicBp;
  final Value<int?> diastolicBp;
  final Value<int?> respiratoryRate;
  final Value<int?> oxygenSaturation;
  final Value<String> measuredBy;
  final Value<String?> notes;
  final Value<int> lamportTimestamp;
  final Value<String> originDeviceId;
  final Value<String> lastModifiedDeviceId;
  final Value<DateTime> lastModifiedAt;
  final Value<bool> isDeleted;
  final Value<String?> rowLeafHash;
  final Value<String?> correctsVitalId;
  final Value<DateTime?> syncedAt;
  final Value<int> rowid;
  const VitalSignsCompanion({
    this.vitalId = const Value.absent(),
    this.patientId = const Value.absent(),
    this.measurementTime = const Value.absent(),
    this.temperature = const Value.absent(),
    this.heartRate = const Value.absent(),
    this.systolicBp = const Value.absent(),
    this.diastolicBp = const Value.absent(),
    this.respiratoryRate = const Value.absent(),
    this.oxygenSaturation = const Value.absent(),
    this.measuredBy = const Value.absent(),
    this.notes = const Value.absent(),
    this.lamportTimestamp = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.lastModifiedDeviceId = const Value.absent(),
    this.lastModifiedAt = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.rowLeafHash = const Value.absent(),
    this.correctsVitalId = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  VitalSignsCompanion.insert({
    required String vitalId,
    required String patientId,
    required DateTime measurementTime,
    this.temperature = const Value.absent(),
    this.heartRate = const Value.absent(),
    this.systolicBp = const Value.absent(),
    this.diastolicBp = const Value.absent(),
    this.respiratoryRate = const Value.absent(),
    this.oxygenSaturation = const Value.absent(),
    required String measuredBy,
    this.notes = const Value.absent(),
    required int lamportTimestamp,
    required String originDeviceId,
    required String lastModifiedDeviceId,
    required DateTime lastModifiedAt,
    this.isDeleted = const Value.absent(),
    this.rowLeafHash = const Value.absent(),
    this.correctsVitalId = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : vitalId = Value(vitalId),
        patientId = Value(patientId),
        measurementTime = Value(measurementTime),
        measuredBy = Value(measuredBy),
        lamportTimestamp = Value(lamportTimestamp),
        originDeviceId = Value(originDeviceId),
        lastModifiedDeviceId = Value(lastModifiedDeviceId),
        lastModifiedAt = Value(lastModifiedAt);
  static Insertable<VitalSign> custom({
    Expression<String>? vitalId,
    Expression<String>? patientId,
    Expression<DateTime>? measurementTime,
    Expression<double>? temperature,
    Expression<int>? heartRate,
    Expression<int>? systolicBp,
    Expression<int>? diastolicBp,
    Expression<int>? respiratoryRate,
    Expression<int>? oxygenSaturation,
    Expression<String>? measuredBy,
    Expression<String>? notes,
    Expression<int>? lamportTimestamp,
    Expression<String>? originDeviceId,
    Expression<String>? lastModifiedDeviceId,
    Expression<DateTime>? lastModifiedAt,
    Expression<bool>? isDeleted,
    Expression<String>? rowLeafHash,
    Expression<String>? correctsVitalId,
    Expression<DateTime>? syncedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (vitalId != null) 'vital_id': vitalId,
      if (patientId != null) 'patient_id': patientId,
      if (measurementTime != null) 'measurement_time': measurementTime,
      if (temperature != null) 'temperature': temperature,
      if (heartRate != null) 'heart_rate': heartRate,
      if (systolicBp != null) 'systolic_bp': systolicBp,
      if (diastolicBp != null) 'diastolic_bp': diastolicBp,
      if (respiratoryRate != null) 'respiratory_rate': respiratoryRate,
      if (oxygenSaturation != null) 'oxygen_saturation': oxygenSaturation,
      if (measuredBy != null) 'measured_by': measuredBy,
      if (notes != null) 'notes': notes,
      if (lamportTimestamp != null) 'lamport_timestamp': lamportTimestamp,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (lastModifiedDeviceId != null)
        'last_modified_device_id': lastModifiedDeviceId,
      if (lastModifiedAt != null) 'last_modified_at': lastModifiedAt,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (rowLeafHash != null) 'row_leaf_hash': rowLeafHash,
      if (correctsVitalId != null) 'corrects_vital_id': correctsVitalId,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  VitalSignsCompanion copyWith(
      {Value<String>? vitalId,
      Value<String>? patientId,
      Value<DateTime>? measurementTime,
      Value<double?>? temperature,
      Value<int?>? heartRate,
      Value<int?>? systolicBp,
      Value<int?>? diastolicBp,
      Value<int?>? respiratoryRate,
      Value<int?>? oxygenSaturation,
      Value<String>? measuredBy,
      Value<String?>? notes,
      Value<int>? lamportTimestamp,
      Value<String>? originDeviceId,
      Value<String>? lastModifiedDeviceId,
      Value<DateTime>? lastModifiedAt,
      Value<bool>? isDeleted,
      Value<String?>? rowLeafHash,
      Value<String?>? correctsVitalId,
      Value<DateTime?>? syncedAt,
      Value<int>? rowid}) {
    return VitalSignsCompanion(
      vitalId: vitalId ?? this.vitalId,
      patientId: patientId ?? this.patientId,
      measurementTime: measurementTime ?? this.measurementTime,
      temperature: temperature ?? this.temperature,
      heartRate: heartRate ?? this.heartRate,
      systolicBp: systolicBp ?? this.systolicBp,
      diastolicBp: diastolicBp ?? this.diastolicBp,
      respiratoryRate: respiratoryRate ?? this.respiratoryRate,
      oxygenSaturation: oxygenSaturation ?? this.oxygenSaturation,
      measuredBy: measuredBy ?? this.measuredBy,
      notes: notes ?? this.notes,
      lamportTimestamp: lamportTimestamp ?? this.lamportTimestamp,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      lastModifiedDeviceId: lastModifiedDeviceId ?? this.lastModifiedDeviceId,
      lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      rowLeafHash: rowLeafHash ?? this.rowLeafHash,
      correctsVitalId: correctsVitalId ?? this.correctsVitalId,
      syncedAt: syncedAt ?? this.syncedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (vitalId.present) {
      map['vital_id'] = Variable<String>(vitalId.value);
    }
    if (patientId.present) {
      map['patient_id'] = Variable<String>(patientId.value);
    }
    if (measurementTime.present) {
      map['measurement_time'] = Variable<DateTime>(measurementTime.value);
    }
    if (temperature.present) {
      map['temperature'] = Variable<double>(temperature.value);
    }
    if (heartRate.present) {
      map['heart_rate'] = Variable<int>(heartRate.value);
    }
    if (systolicBp.present) {
      map['systolic_bp'] = Variable<int>(systolicBp.value);
    }
    if (diastolicBp.present) {
      map['diastolic_bp'] = Variable<int>(diastolicBp.value);
    }
    if (respiratoryRate.present) {
      map['respiratory_rate'] = Variable<int>(respiratoryRate.value);
    }
    if (oxygenSaturation.present) {
      map['oxygen_saturation'] = Variable<int>(oxygenSaturation.value);
    }
    if (measuredBy.present) {
      map['measured_by'] = Variable<String>(measuredBy.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (lamportTimestamp.present) {
      map['lamport_timestamp'] = Variable<int>(lamportTimestamp.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (lastModifiedDeviceId.present) {
      map['last_modified_device_id'] =
          Variable<String>(lastModifiedDeviceId.value);
    }
    if (lastModifiedAt.present) {
      map['last_modified_at'] = Variable<DateTime>(lastModifiedAt.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<bool>(isDeleted.value);
    }
    if (rowLeafHash.present) {
      map['row_leaf_hash'] = Variable<String>(rowLeafHash.value);
    }
    if (correctsVitalId.present) {
      map['corrects_vital_id'] = Variable<String>(correctsVitalId.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<DateTime>(syncedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('VitalSignsCompanion(')
          ..write('vitalId: $vitalId, ')
          ..write('patientId: $patientId, ')
          ..write('measurementTime: $measurementTime, ')
          ..write('temperature: $temperature, ')
          ..write('heartRate: $heartRate, ')
          ..write('systolicBp: $systolicBp, ')
          ..write('diastolicBp: $diastolicBp, ')
          ..write('respiratoryRate: $respiratoryRate, ')
          ..write('oxygenSaturation: $oxygenSaturation, ')
          ..write('measuredBy: $measuredBy, ')
          ..write('notes: $notes, ')
          ..write('lamportTimestamp: $lamportTimestamp, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('lastModifiedDeviceId: $lastModifiedDeviceId, ')
          ..write('lastModifiedAt: $lastModifiedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('rowLeafHash: $rowLeafHash, ')
          ..write('correctsVitalId: $correctsVitalId, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DeviceMetadataTableTable extends DeviceMetadataTable
    with TableInfo<$DeviceMetadataTableTable, DeviceMetadataRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DeviceMetadataTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _deviceIdMeta =
      const VerificationMeta('deviceId');
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
      'device_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _deviceNameMeta =
      const VerificationMeta('deviceName');
  @override
  late final GeneratedColumn<String> deviceName = GeneratedColumn<String>(
      'device_name', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _lamportClockMeta =
      const VerificationMeta('lamportClock');
  @override
  late final GeneratedColumn<int> lamportClock = GeneratedColumn<int>(
      'lamport_clock', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _lastSyncTimeMeta =
      const VerificationMeta('lastSyncTime');
  @override
  late final GeneratedColumn<DateTime> lastSyncTime = GeneratedColumn<DateTime>(
      'last_sync_time', aliasedName, true,
      type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _deviceTypeMeta =
      const VerificationMeta('deviceType');
  @override
  late final GeneratedColumn<String> deviceType = GeneratedColumn<String>(
      'device_type', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _firstSeenAtMeta =
      const VerificationMeta('firstSeenAt');
  @override
  late final GeneratedColumn<DateTime> firstSeenAt = GeneratedColumn<DateTime>(
      'first_seen_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _lastAckedLamportPerPeerMeta =
      const VerificationMeta('lastAckedLamportPerPeer');
  @override
  late final GeneratedColumn<String> lastAckedLamportPerPeer =
      GeneratedColumn<String>('last_acked_lamport_per_peer', aliasedName, false,
          type: DriftSqlType.string,
          requiredDuringInsert: false,
          defaultValue: const Constant('{}'));
  static const VerificationMeta _showConflictToastsMeta =
      const VerificationMeta('showConflictToasts');
  @override
  late final GeneratedColumn<bool> showConflictToasts = GeneratedColumn<bool>(
      'show_conflict_toasts', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("show_conflict_toasts" IN (0, 1))'),
      defaultValue: const Constant(true));
  @override
  List<GeneratedColumn> get $columns => [
        deviceId,
        deviceName,
        lamportClock,
        lastSyncTime,
        deviceType,
        firstSeenAt,
        lastAckedLamportPerPeer,
        showConflictToasts
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'device_metadata_table';
  @override
  VerificationContext validateIntegrity(Insertable<DeviceMetadataRow> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('device_id')) {
      context.handle(_deviceIdMeta,
          deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta));
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('device_name')) {
      context.handle(
          _deviceNameMeta,
          deviceName.isAcceptableOrUnknown(
              data['device_name']!, _deviceNameMeta));
    } else if (isInserting) {
      context.missing(_deviceNameMeta);
    }
    if (data.containsKey('lamport_clock')) {
      context.handle(
          _lamportClockMeta,
          lamportClock.isAcceptableOrUnknown(
              data['lamport_clock']!, _lamportClockMeta));
    }
    if (data.containsKey('last_sync_time')) {
      context.handle(
          _lastSyncTimeMeta,
          lastSyncTime.isAcceptableOrUnknown(
              data['last_sync_time']!, _lastSyncTimeMeta));
    }
    if (data.containsKey('device_type')) {
      context.handle(
          _deviceTypeMeta,
          deviceType.isAcceptableOrUnknown(
              data['device_type']!, _deviceTypeMeta));
    } else if (isInserting) {
      context.missing(_deviceTypeMeta);
    }
    if (data.containsKey('first_seen_at')) {
      context.handle(
          _firstSeenAtMeta,
          firstSeenAt.isAcceptableOrUnknown(
              data['first_seen_at']!, _firstSeenAtMeta));
    } else if (isInserting) {
      context.missing(_firstSeenAtMeta);
    }
    if (data.containsKey('last_acked_lamport_per_peer')) {
      context.handle(
          _lastAckedLamportPerPeerMeta,
          lastAckedLamportPerPeer.isAcceptableOrUnknown(
              data['last_acked_lamport_per_peer']!,
              _lastAckedLamportPerPeerMeta));
    }
    if (data.containsKey('show_conflict_toasts')) {
      context.handle(
          _showConflictToastsMeta,
          showConflictToasts.isAcceptableOrUnknown(
              data['show_conflict_toasts']!, _showConflictToastsMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {deviceId};
  @override
  DeviceMetadataRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DeviceMetadataRow(
      deviceId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}device_id'])!,
      deviceName: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}device_name'])!,
      lamportClock: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}lamport_clock'])!,
      lastSyncTime: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}last_sync_time']),
      deviceType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}device_type'])!,
      firstSeenAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}first_seen_at'])!,
      lastAckedLamportPerPeer: attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}last_acked_lamport_per_peer'])!,
      showConflictToasts: attachedDatabase.typeMapping.read(
          DriftSqlType.bool, data['${effectivePrefix}show_conflict_toasts'])!,
    );
  }

  @override
  $DeviceMetadataTableTable createAlias(String alias) {
    return $DeviceMetadataTableTable(attachedDatabase, alias);
  }
}

class DeviceMetadataRow extends DataClass
    implements Insertable<DeviceMetadataRow> {
  final String deviceId;
  final String deviceName;
  final int lamportClock;
  final DateTime? lastSyncTime;
  final String deviceType;
  final DateTime firstSeenAt;
  final String lastAckedLamportPerPeer;

  /// conflict-notification setting — when `false`, [ConflictToastHost] skips the
  /// 4 s "Concurrent edit" SnackBar for inbound [ConflictKind.raised]
  /// events. The inbox dot and the per-row badge are unaffected.
  /// Defaults to `true` so existing installs gain the feature without
  /// having to opt in.
  final bool showConflictToasts;
  const DeviceMetadataRow(
      {required this.deviceId,
      required this.deviceName,
      required this.lamportClock,
      this.lastSyncTime,
      required this.deviceType,
      required this.firstSeenAt,
      required this.lastAckedLamportPerPeer,
      required this.showConflictToasts});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['device_id'] = Variable<String>(deviceId);
    map['device_name'] = Variable<String>(deviceName);
    map['lamport_clock'] = Variable<int>(lamportClock);
    if (!nullToAbsent || lastSyncTime != null) {
      map['last_sync_time'] = Variable<DateTime>(lastSyncTime);
    }
    map['device_type'] = Variable<String>(deviceType);
    map['first_seen_at'] = Variable<DateTime>(firstSeenAt);
    map['last_acked_lamport_per_peer'] =
        Variable<String>(lastAckedLamportPerPeer);
    map['show_conflict_toasts'] = Variable<bool>(showConflictToasts);
    return map;
  }

  DeviceMetadataTableCompanion toCompanion(bool nullToAbsent) {
    return DeviceMetadataTableCompanion(
      deviceId: Value(deviceId),
      deviceName: Value(deviceName),
      lamportClock: Value(lamportClock),
      lastSyncTime: lastSyncTime == null && nullToAbsent
          ? const Value.absent()
          : Value(lastSyncTime),
      deviceType: Value(deviceType),
      firstSeenAt: Value(firstSeenAt),
      lastAckedLamportPerPeer: Value(lastAckedLamportPerPeer),
      showConflictToasts: Value(showConflictToasts),
    );
  }

  factory DeviceMetadataRow.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DeviceMetadataRow(
      deviceId: serializer.fromJson<String>(json['deviceId']),
      deviceName: serializer.fromJson<String>(json['deviceName']),
      lamportClock: serializer.fromJson<int>(json['lamportClock']),
      lastSyncTime: serializer.fromJson<DateTime?>(json['lastSyncTime']),
      deviceType: serializer.fromJson<String>(json['deviceType']),
      firstSeenAt: serializer.fromJson<DateTime>(json['firstSeenAt']),
      lastAckedLamportPerPeer:
          serializer.fromJson<String>(json['lastAckedLamportPerPeer']),
      showConflictToasts: serializer.fromJson<bool>(json['showConflictToasts']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'deviceId': serializer.toJson<String>(deviceId),
      'deviceName': serializer.toJson<String>(deviceName),
      'lamportClock': serializer.toJson<int>(lamportClock),
      'lastSyncTime': serializer.toJson<DateTime?>(lastSyncTime),
      'deviceType': serializer.toJson<String>(deviceType),
      'firstSeenAt': serializer.toJson<DateTime>(firstSeenAt),
      'lastAckedLamportPerPeer':
          serializer.toJson<String>(lastAckedLamportPerPeer),
      'showConflictToasts': serializer.toJson<bool>(showConflictToasts),
    };
  }

  DeviceMetadataRow copyWith(
          {String? deviceId,
          String? deviceName,
          int? lamportClock,
          Value<DateTime?> lastSyncTime = const Value.absent(),
          String? deviceType,
          DateTime? firstSeenAt,
          String? lastAckedLamportPerPeer,
          bool? showConflictToasts}) =>
      DeviceMetadataRow(
        deviceId: deviceId ?? this.deviceId,
        deviceName: deviceName ?? this.deviceName,
        lamportClock: lamportClock ?? this.lamportClock,
        lastSyncTime:
            lastSyncTime.present ? lastSyncTime.value : this.lastSyncTime,
        deviceType: deviceType ?? this.deviceType,
        firstSeenAt: firstSeenAt ?? this.firstSeenAt,
        lastAckedLamportPerPeer:
            lastAckedLamportPerPeer ?? this.lastAckedLamportPerPeer,
        showConflictToasts: showConflictToasts ?? this.showConflictToasts,
      );
  DeviceMetadataRow copyWithCompanion(DeviceMetadataTableCompanion data) {
    return DeviceMetadataRow(
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      deviceName:
          data.deviceName.present ? data.deviceName.value : this.deviceName,
      lamportClock: data.lamportClock.present
          ? data.lamportClock.value
          : this.lamportClock,
      lastSyncTime: data.lastSyncTime.present
          ? data.lastSyncTime.value
          : this.lastSyncTime,
      deviceType:
          data.deviceType.present ? data.deviceType.value : this.deviceType,
      firstSeenAt:
          data.firstSeenAt.present ? data.firstSeenAt.value : this.firstSeenAt,
      lastAckedLamportPerPeer: data.lastAckedLamportPerPeer.present
          ? data.lastAckedLamportPerPeer.value
          : this.lastAckedLamportPerPeer,
      showConflictToasts: data.showConflictToasts.present
          ? data.showConflictToasts.value
          : this.showConflictToasts,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DeviceMetadataRow(')
          ..write('deviceId: $deviceId, ')
          ..write('deviceName: $deviceName, ')
          ..write('lamportClock: $lamportClock, ')
          ..write('lastSyncTime: $lastSyncTime, ')
          ..write('deviceType: $deviceType, ')
          ..write('firstSeenAt: $firstSeenAt, ')
          ..write('lastAckedLamportPerPeer: $lastAckedLamportPerPeer, ')
          ..write('showConflictToasts: $showConflictToasts')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      deviceId,
      deviceName,
      lamportClock,
      lastSyncTime,
      deviceType,
      firstSeenAt,
      lastAckedLamportPerPeer,
      showConflictToasts);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeviceMetadataRow &&
          other.deviceId == this.deviceId &&
          other.deviceName == this.deviceName &&
          other.lamportClock == this.lamportClock &&
          other.lastSyncTime == this.lastSyncTime &&
          other.deviceType == this.deviceType &&
          other.firstSeenAt == this.firstSeenAt &&
          other.lastAckedLamportPerPeer == this.lastAckedLamportPerPeer &&
          other.showConflictToasts == this.showConflictToasts);
}

class DeviceMetadataTableCompanion extends UpdateCompanion<DeviceMetadataRow> {
  final Value<String> deviceId;
  final Value<String> deviceName;
  final Value<int> lamportClock;
  final Value<DateTime?> lastSyncTime;
  final Value<String> deviceType;
  final Value<DateTime> firstSeenAt;
  final Value<String> lastAckedLamportPerPeer;
  final Value<bool> showConflictToasts;
  final Value<int> rowid;
  const DeviceMetadataTableCompanion({
    this.deviceId = const Value.absent(),
    this.deviceName = const Value.absent(),
    this.lamportClock = const Value.absent(),
    this.lastSyncTime = const Value.absent(),
    this.deviceType = const Value.absent(),
    this.firstSeenAt = const Value.absent(),
    this.lastAckedLamportPerPeer = const Value.absent(),
    this.showConflictToasts = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DeviceMetadataTableCompanion.insert({
    required String deviceId,
    required String deviceName,
    this.lamportClock = const Value.absent(),
    this.lastSyncTime = const Value.absent(),
    required String deviceType,
    required DateTime firstSeenAt,
    this.lastAckedLamportPerPeer = const Value.absent(),
    this.showConflictToasts = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : deviceId = Value(deviceId),
        deviceName = Value(deviceName),
        deviceType = Value(deviceType),
        firstSeenAt = Value(firstSeenAt);
  static Insertable<DeviceMetadataRow> custom({
    Expression<String>? deviceId,
    Expression<String>? deviceName,
    Expression<int>? lamportClock,
    Expression<DateTime>? lastSyncTime,
    Expression<String>? deviceType,
    Expression<DateTime>? firstSeenAt,
    Expression<String>? lastAckedLamportPerPeer,
    Expression<bool>? showConflictToasts,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (deviceId != null) 'device_id': deviceId,
      if (deviceName != null) 'device_name': deviceName,
      if (lamportClock != null) 'lamport_clock': lamportClock,
      if (lastSyncTime != null) 'last_sync_time': lastSyncTime,
      if (deviceType != null) 'device_type': deviceType,
      if (firstSeenAt != null) 'first_seen_at': firstSeenAt,
      if (lastAckedLamportPerPeer != null)
        'last_acked_lamport_per_peer': lastAckedLamportPerPeer,
      if (showConflictToasts != null)
        'show_conflict_toasts': showConflictToasts,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DeviceMetadataTableCompanion copyWith(
      {Value<String>? deviceId,
      Value<String>? deviceName,
      Value<int>? lamportClock,
      Value<DateTime?>? lastSyncTime,
      Value<String>? deviceType,
      Value<DateTime>? firstSeenAt,
      Value<String>? lastAckedLamportPerPeer,
      Value<bool>? showConflictToasts,
      Value<int>? rowid}) {
    return DeviceMetadataTableCompanion(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      lamportClock: lamportClock ?? this.lamportClock,
      lastSyncTime: lastSyncTime ?? this.lastSyncTime,
      deviceType: deviceType ?? this.deviceType,
      firstSeenAt: firstSeenAt ?? this.firstSeenAt,
      lastAckedLamportPerPeer:
          lastAckedLamportPerPeer ?? this.lastAckedLamportPerPeer,
      showConflictToasts: showConflictToasts ?? this.showConflictToasts,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (deviceName.present) {
      map['device_name'] = Variable<String>(deviceName.value);
    }
    if (lamportClock.present) {
      map['lamport_clock'] = Variable<int>(lamportClock.value);
    }
    if (lastSyncTime.present) {
      map['last_sync_time'] = Variable<DateTime>(lastSyncTime.value);
    }
    if (deviceType.present) {
      map['device_type'] = Variable<String>(deviceType.value);
    }
    if (firstSeenAt.present) {
      map['first_seen_at'] = Variable<DateTime>(firstSeenAt.value);
    }
    if (lastAckedLamportPerPeer.present) {
      map['last_acked_lamport_per_peer'] =
          Variable<String>(lastAckedLamportPerPeer.value);
    }
    if (showConflictToasts.present) {
      map['show_conflict_toasts'] = Variable<bool>(showConflictToasts.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DeviceMetadataTableCompanion(')
          ..write('deviceId: $deviceId, ')
          ..write('deviceName: $deviceName, ')
          ..write('lamportClock: $lamportClock, ')
          ..write('lastSyncTime: $lastSyncTime, ')
          ..write('deviceType: $deviceType, ')
          ..write('firstSeenAt: $firstSeenAt, ')
          ..write('lastAckedLamportPerPeer: $lastAckedLamportPerPeer, ')
          ..write('showConflictToasts: $showConflictToasts, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncLogsTable extends SyncLogs with TableInfo<$SyncLogsTable, SyncLog> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncLogsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _peerDeviceIdMeta =
      const VerificationMeta('peerDeviceId');
  @override
  late final GeneratedColumn<String> peerDeviceId = GeneratedColumn<String>(
      'peer_device_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _syncTimestampMeta =
      const VerificationMeta('syncTimestamp');
  @override
  late final GeneratedColumn<DateTime> syncTimestamp =
      GeneratedColumn<DateTime>('sync_timestamp', aliasedName, false,
          type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _syncDirectionMeta =
      const VerificationMeta('syncDirection');
  @override
  late final GeneratedColumn<String> syncDirection = GeneratedColumn<String>(
      'sync_direction', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _recordsSentMeta =
      const VerificationMeta('recordsSent');
  @override
  late final GeneratedColumn<int> recordsSent = GeneratedColumn<int>(
      'records_sent', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _recordsReceivedMeta =
      const VerificationMeta('recordsReceived');
  @override
  late final GeneratedColumn<int> recordsReceived = GeneratedColumn<int>(
      'records_received', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _conflictsResolvedMeta =
      const VerificationMeta('conflictsResolved');
  @override
  late final GeneratedColumn<int> conflictsResolved = GeneratedColumn<int>(
      'conflicts_resolved', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _syncStatusMeta =
      const VerificationMeta('syncStatus');
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
      'sync_status', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _errorDetailsMeta =
      const VerificationMeta('errorDetails');
  @override
  late final GeneratedColumn<String> errorDetails = GeneratedColumn<String>(
      'error_details', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _metadataMeta =
      const VerificationMeta('metadata');
  @override
  late final GeneratedColumn<String> metadata = GeneratedColumn<String>(
      'metadata', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        peerDeviceId,
        syncTimestamp,
        syncDirection,
        recordsSent,
        recordsReceived,
        conflictsResolved,
        syncStatus,
        errorDetails,
        metadata
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_logs';
  @override
  VerificationContext validateIntegrity(Insertable<SyncLog> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('peer_device_id')) {
      context.handle(
          _peerDeviceIdMeta,
          peerDeviceId.isAcceptableOrUnknown(
              data['peer_device_id']!, _peerDeviceIdMeta));
    } else if (isInserting) {
      context.missing(_peerDeviceIdMeta);
    }
    if (data.containsKey('sync_timestamp')) {
      context.handle(
          _syncTimestampMeta,
          syncTimestamp.isAcceptableOrUnknown(
              data['sync_timestamp']!, _syncTimestampMeta));
    } else if (isInserting) {
      context.missing(_syncTimestampMeta);
    }
    if (data.containsKey('sync_direction')) {
      context.handle(
          _syncDirectionMeta,
          syncDirection.isAcceptableOrUnknown(
              data['sync_direction']!, _syncDirectionMeta));
    } else if (isInserting) {
      context.missing(_syncDirectionMeta);
    }
    if (data.containsKey('records_sent')) {
      context.handle(
          _recordsSentMeta,
          recordsSent.isAcceptableOrUnknown(
              data['records_sent']!, _recordsSentMeta));
    } else if (isInserting) {
      context.missing(_recordsSentMeta);
    }
    if (data.containsKey('records_received')) {
      context.handle(
          _recordsReceivedMeta,
          recordsReceived.isAcceptableOrUnknown(
              data['records_received']!, _recordsReceivedMeta));
    } else if (isInserting) {
      context.missing(_recordsReceivedMeta);
    }
    if (data.containsKey('conflicts_resolved')) {
      context.handle(
          _conflictsResolvedMeta,
          conflictsResolved.isAcceptableOrUnknown(
              data['conflicts_resolved']!, _conflictsResolvedMeta));
    } else if (isInserting) {
      context.missing(_conflictsResolvedMeta);
    }
    if (data.containsKey('sync_status')) {
      context.handle(
          _syncStatusMeta,
          syncStatus.isAcceptableOrUnknown(
              data['sync_status']!, _syncStatusMeta));
    } else if (isInserting) {
      context.missing(_syncStatusMeta);
    }
    if (data.containsKey('error_details')) {
      context.handle(
          _errorDetailsMeta,
          errorDetails.isAcceptableOrUnknown(
              data['error_details']!, _errorDetailsMeta));
    }
    if (data.containsKey('metadata')) {
      context.handle(_metadataMeta,
          metadata.isAcceptableOrUnknown(data['metadata']!, _metadataMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SyncLog map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncLog(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      peerDeviceId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}peer_device_id'])!,
      syncTimestamp: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}sync_timestamp'])!,
      syncDirection: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sync_direction'])!,
      recordsSent: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}records_sent'])!,
      recordsReceived: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}records_received'])!,
      conflictsResolved: attachedDatabase.typeMapping.read(
          DriftSqlType.int, data['${effectivePrefix}conflicts_resolved'])!,
      syncStatus: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sync_status'])!,
      errorDetails: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}error_details']),
      metadata: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}metadata']),
    );
  }

  @override
  $SyncLogsTable createAlias(String alias) {
    return $SyncLogsTable(attachedDatabase, alias);
  }
}

class SyncLog extends DataClass implements Insertable<SyncLog> {
  final int id;
  final String peerDeviceId;
  final DateTime syncTimestamp;
  final String syncDirection;
  final int recordsSent;
  final int recordsReceived;
  final int conflictsResolved;
  final String syncStatus;
  final String? errorDetails;

  /// JSON-encoded list of [ConflictEvent]s captured during this sync.
  /// Drives the diff sheet on the sync-history view. Nullable for
  /// backward compatibility with rows written before schema v3.
  final String? metadata;
  const SyncLog(
      {required this.id,
      required this.peerDeviceId,
      required this.syncTimestamp,
      required this.syncDirection,
      required this.recordsSent,
      required this.recordsReceived,
      required this.conflictsResolved,
      required this.syncStatus,
      this.errorDetails,
      this.metadata});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['peer_device_id'] = Variable<String>(peerDeviceId);
    map['sync_timestamp'] = Variable<DateTime>(syncTimestamp);
    map['sync_direction'] = Variable<String>(syncDirection);
    map['records_sent'] = Variable<int>(recordsSent);
    map['records_received'] = Variable<int>(recordsReceived);
    map['conflicts_resolved'] = Variable<int>(conflictsResolved);
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || errorDetails != null) {
      map['error_details'] = Variable<String>(errorDetails);
    }
    if (!nullToAbsent || metadata != null) {
      map['metadata'] = Variable<String>(metadata);
    }
    return map;
  }

  SyncLogsCompanion toCompanion(bool nullToAbsent) {
    return SyncLogsCompanion(
      id: Value(id),
      peerDeviceId: Value(peerDeviceId),
      syncTimestamp: Value(syncTimestamp),
      syncDirection: Value(syncDirection),
      recordsSent: Value(recordsSent),
      recordsReceived: Value(recordsReceived),
      conflictsResolved: Value(conflictsResolved),
      syncStatus: Value(syncStatus),
      errorDetails: errorDetails == null && nullToAbsent
          ? const Value.absent()
          : Value(errorDetails),
      metadata: metadata == null && nullToAbsent
          ? const Value.absent()
          : Value(metadata),
    );
  }

  factory SyncLog.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncLog(
      id: serializer.fromJson<int>(json['id']),
      peerDeviceId: serializer.fromJson<String>(json['peerDeviceId']),
      syncTimestamp: serializer.fromJson<DateTime>(json['syncTimestamp']),
      syncDirection: serializer.fromJson<String>(json['syncDirection']),
      recordsSent: serializer.fromJson<int>(json['recordsSent']),
      recordsReceived: serializer.fromJson<int>(json['recordsReceived']),
      conflictsResolved: serializer.fromJson<int>(json['conflictsResolved']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      errorDetails: serializer.fromJson<String?>(json['errorDetails']),
      metadata: serializer.fromJson<String?>(json['metadata']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'peerDeviceId': serializer.toJson<String>(peerDeviceId),
      'syncTimestamp': serializer.toJson<DateTime>(syncTimestamp),
      'syncDirection': serializer.toJson<String>(syncDirection),
      'recordsSent': serializer.toJson<int>(recordsSent),
      'recordsReceived': serializer.toJson<int>(recordsReceived),
      'conflictsResolved': serializer.toJson<int>(conflictsResolved),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'errorDetails': serializer.toJson<String?>(errorDetails),
      'metadata': serializer.toJson<String?>(metadata),
    };
  }

  SyncLog copyWith(
          {int? id,
          String? peerDeviceId,
          DateTime? syncTimestamp,
          String? syncDirection,
          int? recordsSent,
          int? recordsReceived,
          int? conflictsResolved,
          String? syncStatus,
          Value<String?> errorDetails = const Value.absent(),
          Value<String?> metadata = const Value.absent()}) =>
      SyncLog(
        id: id ?? this.id,
        peerDeviceId: peerDeviceId ?? this.peerDeviceId,
        syncTimestamp: syncTimestamp ?? this.syncTimestamp,
        syncDirection: syncDirection ?? this.syncDirection,
        recordsSent: recordsSent ?? this.recordsSent,
        recordsReceived: recordsReceived ?? this.recordsReceived,
        conflictsResolved: conflictsResolved ?? this.conflictsResolved,
        syncStatus: syncStatus ?? this.syncStatus,
        errorDetails:
            errorDetails.present ? errorDetails.value : this.errorDetails,
        metadata: metadata.present ? metadata.value : this.metadata,
      );
  SyncLog copyWithCompanion(SyncLogsCompanion data) {
    return SyncLog(
      id: data.id.present ? data.id.value : this.id,
      peerDeviceId: data.peerDeviceId.present
          ? data.peerDeviceId.value
          : this.peerDeviceId,
      syncTimestamp: data.syncTimestamp.present
          ? data.syncTimestamp.value
          : this.syncTimestamp,
      syncDirection: data.syncDirection.present
          ? data.syncDirection.value
          : this.syncDirection,
      recordsSent:
          data.recordsSent.present ? data.recordsSent.value : this.recordsSent,
      recordsReceived: data.recordsReceived.present
          ? data.recordsReceived.value
          : this.recordsReceived,
      conflictsResolved: data.conflictsResolved.present
          ? data.conflictsResolved.value
          : this.conflictsResolved,
      syncStatus:
          data.syncStatus.present ? data.syncStatus.value : this.syncStatus,
      errorDetails: data.errorDetails.present
          ? data.errorDetails.value
          : this.errorDetails,
      metadata: data.metadata.present ? data.metadata.value : this.metadata,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncLog(')
          ..write('id: $id, ')
          ..write('peerDeviceId: $peerDeviceId, ')
          ..write('syncTimestamp: $syncTimestamp, ')
          ..write('syncDirection: $syncDirection, ')
          ..write('recordsSent: $recordsSent, ')
          ..write('recordsReceived: $recordsReceived, ')
          ..write('conflictsResolved: $conflictsResolved, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('errorDetails: $errorDetails, ')
          ..write('metadata: $metadata')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      peerDeviceId,
      syncTimestamp,
      syncDirection,
      recordsSent,
      recordsReceived,
      conflictsResolved,
      syncStatus,
      errorDetails,
      metadata);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncLog &&
          other.id == this.id &&
          other.peerDeviceId == this.peerDeviceId &&
          other.syncTimestamp == this.syncTimestamp &&
          other.syncDirection == this.syncDirection &&
          other.recordsSent == this.recordsSent &&
          other.recordsReceived == this.recordsReceived &&
          other.conflictsResolved == this.conflictsResolved &&
          other.syncStatus == this.syncStatus &&
          other.errorDetails == this.errorDetails &&
          other.metadata == this.metadata);
}

class SyncLogsCompanion extends UpdateCompanion<SyncLog> {
  final Value<int> id;
  final Value<String> peerDeviceId;
  final Value<DateTime> syncTimestamp;
  final Value<String> syncDirection;
  final Value<int> recordsSent;
  final Value<int> recordsReceived;
  final Value<int> conflictsResolved;
  final Value<String> syncStatus;
  final Value<String?> errorDetails;
  final Value<String?> metadata;
  const SyncLogsCompanion({
    this.id = const Value.absent(),
    this.peerDeviceId = const Value.absent(),
    this.syncTimestamp = const Value.absent(),
    this.syncDirection = const Value.absent(),
    this.recordsSent = const Value.absent(),
    this.recordsReceived = const Value.absent(),
    this.conflictsResolved = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.errorDetails = const Value.absent(),
    this.metadata = const Value.absent(),
  });
  SyncLogsCompanion.insert({
    this.id = const Value.absent(),
    required String peerDeviceId,
    required DateTime syncTimestamp,
    required String syncDirection,
    required int recordsSent,
    required int recordsReceived,
    required int conflictsResolved,
    required String syncStatus,
    this.errorDetails = const Value.absent(),
    this.metadata = const Value.absent(),
  })  : peerDeviceId = Value(peerDeviceId),
        syncTimestamp = Value(syncTimestamp),
        syncDirection = Value(syncDirection),
        recordsSent = Value(recordsSent),
        recordsReceived = Value(recordsReceived),
        conflictsResolved = Value(conflictsResolved),
        syncStatus = Value(syncStatus);
  static Insertable<SyncLog> custom({
    Expression<int>? id,
    Expression<String>? peerDeviceId,
    Expression<DateTime>? syncTimestamp,
    Expression<String>? syncDirection,
    Expression<int>? recordsSent,
    Expression<int>? recordsReceived,
    Expression<int>? conflictsResolved,
    Expression<String>? syncStatus,
    Expression<String>? errorDetails,
    Expression<String>? metadata,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (peerDeviceId != null) 'peer_device_id': peerDeviceId,
      if (syncTimestamp != null) 'sync_timestamp': syncTimestamp,
      if (syncDirection != null) 'sync_direction': syncDirection,
      if (recordsSent != null) 'records_sent': recordsSent,
      if (recordsReceived != null) 'records_received': recordsReceived,
      if (conflictsResolved != null) 'conflicts_resolved': conflictsResolved,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (errorDetails != null) 'error_details': errorDetails,
      if (metadata != null) 'metadata': metadata,
    });
  }

  SyncLogsCompanion copyWith(
      {Value<int>? id,
      Value<String>? peerDeviceId,
      Value<DateTime>? syncTimestamp,
      Value<String>? syncDirection,
      Value<int>? recordsSent,
      Value<int>? recordsReceived,
      Value<int>? conflictsResolved,
      Value<String>? syncStatus,
      Value<String?>? errorDetails,
      Value<String?>? metadata}) {
    return SyncLogsCompanion(
      id: id ?? this.id,
      peerDeviceId: peerDeviceId ?? this.peerDeviceId,
      syncTimestamp: syncTimestamp ?? this.syncTimestamp,
      syncDirection: syncDirection ?? this.syncDirection,
      recordsSent: recordsSent ?? this.recordsSent,
      recordsReceived: recordsReceived ?? this.recordsReceived,
      conflictsResolved: conflictsResolved ?? this.conflictsResolved,
      syncStatus: syncStatus ?? this.syncStatus,
      errorDetails: errorDetails ?? this.errorDetails,
      metadata: metadata ?? this.metadata,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (peerDeviceId.present) {
      map['peer_device_id'] = Variable<String>(peerDeviceId.value);
    }
    if (syncTimestamp.present) {
      map['sync_timestamp'] = Variable<DateTime>(syncTimestamp.value);
    }
    if (syncDirection.present) {
      map['sync_direction'] = Variable<String>(syncDirection.value);
    }
    if (recordsSent.present) {
      map['records_sent'] = Variable<int>(recordsSent.value);
    }
    if (recordsReceived.present) {
      map['records_received'] = Variable<int>(recordsReceived.value);
    }
    if (conflictsResolved.present) {
      map['conflicts_resolved'] = Variable<int>(conflictsResolved.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (errorDetails.present) {
      map['error_details'] = Variable<String>(errorDetails.value);
    }
    if (metadata.present) {
      map['metadata'] = Variable<String>(metadata.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncLogsCompanion(')
          ..write('id: $id, ')
          ..write('peerDeviceId: $peerDeviceId, ')
          ..write('syncTimestamp: $syncTimestamp, ')
          ..write('syncDirection: $syncDirection, ')
          ..write('recordsSent: $recordsSent, ')
          ..write('recordsReceived: $recordsReceived, ')
          ..write('conflictsResolved: $conflictsResolved, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('errorDetails: $errorDetails, ')
          ..write('metadata: $metadata')
          ..write(')'))
        .toString();
  }
}

class $MessageQueueTable extends MessageQueue
    with TableInfo<$MessageQueueTable, QueuedMessage> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MessageQueueTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _messageIdMeta =
      const VerificationMeta('messageId');
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
      'message_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'));
  static const VerificationMeta _messageTypeMeta =
      const VerificationMeta('messageType');
  @override
  late final GeneratedColumn<String> messageType = GeneratedColumn<String>(
      'message_type', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _payloadMeta =
      const VerificationMeta('payload');
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
      'payload', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _targetDeviceIdMeta =
      const VerificationMeta('targetDeviceId');
  @override
  late final GeneratedColumn<String> targetDeviceId = GeneratedColumn<String>(
      'target_device_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _priorityMeta =
      const VerificationMeta('priority');
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
      'priority', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(5));
  static const VerificationMeta _retryCountMeta =
      const VerificationMeta('retryCount');
  @override
  late final GeneratedColumn<int> retryCount = GeneratedColumn<int>(
      'retry_count', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _createdAtMeta =
      const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
      'created_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _nextRetryAtMeta =
      const VerificationMeta('nextRetryAt');
  @override
  late final GeneratedColumn<DateTime> nextRetryAt = GeneratedColumn<DateTime>(
      'next_retry_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _sentMeta = const VerificationMeta('sent');
  @override
  late final GeneratedColumn<bool> sent = GeneratedColumn<bool>(
      'sent', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("sent" IN (0, 1))'),
      defaultValue: const Constant(false));
  @override
  List<GeneratedColumn> get $columns => [
        id,
        messageId,
        messageType,
        payload,
        targetDeviceId,
        priority,
        retryCount,
        createdAt,
        nextRetryAt,
        sent
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'message_queue';
  @override
  VerificationContext validateIntegrity(Insertable<QueuedMessage> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('message_id')) {
      context.handle(_messageIdMeta,
          messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta));
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('message_type')) {
      context.handle(
          _messageTypeMeta,
          messageType.isAcceptableOrUnknown(
              data['message_type']!, _messageTypeMeta));
    } else if (isInserting) {
      context.missing(_messageTypeMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(_payloadMeta,
          payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta));
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('target_device_id')) {
      context.handle(
          _targetDeviceIdMeta,
          targetDeviceId.isAcceptableOrUnknown(
              data['target_device_id']!, _targetDeviceIdMeta));
    }
    if (data.containsKey('priority')) {
      context.handle(_priorityMeta,
          priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta));
    }
    if (data.containsKey('retry_count')) {
      context.handle(
          _retryCountMeta,
          retryCount.isAcceptableOrUnknown(
              data['retry_count']!, _retryCountMeta));
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta,
          createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('next_retry_at')) {
      context.handle(
          _nextRetryAtMeta,
          nextRetryAt.isAcceptableOrUnknown(
              data['next_retry_at']!, _nextRetryAtMeta));
    } else if (isInserting) {
      context.missing(_nextRetryAtMeta);
    }
    if (data.containsKey('sent')) {
      context.handle(
          _sentMeta, sent.isAcceptableOrUnknown(data['sent']!, _sentMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  QueuedMessage map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return QueuedMessage(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      messageId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}message_id'])!,
      messageType: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}message_type'])!,
      payload: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}payload'])!,
      targetDeviceId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}target_device_id']),
      priority: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}priority'])!,
      retryCount: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}retry_count'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}created_at'])!,
      nextRetryAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}next_retry_at'])!,
      sent: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}sent'])!,
    );
  }

  @override
  $MessageQueueTable createAlias(String alias) {
    return $MessageQueueTable(attachedDatabase, alias);
  }
}

class QueuedMessage extends DataClass implements Insertable<QueuedMessage> {
  final int id;
  final String messageId;
  final String messageType;
  final String payload;
  final String? targetDeviceId;
  final int priority;
  final int retryCount;
  final DateTime createdAt;
  final DateTime nextRetryAt;
  final bool sent;
  const QueuedMessage(
      {required this.id,
      required this.messageId,
      required this.messageType,
      required this.payload,
      this.targetDeviceId,
      required this.priority,
      required this.retryCount,
      required this.createdAt,
      required this.nextRetryAt,
      required this.sent});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['message_id'] = Variable<String>(messageId);
    map['message_type'] = Variable<String>(messageType);
    map['payload'] = Variable<String>(payload);
    if (!nullToAbsent || targetDeviceId != null) {
      map['target_device_id'] = Variable<String>(targetDeviceId);
    }
    map['priority'] = Variable<int>(priority);
    map['retry_count'] = Variable<int>(retryCount);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['next_retry_at'] = Variable<DateTime>(nextRetryAt);
    map['sent'] = Variable<bool>(sent);
    return map;
  }

  MessageQueueCompanion toCompanion(bool nullToAbsent) {
    return MessageQueueCompanion(
      id: Value(id),
      messageId: Value(messageId),
      messageType: Value(messageType),
      payload: Value(payload),
      targetDeviceId: targetDeviceId == null && nullToAbsent
          ? const Value.absent()
          : Value(targetDeviceId),
      priority: Value(priority),
      retryCount: Value(retryCount),
      createdAt: Value(createdAt),
      nextRetryAt: Value(nextRetryAt),
      sent: Value(sent),
    );
  }

  factory QueuedMessage.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return QueuedMessage(
      id: serializer.fromJson<int>(json['id']),
      messageId: serializer.fromJson<String>(json['messageId']),
      messageType: serializer.fromJson<String>(json['messageType']),
      payload: serializer.fromJson<String>(json['payload']),
      targetDeviceId: serializer.fromJson<String?>(json['targetDeviceId']),
      priority: serializer.fromJson<int>(json['priority']),
      retryCount: serializer.fromJson<int>(json['retryCount']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      nextRetryAt: serializer.fromJson<DateTime>(json['nextRetryAt']),
      sent: serializer.fromJson<bool>(json['sent']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'messageId': serializer.toJson<String>(messageId),
      'messageType': serializer.toJson<String>(messageType),
      'payload': serializer.toJson<String>(payload),
      'targetDeviceId': serializer.toJson<String?>(targetDeviceId),
      'priority': serializer.toJson<int>(priority),
      'retryCount': serializer.toJson<int>(retryCount),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'nextRetryAt': serializer.toJson<DateTime>(nextRetryAt),
      'sent': serializer.toJson<bool>(sent),
    };
  }

  QueuedMessage copyWith(
          {int? id,
          String? messageId,
          String? messageType,
          String? payload,
          Value<String?> targetDeviceId = const Value.absent(),
          int? priority,
          int? retryCount,
          DateTime? createdAt,
          DateTime? nextRetryAt,
          bool? sent}) =>
      QueuedMessage(
        id: id ?? this.id,
        messageId: messageId ?? this.messageId,
        messageType: messageType ?? this.messageType,
        payload: payload ?? this.payload,
        targetDeviceId:
            targetDeviceId.present ? targetDeviceId.value : this.targetDeviceId,
        priority: priority ?? this.priority,
        retryCount: retryCount ?? this.retryCount,
        createdAt: createdAt ?? this.createdAt,
        nextRetryAt: nextRetryAt ?? this.nextRetryAt,
        sent: sent ?? this.sent,
      );
  QueuedMessage copyWithCompanion(MessageQueueCompanion data) {
    return QueuedMessage(
      id: data.id.present ? data.id.value : this.id,
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      messageType:
          data.messageType.present ? data.messageType.value : this.messageType,
      payload: data.payload.present ? data.payload.value : this.payload,
      targetDeviceId: data.targetDeviceId.present
          ? data.targetDeviceId.value
          : this.targetDeviceId,
      priority: data.priority.present ? data.priority.value : this.priority,
      retryCount:
          data.retryCount.present ? data.retryCount.value : this.retryCount,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      nextRetryAt:
          data.nextRetryAt.present ? data.nextRetryAt.value : this.nextRetryAt,
      sent: data.sent.present ? data.sent.value : this.sent,
    );
  }

  @override
  String toString() {
    return (StringBuffer('QueuedMessage(')
          ..write('id: $id, ')
          ..write('messageId: $messageId, ')
          ..write('messageType: $messageType, ')
          ..write('payload: $payload, ')
          ..write('targetDeviceId: $targetDeviceId, ')
          ..write('priority: $priority, ')
          ..write('retryCount: $retryCount, ')
          ..write('createdAt: $createdAt, ')
          ..write('nextRetryAt: $nextRetryAt, ')
          ..write('sent: $sent')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, messageId, messageType, payload,
      targetDeviceId, priority, retryCount, createdAt, nextRetryAt, sent);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is QueuedMessage &&
          other.id == this.id &&
          other.messageId == this.messageId &&
          other.messageType == this.messageType &&
          other.payload == this.payload &&
          other.targetDeviceId == this.targetDeviceId &&
          other.priority == this.priority &&
          other.retryCount == this.retryCount &&
          other.createdAt == this.createdAt &&
          other.nextRetryAt == this.nextRetryAt &&
          other.sent == this.sent);
}

class MessageQueueCompanion extends UpdateCompanion<QueuedMessage> {
  final Value<int> id;
  final Value<String> messageId;
  final Value<String> messageType;
  final Value<String> payload;
  final Value<String?> targetDeviceId;
  final Value<int> priority;
  final Value<int> retryCount;
  final Value<DateTime> createdAt;
  final Value<DateTime> nextRetryAt;
  final Value<bool> sent;
  const MessageQueueCompanion({
    this.id = const Value.absent(),
    this.messageId = const Value.absent(),
    this.messageType = const Value.absent(),
    this.payload = const Value.absent(),
    this.targetDeviceId = const Value.absent(),
    this.priority = const Value.absent(),
    this.retryCount = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.nextRetryAt = const Value.absent(),
    this.sent = const Value.absent(),
  });
  MessageQueueCompanion.insert({
    this.id = const Value.absent(),
    required String messageId,
    required String messageType,
    required String payload,
    this.targetDeviceId = const Value.absent(),
    this.priority = const Value.absent(),
    this.retryCount = const Value.absent(),
    required DateTime createdAt,
    required DateTime nextRetryAt,
    this.sent = const Value.absent(),
  })  : messageId = Value(messageId),
        messageType = Value(messageType),
        payload = Value(payload),
        createdAt = Value(createdAt),
        nextRetryAt = Value(nextRetryAt);
  static Insertable<QueuedMessage> custom({
    Expression<int>? id,
    Expression<String>? messageId,
    Expression<String>? messageType,
    Expression<String>? payload,
    Expression<String>? targetDeviceId,
    Expression<int>? priority,
    Expression<int>? retryCount,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? nextRetryAt,
    Expression<bool>? sent,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (messageId != null) 'message_id': messageId,
      if (messageType != null) 'message_type': messageType,
      if (payload != null) 'payload': payload,
      if (targetDeviceId != null) 'target_device_id': targetDeviceId,
      if (priority != null) 'priority': priority,
      if (retryCount != null) 'retry_count': retryCount,
      if (createdAt != null) 'created_at': createdAt,
      if (nextRetryAt != null) 'next_retry_at': nextRetryAt,
      if (sent != null) 'sent': sent,
    });
  }

  MessageQueueCompanion copyWith(
      {Value<int>? id,
      Value<String>? messageId,
      Value<String>? messageType,
      Value<String>? payload,
      Value<String?>? targetDeviceId,
      Value<int>? priority,
      Value<int>? retryCount,
      Value<DateTime>? createdAt,
      Value<DateTime>? nextRetryAt,
      Value<bool>? sent}) {
    return MessageQueueCompanion(
      id: id ?? this.id,
      messageId: messageId ?? this.messageId,
      messageType: messageType ?? this.messageType,
      payload: payload ?? this.payload,
      targetDeviceId: targetDeviceId ?? this.targetDeviceId,
      priority: priority ?? this.priority,
      retryCount: retryCount ?? this.retryCount,
      createdAt: createdAt ?? this.createdAt,
      nextRetryAt: nextRetryAt ?? this.nextRetryAt,
      sent: sent ?? this.sent,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (messageType.present) {
      map['message_type'] = Variable<String>(messageType.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (targetDeviceId.present) {
      map['target_device_id'] = Variable<String>(targetDeviceId.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (retryCount.present) {
      map['retry_count'] = Variable<int>(retryCount.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (nextRetryAt.present) {
      map['next_retry_at'] = Variable<DateTime>(nextRetryAt.value);
    }
    if (sent.present) {
      map['sent'] = Variable<bool>(sent.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessageQueueCompanion(')
          ..write('id: $id, ')
          ..write('messageId: $messageId, ')
          ..write('messageType: $messageType, ')
          ..write('payload: $payload, ')
          ..write('targetDeviceId: $targetDeviceId, ')
          ..write('priority: $priority, ')
          ..write('retryCount: $retryCount, ')
          ..write('createdAt: $createdAt, ')
          ..write('nextRetryAt: $nextRetryAt, ')
          ..write('sent: $sent')
          ..write(')'))
        .toString();
  }
}

class $StaffProfilesTable extends StaffProfiles
    with TableInfo<$StaffProfilesTable, StaffProfile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StaffProfilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _staffIdMeta =
      const VerificationMeta('staffId');
  @override
  late final GeneratedColumn<String> staffId = GeneratedColumn<String>(
      'staff_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
      'name', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _roleMeta = const VerificationMeta('role');
  @override
  late final GeneratedColumn<String> role = GeneratedColumn<String>(
      'role', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _createdAtMeta =
      const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
      'created_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _isActiveMeta =
      const VerificationMeta('isActive');
  @override
  late final GeneratedColumn<bool> isActive = GeneratedColumn<bool>(
      'is_active', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("is_active" IN (0, 1))'),
      defaultValue: const Constant(true));
  @override
  List<GeneratedColumn> get $columns =>
      [staffId, name, role, createdAt, isActive];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'staff_profiles';
  @override
  VerificationContext validateIntegrity(Insertable<StaffProfile> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('staff_id')) {
      context.handle(_staffIdMeta,
          staffId.isAcceptableOrUnknown(data['staff_id']!, _staffIdMeta));
    } else if (isInserting) {
      context.missing(_staffIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
          _nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('role')) {
      context.handle(
          _roleMeta, role.isAcceptableOrUnknown(data['role']!, _roleMeta));
    } else if (isInserting) {
      context.missing(_roleMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta,
          createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('is_active')) {
      context.handle(_isActiveMeta,
          isActive.isAcceptableOrUnknown(data['is_active']!, _isActiveMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {staffId};
  @override
  StaffProfile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StaffProfile(
      staffId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}staff_id'])!,
      name: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}name'])!,
      role: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}role'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}created_at'])!,
      isActive: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}is_active'])!,
    );
  }

  @override
  $StaffProfilesTable createAlias(String alias) {
    return $StaffProfilesTable(attachedDatabase, alias);
  }
}

class StaffProfile extends DataClass implements Insertable<StaffProfile> {
  final String staffId;
  final String name;
  final String role;
  final DateTime createdAt;
  final bool isActive;
  const StaffProfile(
      {required this.staffId,
      required this.name,
      required this.role,
      required this.createdAt,
      required this.isActive});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['staff_id'] = Variable<String>(staffId);
    map['name'] = Variable<String>(name);
    map['role'] = Variable<String>(role);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['is_active'] = Variable<bool>(isActive);
    return map;
  }

  StaffProfilesCompanion toCompanion(bool nullToAbsent) {
    return StaffProfilesCompanion(
      staffId: Value(staffId),
      name: Value(name),
      role: Value(role),
      createdAt: Value(createdAt),
      isActive: Value(isActive),
    );
  }

  factory StaffProfile.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StaffProfile(
      staffId: serializer.fromJson<String>(json['staffId']),
      name: serializer.fromJson<String>(json['name']),
      role: serializer.fromJson<String>(json['role']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      isActive: serializer.fromJson<bool>(json['isActive']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'staffId': serializer.toJson<String>(staffId),
      'name': serializer.toJson<String>(name),
      'role': serializer.toJson<String>(role),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'isActive': serializer.toJson<bool>(isActive),
    };
  }

  StaffProfile copyWith(
          {String? staffId,
          String? name,
          String? role,
          DateTime? createdAt,
          bool? isActive}) =>
      StaffProfile(
        staffId: staffId ?? this.staffId,
        name: name ?? this.name,
        role: role ?? this.role,
        createdAt: createdAt ?? this.createdAt,
        isActive: isActive ?? this.isActive,
      );
  StaffProfile copyWithCompanion(StaffProfilesCompanion data) {
    return StaffProfile(
      staffId: data.staffId.present ? data.staffId.value : this.staffId,
      name: data.name.present ? data.name.value : this.name,
      role: data.role.present ? data.role.value : this.role,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      isActive: data.isActive.present ? data.isActive.value : this.isActive,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StaffProfile(')
          ..write('staffId: $staffId, ')
          ..write('name: $name, ')
          ..write('role: $role, ')
          ..write('createdAt: $createdAt, ')
          ..write('isActive: $isActive')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(staffId, name, role, createdAt, isActive);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StaffProfile &&
          other.staffId == this.staffId &&
          other.name == this.name &&
          other.role == this.role &&
          other.createdAt == this.createdAt &&
          other.isActive == this.isActive);
}

class StaffProfilesCompanion extends UpdateCompanion<StaffProfile> {
  final Value<String> staffId;
  final Value<String> name;
  final Value<String> role;
  final Value<DateTime> createdAt;
  final Value<bool> isActive;
  final Value<int> rowid;
  const StaffProfilesCompanion({
    this.staffId = const Value.absent(),
    this.name = const Value.absent(),
    this.role = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StaffProfilesCompanion.insert({
    required String staffId,
    required String name,
    required String role,
    required DateTime createdAt,
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : staffId = Value(staffId),
        name = Value(name),
        role = Value(role),
        createdAt = Value(createdAt);
  static Insertable<StaffProfile> custom({
    Expression<String>? staffId,
    Expression<String>? name,
    Expression<String>? role,
    Expression<DateTime>? createdAt,
    Expression<bool>? isActive,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (staffId != null) 'staff_id': staffId,
      if (name != null) 'name': name,
      if (role != null) 'role': role,
      if (createdAt != null) 'created_at': createdAt,
      if (isActive != null) 'is_active': isActive,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StaffProfilesCompanion copyWith(
      {Value<String>? staffId,
      Value<String>? name,
      Value<String>? role,
      Value<DateTime>? createdAt,
      Value<bool>? isActive,
      Value<int>? rowid}) {
    return StaffProfilesCompanion(
      staffId: staffId ?? this.staffId,
      name: name ?? this.name,
      role: role ?? this.role,
      createdAt: createdAt ?? this.createdAt,
      isActive: isActive ?? this.isActive,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (staffId.present) {
      map['staff_id'] = Variable<String>(staffId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (role.present) {
      map['role'] = Variable<String>(role.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (isActive.present) {
      map['is_active'] = Variable<bool>(isActive.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StaffProfilesCompanion(')
          ..write('staffId: $staffId, ')
          ..write('name: $name, ')
          ..write('role: $role, ')
          ..write('createdAt: $createdAt, ')
          ..write('isActive: $isActive, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ConflictBranchesTable extends ConflictBranches
    with TableInfo<$ConflictBranchesTable, ConflictBranch> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ConflictBranchesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _rowIdMeta = const VerificationMeta('rowId');
  @override
  late final GeneratedColumn<String> rowId = GeneratedColumn<String>(
      'row_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _sourceTableMeta =
      const VerificationMeta('sourceTable');
  @override
  late final GeneratedColumn<String> sourceTable = GeneratedColumn<String>(
      'table_name', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _lamportMeta =
      const VerificationMeta('lamport');
  @override
  late final GeneratedColumn<int> lamport = GeneratedColumn<int>(
      'lamport', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _parentLamportMeta =
      const VerificationMeta('parentLamport');
  @override
  late final GeneratedColumn<int> parentLamport = GeneratedColumn<int>(
      'parent_lamport', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _parentRowHashMeta =
      const VerificationMeta('parentRowHash');
  @override
  late final GeneratedColumn<String> parentRowHash = GeneratedColumn<String>(
      'parent_row_hash', aliasedName, false,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 32, maxTextLength: 32),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _rowHashMeta =
      const VerificationMeta('rowHash');
  @override
  late final GeneratedColumn<String> rowHash = GeneratedColumn<String>(
      'row_hash', aliasedName, false,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 32, maxTextLength: 32),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _lastModifiedDeviceIdMeta =
      const VerificationMeta('lastModifiedDeviceId');
  @override
  late final GeneratedColumn<String> lastModifiedDeviceId =
      GeneratedColumn<String>('last_modified_device_id', aliasedName, false,
          type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _lastModifiedAtMeta =
      const VerificationMeta('lastModifiedAt');
  @override
  late final GeneratedColumn<DateTime> lastModifiedAt =
      GeneratedColumn<DateTime>('last_modified_at', aliasedName, false,
          type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _isDeletedMeta =
      const VerificationMeta('isDeleted');
  @override
  late final GeneratedColumn<bool> isDeleted = GeneratedColumn<bool>(
      'is_deleted', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("is_deleted" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _payloadJsonMeta =
      const VerificationMeta('payloadJson');
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
      'payload_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _observedAtMeta =
      const VerificationMeta('observedAt');
  @override
  late final GeneratedColumn<DateTime> observedAt = GeneratedColumn<DateTime>(
      'observed_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        rowId,
        sourceTable,
        lamport,
        parentLamport,
        parentRowHash,
        rowHash,
        lastModifiedDeviceId,
        lastModifiedAt,
        isDeleted,
        payloadJson,
        observedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'conflict_branches';
  @override
  VerificationContext validateIntegrity(Insertable<ConflictBranch> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('row_id')) {
      context.handle(
          _rowIdMeta, rowId.isAcceptableOrUnknown(data['row_id']!, _rowIdMeta));
    } else if (isInserting) {
      context.missing(_rowIdMeta);
    }
    if (data.containsKey('table_name')) {
      context.handle(
          _sourceTableMeta,
          sourceTable.isAcceptableOrUnknown(
              data['table_name']!, _sourceTableMeta));
    } else if (isInserting) {
      context.missing(_sourceTableMeta);
    }
    if (data.containsKey('lamport')) {
      context.handle(_lamportMeta,
          lamport.isAcceptableOrUnknown(data['lamport']!, _lamportMeta));
    } else if (isInserting) {
      context.missing(_lamportMeta);
    }
    if (data.containsKey('parent_lamport')) {
      context.handle(
          _parentLamportMeta,
          parentLamport.isAcceptableOrUnknown(
              data['parent_lamport']!, _parentLamportMeta));
    } else if (isInserting) {
      context.missing(_parentLamportMeta);
    }
    if (data.containsKey('parent_row_hash')) {
      context.handle(
          _parentRowHashMeta,
          parentRowHash.isAcceptableOrUnknown(
              data['parent_row_hash']!, _parentRowHashMeta));
    } else if (isInserting) {
      context.missing(_parentRowHashMeta);
    }
    if (data.containsKey('row_hash')) {
      context.handle(_rowHashMeta,
          rowHash.isAcceptableOrUnknown(data['row_hash']!, _rowHashMeta));
    } else if (isInserting) {
      context.missing(_rowHashMeta);
    }
    if (data.containsKey('last_modified_device_id')) {
      context.handle(
          _lastModifiedDeviceIdMeta,
          lastModifiedDeviceId.isAcceptableOrUnknown(
              data['last_modified_device_id']!, _lastModifiedDeviceIdMeta));
    } else if (isInserting) {
      context.missing(_lastModifiedDeviceIdMeta);
    }
    if (data.containsKey('last_modified_at')) {
      context.handle(
          _lastModifiedAtMeta,
          lastModifiedAt.isAcceptableOrUnknown(
              data['last_modified_at']!, _lastModifiedAtMeta));
    } else if (isInserting) {
      context.missing(_lastModifiedAtMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(_isDeletedMeta,
          isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta));
    }
    if (data.containsKey('payload_json')) {
      context.handle(
          _payloadJsonMeta,
          payloadJson.isAcceptableOrUnknown(
              data['payload_json']!, _payloadJsonMeta));
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('observed_at')) {
      context.handle(
          _observedAtMeta,
          observedAt.isAcceptableOrUnknown(
              data['observed_at']!, _observedAtMeta));
    } else if (isInserting) {
      context.missing(_observedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ConflictBranch map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ConflictBranch(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      rowId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}row_id'])!,
      sourceTable: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}table_name'])!,
      lamport: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}lamport'])!,
      parentLamport: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}parent_lamport'])!,
      parentRowHash: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}parent_row_hash'])!,
      rowHash: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}row_hash'])!,
      lastModifiedDeviceId: attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}last_modified_device_id'])!,
      lastModifiedAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}last_modified_at'])!,
      isDeleted: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}is_deleted'])!,
      payloadJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}payload_json'])!,
      observedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}observed_at'])!,
    );
  }

  @override
  $ConflictBranchesTable createAlias(String alias) {
    return $ConflictBranchesTable(attachedDatabase, alias);
  }
}

class ConflictBranch extends DataClass implements Insertable<ConflictBranch> {
  /// UUID of the branch itself — primary key, generated by the caller.
  final String id;

  /// Primary key of the conflicted row in its source table (e.g. a
  /// `patient_id` or `record_id`). Combined with [sourceTable] it
  /// uniquely identifies the *target* of the conflict; multiple
  /// branches per target are expected.
  final String rowId;

  /// Source table name — currently `'patients'` or `'medical_records'`.
  /// `vital_signs` cannot conflict by construction because it is a G-Set
  /// so will never appear here.
  ///
  /// The Dart getter is `sourceTable` rather than `tableName` because
  /// Drift's [Table] base class already exposes a `tableName` getter
  /// used to override the SQL table name — colliding on the Dart side
  /// would make `$ConflictBranchesTable.tableName` inherit two
  /// incompatible signatures. The SQL column name (set explicitly via
  /// [BuildColumn.named]) remains `table_name` as the database contract
  /// requires.
  final String sourceTable;

  /// Lamport timestamp of this branch.
  final int lamport;

  /// Lamport timestamp of the version this branch was forked from.
  final int parentLamport;

  /// 128-bit truncated SHA-256 (32 hex chars) of the parent row's
  /// content. Compared against the current row's `row_leaf_hash` on
  /// resolution to detect concurrent edits to the parent itself.
  final String parentRowHash;

  /// 128-bit truncated SHA-256 (32 hex chars) of this branch's
  /// content. Mirrors `row_leaf_hash` on the source table.
  final String rowHash;

  /// Provenance: the device that authored this branch.
  final String lastModifiedDeviceId;

  /// Provenance: wall-clock time at which the authoring device wrote
  /// the branch. Used only for display — never for ordering.
  final DateTime lastModifiedAt;

  /// True if this branch represents a deletion of the row rather than
  /// an edit.
  final bool isDeleted;

  /// Full row contents as JSON — exactly what the modal renders.
  /// Storing the snapshot here (rather than chasing references back
  /// into the source table) means the branch survives independently
  /// of any subsequent edits to the live row.
  final String payloadJson;

  /// Wall-clock time at which *this device* first stored the branch.
  /// Drives the "latest observed" timestamp on the inbox summary.
  final DateTime observedAt;
  const ConflictBranch(
      {required this.id,
      required this.rowId,
      required this.sourceTable,
      required this.lamport,
      required this.parentLamport,
      required this.parentRowHash,
      required this.rowHash,
      required this.lastModifiedDeviceId,
      required this.lastModifiedAt,
      required this.isDeleted,
      required this.payloadJson,
      required this.observedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['row_id'] = Variable<String>(rowId);
    map['table_name'] = Variable<String>(sourceTable);
    map['lamport'] = Variable<int>(lamport);
    map['parent_lamport'] = Variable<int>(parentLamport);
    map['parent_row_hash'] = Variable<String>(parentRowHash);
    map['row_hash'] = Variable<String>(rowHash);
    map['last_modified_device_id'] = Variable<String>(lastModifiedDeviceId);
    map['last_modified_at'] = Variable<DateTime>(lastModifiedAt);
    map['is_deleted'] = Variable<bool>(isDeleted);
    map['payload_json'] = Variable<String>(payloadJson);
    map['observed_at'] = Variable<DateTime>(observedAt);
    return map;
  }

  ConflictBranchesCompanion toCompanion(bool nullToAbsent) {
    return ConflictBranchesCompanion(
      id: Value(id),
      rowId: Value(rowId),
      sourceTable: Value(sourceTable),
      lamport: Value(lamport),
      parentLamport: Value(parentLamport),
      parentRowHash: Value(parentRowHash),
      rowHash: Value(rowHash),
      lastModifiedDeviceId: Value(lastModifiedDeviceId),
      lastModifiedAt: Value(lastModifiedAt),
      isDeleted: Value(isDeleted),
      payloadJson: Value(payloadJson),
      observedAt: Value(observedAt),
    );
  }

  factory ConflictBranch.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ConflictBranch(
      id: serializer.fromJson<String>(json['id']),
      rowId: serializer.fromJson<String>(json['rowId']),
      sourceTable: serializer.fromJson<String>(json['sourceTable']),
      lamport: serializer.fromJson<int>(json['lamport']),
      parentLamport: serializer.fromJson<int>(json['parentLamport']),
      parentRowHash: serializer.fromJson<String>(json['parentRowHash']),
      rowHash: serializer.fromJson<String>(json['rowHash']),
      lastModifiedDeviceId:
          serializer.fromJson<String>(json['lastModifiedDeviceId']),
      lastModifiedAt: serializer.fromJson<DateTime>(json['lastModifiedAt']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      observedAt: serializer.fromJson<DateTime>(json['observedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'rowId': serializer.toJson<String>(rowId),
      'sourceTable': serializer.toJson<String>(sourceTable),
      'lamport': serializer.toJson<int>(lamport),
      'parentLamport': serializer.toJson<int>(parentLamport),
      'parentRowHash': serializer.toJson<String>(parentRowHash),
      'rowHash': serializer.toJson<String>(rowHash),
      'lastModifiedDeviceId': serializer.toJson<String>(lastModifiedDeviceId),
      'lastModifiedAt': serializer.toJson<DateTime>(lastModifiedAt),
      'isDeleted': serializer.toJson<bool>(isDeleted),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'observedAt': serializer.toJson<DateTime>(observedAt),
    };
  }

  ConflictBranch copyWith(
          {String? id,
          String? rowId,
          String? sourceTable,
          int? lamport,
          int? parentLamport,
          String? parentRowHash,
          String? rowHash,
          String? lastModifiedDeviceId,
          DateTime? lastModifiedAt,
          bool? isDeleted,
          String? payloadJson,
          DateTime? observedAt}) =>
      ConflictBranch(
        id: id ?? this.id,
        rowId: rowId ?? this.rowId,
        sourceTable: sourceTable ?? this.sourceTable,
        lamport: lamport ?? this.lamport,
        parentLamport: parentLamport ?? this.parentLamport,
        parentRowHash: parentRowHash ?? this.parentRowHash,
        rowHash: rowHash ?? this.rowHash,
        lastModifiedDeviceId: lastModifiedDeviceId ?? this.lastModifiedDeviceId,
        lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
        isDeleted: isDeleted ?? this.isDeleted,
        payloadJson: payloadJson ?? this.payloadJson,
        observedAt: observedAt ?? this.observedAt,
      );
  ConflictBranch copyWithCompanion(ConflictBranchesCompanion data) {
    return ConflictBranch(
      id: data.id.present ? data.id.value : this.id,
      rowId: data.rowId.present ? data.rowId.value : this.rowId,
      sourceTable:
          data.sourceTable.present ? data.sourceTable.value : this.sourceTable,
      lamport: data.lamport.present ? data.lamport.value : this.lamport,
      parentLamport: data.parentLamport.present
          ? data.parentLamport.value
          : this.parentLamport,
      parentRowHash: data.parentRowHash.present
          ? data.parentRowHash.value
          : this.parentRowHash,
      rowHash: data.rowHash.present ? data.rowHash.value : this.rowHash,
      lastModifiedDeviceId: data.lastModifiedDeviceId.present
          ? data.lastModifiedDeviceId.value
          : this.lastModifiedDeviceId,
      lastModifiedAt: data.lastModifiedAt.present
          ? data.lastModifiedAt.value
          : this.lastModifiedAt,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      payloadJson:
          data.payloadJson.present ? data.payloadJson.value : this.payloadJson,
      observedAt:
          data.observedAt.present ? data.observedAt.value : this.observedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ConflictBranch(')
          ..write('id: $id, ')
          ..write('rowId: $rowId, ')
          ..write('sourceTable: $sourceTable, ')
          ..write('lamport: $lamport, ')
          ..write('parentLamport: $parentLamport, ')
          ..write('parentRowHash: $parentRowHash, ')
          ..write('rowHash: $rowHash, ')
          ..write('lastModifiedDeviceId: $lastModifiedDeviceId, ')
          ..write('lastModifiedAt: $lastModifiedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('observedAt: $observedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      rowId,
      sourceTable,
      lamport,
      parentLamport,
      parentRowHash,
      rowHash,
      lastModifiedDeviceId,
      lastModifiedAt,
      isDeleted,
      payloadJson,
      observedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ConflictBranch &&
          other.id == this.id &&
          other.rowId == this.rowId &&
          other.sourceTable == this.sourceTable &&
          other.lamport == this.lamport &&
          other.parentLamport == this.parentLamport &&
          other.parentRowHash == this.parentRowHash &&
          other.rowHash == this.rowHash &&
          other.lastModifiedDeviceId == this.lastModifiedDeviceId &&
          other.lastModifiedAt == this.lastModifiedAt &&
          other.isDeleted == this.isDeleted &&
          other.payloadJson == this.payloadJson &&
          other.observedAt == this.observedAt);
}

class ConflictBranchesCompanion extends UpdateCompanion<ConflictBranch> {
  final Value<String> id;
  final Value<String> rowId;
  final Value<String> sourceTable;
  final Value<int> lamport;
  final Value<int> parentLamport;
  final Value<String> parentRowHash;
  final Value<String> rowHash;
  final Value<String> lastModifiedDeviceId;
  final Value<DateTime> lastModifiedAt;
  final Value<bool> isDeleted;
  final Value<String> payloadJson;
  final Value<DateTime> observedAt;
  final Value<int> rowid;
  const ConflictBranchesCompanion({
    this.id = const Value.absent(),
    this.rowId = const Value.absent(),
    this.sourceTable = const Value.absent(),
    this.lamport = const Value.absent(),
    this.parentLamport = const Value.absent(),
    this.parentRowHash = const Value.absent(),
    this.rowHash = const Value.absent(),
    this.lastModifiedDeviceId = const Value.absent(),
    this.lastModifiedAt = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.observedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ConflictBranchesCompanion.insert({
    required String id,
    required String rowId,
    required String sourceTable,
    required int lamport,
    required int parentLamport,
    required String parentRowHash,
    required String rowHash,
    required String lastModifiedDeviceId,
    required DateTime lastModifiedAt,
    this.isDeleted = const Value.absent(),
    required String payloadJson,
    required DateTime observedAt,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        rowId = Value(rowId),
        sourceTable = Value(sourceTable),
        lamport = Value(lamport),
        parentLamport = Value(parentLamport),
        parentRowHash = Value(parentRowHash),
        rowHash = Value(rowHash),
        lastModifiedDeviceId = Value(lastModifiedDeviceId),
        lastModifiedAt = Value(lastModifiedAt),
        payloadJson = Value(payloadJson),
        observedAt = Value(observedAt);
  static Insertable<ConflictBranch> custom({
    Expression<String>? id,
    Expression<String>? rowId,
    Expression<String>? sourceTable,
    Expression<int>? lamport,
    Expression<int>? parentLamport,
    Expression<String>? parentRowHash,
    Expression<String>? rowHash,
    Expression<String>? lastModifiedDeviceId,
    Expression<DateTime>? lastModifiedAt,
    Expression<bool>? isDeleted,
    Expression<String>? payloadJson,
    Expression<DateTime>? observedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (rowId != null) 'row_id': rowId,
      if (sourceTable != null) 'table_name': sourceTable,
      if (lamport != null) 'lamport': lamport,
      if (parentLamport != null) 'parent_lamport': parentLamport,
      if (parentRowHash != null) 'parent_row_hash': parentRowHash,
      if (rowHash != null) 'row_hash': rowHash,
      if (lastModifiedDeviceId != null)
        'last_modified_device_id': lastModifiedDeviceId,
      if (lastModifiedAt != null) 'last_modified_at': lastModifiedAt,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (observedAt != null) 'observed_at': observedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ConflictBranchesCompanion copyWith(
      {Value<String>? id,
      Value<String>? rowId,
      Value<String>? sourceTable,
      Value<int>? lamport,
      Value<int>? parentLamport,
      Value<String>? parentRowHash,
      Value<String>? rowHash,
      Value<String>? lastModifiedDeviceId,
      Value<DateTime>? lastModifiedAt,
      Value<bool>? isDeleted,
      Value<String>? payloadJson,
      Value<DateTime>? observedAt,
      Value<int>? rowid}) {
    return ConflictBranchesCompanion(
      id: id ?? this.id,
      rowId: rowId ?? this.rowId,
      sourceTable: sourceTable ?? this.sourceTable,
      lamport: lamport ?? this.lamport,
      parentLamport: parentLamport ?? this.parentLamport,
      parentRowHash: parentRowHash ?? this.parentRowHash,
      rowHash: rowHash ?? this.rowHash,
      lastModifiedDeviceId: lastModifiedDeviceId ?? this.lastModifiedDeviceId,
      lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      payloadJson: payloadJson ?? this.payloadJson,
      observedAt: observedAt ?? this.observedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (rowId.present) {
      map['row_id'] = Variable<String>(rowId.value);
    }
    if (sourceTable.present) {
      map['table_name'] = Variable<String>(sourceTable.value);
    }
    if (lamport.present) {
      map['lamport'] = Variable<int>(lamport.value);
    }
    if (parentLamport.present) {
      map['parent_lamport'] = Variable<int>(parentLamport.value);
    }
    if (parentRowHash.present) {
      map['parent_row_hash'] = Variable<String>(parentRowHash.value);
    }
    if (rowHash.present) {
      map['row_hash'] = Variable<String>(rowHash.value);
    }
    if (lastModifiedDeviceId.present) {
      map['last_modified_device_id'] =
          Variable<String>(lastModifiedDeviceId.value);
    }
    if (lastModifiedAt.present) {
      map['last_modified_at'] = Variable<DateTime>(lastModifiedAt.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<bool>(isDeleted.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (observedAt.present) {
      map['observed_at'] = Variable<DateTime>(observedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ConflictBranchesCompanion(')
          ..write('id: $id, ')
          ..write('rowId: $rowId, ')
          ..write('sourceTable: $sourceTable, ')
          ..write('lamport: $lamport, ')
          ..write('parentLamport: $parentLamport, ')
          ..write('parentRowHash: $parentRowHash, ')
          ..write('rowHash: $rowHash, ')
          ..write('lastModifiedDeviceId: $lastModifiedDeviceId, ')
          ..write('lastModifiedAt: $lastModifiedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('observedAt: $observedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $PatientsTable patients = $PatientsTable(this);
  late final $MedicalRecordsTable medicalRecords = $MedicalRecordsTable(this);
  late final $VitalSignsTable vitalSigns = $VitalSignsTable(this);
  late final $DeviceMetadataTableTable deviceMetadataTable =
      $DeviceMetadataTableTable(this);
  late final $SyncLogsTable syncLogs = $SyncLogsTable(this);
  late final $MessageQueueTable messageQueue = $MessageQueueTable(this);
  late final $StaffProfilesTable staffProfiles = $StaffProfilesTable(this);
  late final $ConflictBranchesTable conflictBranches =
      $ConflictBranchesTable(this);
  late final PatientsDao patientsDao = PatientsDao(this as AppDatabase);
  late final MedicalRecordsDao medicalRecordsDao =
      MedicalRecordsDao(this as AppDatabase);
  late final VitalSignsDao vitalSignsDao = VitalSignsDao(this as AppDatabase);
  late final DeviceMetadataDao deviceMetadataDao =
      DeviceMetadataDao(this as AppDatabase);
  late final SyncLogsDao syncLogsDao = SyncLogsDao(this as AppDatabase);
  late final MessageQueueDao messageQueueDao =
      MessageQueueDao(this as AppDatabase);
  late final StaffProfilesDao staffProfilesDao =
      StaffProfilesDao(this as AppDatabase);
  late final ConflictBranchesDao conflictBranchesDao =
      ConflictBranchesDao(this as AppDatabase);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
        patients,
        medicalRecords,
        vitalSigns,
        deviceMetadataTable,
        syncLogs,
        messageQueue,
        staffProfiles,
        conflictBranches
      ];
}

typedef $$PatientsTableCreateCompanionBuilder = PatientsCompanion Function({
  required String patientId,
  required String firstName,
  required String lastName,
  required DateTime dateOfBirth,
  required String gender,
  Value<String?> phoneNumber,
  Value<String?> emergencyContact,
  Value<String?> bloodType,
  Value<String?> allergies,
  Value<String?> chronicConditions,
  Value<String?> admissionNotes,
  required DateTime registrationDate,
  Value<String?> currentWard,
  Value<String?> assignedDoctor,
  required int lamportTimestamp,
  required String originDeviceId,
  required String lastModifiedDeviceId,
  required DateTime lastModifiedAt,
  Value<bool> isDeleted,
  Value<int?> parentLamport,
  Value<String?> parentRowHash,
  Value<String?> rowLeafHash,
  Value<bool> conflictPending,
  Value<DateTime?> syncedAt,
  Value<int> rowid,
});
typedef $$PatientsTableUpdateCompanionBuilder = PatientsCompanion Function({
  Value<String> patientId,
  Value<String> firstName,
  Value<String> lastName,
  Value<DateTime> dateOfBirth,
  Value<String> gender,
  Value<String?> phoneNumber,
  Value<String?> emergencyContact,
  Value<String?> bloodType,
  Value<String?> allergies,
  Value<String?> chronicConditions,
  Value<String?> admissionNotes,
  Value<DateTime> registrationDate,
  Value<String?> currentWard,
  Value<String?> assignedDoctor,
  Value<int> lamportTimestamp,
  Value<String> originDeviceId,
  Value<String> lastModifiedDeviceId,
  Value<DateTime> lastModifiedAt,
  Value<bool> isDeleted,
  Value<int?> parentLamport,
  Value<String?> parentRowHash,
  Value<String?> rowLeafHash,
  Value<bool> conflictPending,
  Value<DateTime?> syncedAt,
  Value<int> rowid,
});

final class $$PatientsTableReferences
    extends BaseReferences<_$AppDatabase, $PatientsTable, Patient> {
  $$PatientsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$MedicalRecordsTable, List<MedicalRecord>>
      _medicalRecordsRefsTable(_$AppDatabase db) =>
          MultiTypedResultKey.fromTable(db.medicalRecords,
              aliasName: $_aliasNameGenerator(
                  db.patients.patientId, db.medicalRecords.patientId));

  $$MedicalRecordsTableProcessedTableManager get medicalRecordsRefs {
    final manager = $$MedicalRecordsTableTableManager($_db, $_db.medicalRecords)
        .filter((f) => f.patientId.patientId
            .sqlEquals($_itemColumn<String>('patient_id')!));

    final cache = $_typedResult.readTableOrNull(_medicalRecordsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }

  static MultiTypedResultKey<$VitalSignsTable, List<VitalSign>>
      _vitalSignsRefsTable(_$AppDatabase db) =>
          MultiTypedResultKey.fromTable(db.vitalSigns,
              aliasName: $_aliasNameGenerator(
                  db.patients.patientId, db.vitalSigns.patientId));

  $$VitalSignsTableProcessedTableManager get vitalSignsRefs {
    final manager = $$VitalSignsTableTableManager($_db, $_db.vitalSigns).filter(
        (f) => f.patientId.patientId
            .sqlEquals($_itemColumn<String>('patient_id')!));

    final cache = $_typedResult.readTableOrNull(_vitalSignsRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$PatientsTableFilterComposer
    extends Composer<_$AppDatabase, $PatientsTable> {
  $$PatientsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get patientId => $composableBuilder(
      column: $table.patientId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get firstName => $composableBuilder(
      column: $table.firstName, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastName => $composableBuilder(
      column: $table.lastName, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get dateOfBirth => $composableBuilder(
      column: $table.dateOfBirth, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get gender => $composableBuilder(
      column: $table.gender, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get phoneNumber => $composableBuilder(
      column: $table.phoneNumber, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get emergencyContact => $composableBuilder(
      column: $table.emergencyContact,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get bloodType => $composableBuilder(
      column: $table.bloodType, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get allergies => $composableBuilder(
      column: $table.allergies, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get chronicConditions => $composableBuilder(
      column: $table.chronicConditions,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get admissionNotes => $composableBuilder(
      column: $table.admissionNotes,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get registrationDate => $composableBuilder(
      column: $table.registrationDate,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get currentWard => $composableBuilder(
      column: $table.currentWard, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get assignedDoctor => $composableBuilder(
      column: $table.assignedDoctor,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lamportTimestamp => $composableBuilder(
      column: $table.lamportTimestamp,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get originDeviceId => $composableBuilder(
      column: $table.originDeviceId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get isDeleted => $composableBuilder(
      column: $table.isDeleted, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get parentLamport => $composableBuilder(
      column: $table.parentLamport, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get parentRowHash => $composableBuilder(
      column: $table.parentRowHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get rowLeafHash => $composableBuilder(
      column: $table.rowLeafHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get conflictPending => $composableBuilder(
      column: $table.conflictPending,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get syncedAt => $composableBuilder(
      column: $table.syncedAt, builder: (column) => ColumnFilters(column));

  Expression<bool> medicalRecordsRefs(
      Expression<bool> Function($$MedicalRecordsTableFilterComposer f) f) {
    final $$MedicalRecordsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.patientId,
        referencedTable: $db.medicalRecords,
        getReferencedColumn: (t) => t.patientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MedicalRecordsTableFilterComposer(
              $db: $db,
              $table: $db.medicalRecords,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }

  Expression<bool> vitalSignsRefs(
      Expression<bool> Function($$VitalSignsTableFilterComposer f) f) {
    final $$VitalSignsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.patientId,
        referencedTable: $db.vitalSigns,
        getReferencedColumn: (t) => t.patientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$VitalSignsTableFilterComposer(
              $db: $db,
              $table: $db.vitalSigns,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$PatientsTableOrderingComposer
    extends Composer<_$AppDatabase, $PatientsTable> {
  $$PatientsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get patientId => $composableBuilder(
      column: $table.patientId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get firstName => $composableBuilder(
      column: $table.firstName, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastName => $composableBuilder(
      column: $table.lastName, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get dateOfBirth => $composableBuilder(
      column: $table.dateOfBirth, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get gender => $composableBuilder(
      column: $table.gender, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get phoneNumber => $composableBuilder(
      column: $table.phoneNumber, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get emergencyContact => $composableBuilder(
      column: $table.emergencyContact,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get bloodType => $composableBuilder(
      column: $table.bloodType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get allergies => $composableBuilder(
      column: $table.allergies, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get chronicConditions => $composableBuilder(
      column: $table.chronicConditions,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get admissionNotes => $composableBuilder(
      column: $table.admissionNotes,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get registrationDate => $composableBuilder(
      column: $table.registrationDate,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get currentWard => $composableBuilder(
      column: $table.currentWard, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get assignedDoctor => $composableBuilder(
      column: $table.assignedDoctor,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lamportTimestamp => $composableBuilder(
      column: $table.lamportTimestamp,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
      column: $table.originDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get isDeleted => $composableBuilder(
      column: $table.isDeleted, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get parentLamport => $composableBuilder(
      column: $table.parentLamport,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get parentRowHash => $composableBuilder(
      column: $table.parentRowHash,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get rowLeafHash => $composableBuilder(
      column: $table.rowLeafHash, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get conflictPending => $composableBuilder(
      column: $table.conflictPending,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get syncedAt => $composableBuilder(
      column: $table.syncedAt, builder: (column) => ColumnOrderings(column));
}

class $$PatientsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PatientsTable> {
  $$PatientsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get patientId =>
      $composableBuilder(column: $table.patientId, builder: (column) => column);

  GeneratedColumn<String> get firstName =>
      $composableBuilder(column: $table.firstName, builder: (column) => column);

  GeneratedColumn<String> get lastName =>
      $composableBuilder(column: $table.lastName, builder: (column) => column);

  GeneratedColumn<DateTime> get dateOfBirth => $composableBuilder(
      column: $table.dateOfBirth, builder: (column) => column);

  GeneratedColumn<String> get gender =>
      $composableBuilder(column: $table.gender, builder: (column) => column);

  GeneratedColumn<String> get phoneNumber => $composableBuilder(
      column: $table.phoneNumber, builder: (column) => column);

  GeneratedColumn<String> get emergencyContact => $composableBuilder(
      column: $table.emergencyContact, builder: (column) => column);

  GeneratedColumn<String> get bloodType =>
      $composableBuilder(column: $table.bloodType, builder: (column) => column);

  GeneratedColumn<String> get allergies =>
      $composableBuilder(column: $table.allergies, builder: (column) => column);

  GeneratedColumn<String> get chronicConditions => $composableBuilder(
      column: $table.chronicConditions, builder: (column) => column);

  GeneratedColumn<String> get admissionNotes => $composableBuilder(
      column: $table.admissionNotes, builder: (column) => column);

  GeneratedColumn<DateTime> get registrationDate => $composableBuilder(
      column: $table.registrationDate, builder: (column) => column);

  GeneratedColumn<String> get currentWard => $composableBuilder(
      column: $table.currentWard, builder: (column) => column);

  GeneratedColumn<String> get assignedDoctor => $composableBuilder(
      column: $table.assignedDoctor, builder: (column) => column);

  GeneratedColumn<int> get lamportTimestamp => $composableBuilder(
      column: $table.lamportTimestamp, builder: (column) => column);

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
      column: $table.originDeviceId, builder: (column) => column);

  GeneratedColumn<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId, builder: (column) => column);

  GeneratedColumn<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt, builder: (column) => column);

  GeneratedColumn<bool> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get parentLamport => $composableBuilder(
      column: $table.parentLamport, builder: (column) => column);

  GeneratedColumn<String> get parentRowHash => $composableBuilder(
      column: $table.parentRowHash, builder: (column) => column);

  GeneratedColumn<String> get rowLeafHash => $composableBuilder(
      column: $table.rowLeafHash, builder: (column) => column);

  GeneratedColumn<bool> get conflictPending => $composableBuilder(
      column: $table.conflictPending, builder: (column) => column);

  GeneratedColumn<DateTime> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  Expression<T> medicalRecordsRefs<T extends Object>(
      Expression<T> Function($$MedicalRecordsTableAnnotationComposer a) f) {
    final $$MedicalRecordsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.patientId,
        referencedTable: $db.medicalRecords,
        getReferencedColumn: (t) => t.patientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$MedicalRecordsTableAnnotationComposer(
              $db: $db,
              $table: $db.medicalRecords,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }

  Expression<T> vitalSignsRefs<T extends Object>(
      Expression<T> Function($$VitalSignsTableAnnotationComposer a) f) {
    final $$VitalSignsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.patientId,
        referencedTable: $db.vitalSigns,
        getReferencedColumn: (t) => t.patientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$VitalSignsTableAnnotationComposer(
              $db: $db,
              $table: $db.vitalSigns,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$PatientsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $PatientsTable,
    Patient,
    $$PatientsTableFilterComposer,
    $$PatientsTableOrderingComposer,
    $$PatientsTableAnnotationComposer,
    $$PatientsTableCreateCompanionBuilder,
    $$PatientsTableUpdateCompanionBuilder,
    (Patient, $$PatientsTableReferences),
    Patient,
    PrefetchHooks Function({bool medicalRecordsRefs, bool vitalSignsRefs})> {
  $$PatientsTableTableManager(_$AppDatabase db, $PatientsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PatientsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PatientsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PatientsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> patientId = const Value.absent(),
            Value<String> firstName = const Value.absent(),
            Value<String> lastName = const Value.absent(),
            Value<DateTime> dateOfBirth = const Value.absent(),
            Value<String> gender = const Value.absent(),
            Value<String?> phoneNumber = const Value.absent(),
            Value<String?> emergencyContact = const Value.absent(),
            Value<String?> bloodType = const Value.absent(),
            Value<String?> allergies = const Value.absent(),
            Value<String?> chronicConditions = const Value.absent(),
            Value<String?> admissionNotes = const Value.absent(),
            Value<DateTime> registrationDate = const Value.absent(),
            Value<String?> currentWard = const Value.absent(),
            Value<String?> assignedDoctor = const Value.absent(),
            Value<int> lamportTimestamp = const Value.absent(),
            Value<String> originDeviceId = const Value.absent(),
            Value<String> lastModifiedDeviceId = const Value.absent(),
            Value<DateTime> lastModifiedAt = const Value.absent(),
            Value<bool> isDeleted = const Value.absent(),
            Value<int?> parentLamport = const Value.absent(),
            Value<String?> parentRowHash = const Value.absent(),
            Value<String?> rowLeafHash = const Value.absent(),
            Value<bool> conflictPending = const Value.absent(),
            Value<DateTime?> syncedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              PatientsCompanion(
            patientId: patientId,
            firstName: firstName,
            lastName: lastName,
            dateOfBirth: dateOfBirth,
            gender: gender,
            phoneNumber: phoneNumber,
            emergencyContact: emergencyContact,
            bloodType: bloodType,
            allergies: allergies,
            chronicConditions: chronicConditions,
            admissionNotes: admissionNotes,
            registrationDate: registrationDate,
            currentWard: currentWard,
            assignedDoctor: assignedDoctor,
            lamportTimestamp: lamportTimestamp,
            originDeviceId: originDeviceId,
            lastModifiedDeviceId: lastModifiedDeviceId,
            lastModifiedAt: lastModifiedAt,
            isDeleted: isDeleted,
            parentLamport: parentLamport,
            parentRowHash: parentRowHash,
            rowLeafHash: rowLeafHash,
            conflictPending: conflictPending,
            syncedAt: syncedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String patientId,
            required String firstName,
            required String lastName,
            required DateTime dateOfBirth,
            required String gender,
            Value<String?> phoneNumber = const Value.absent(),
            Value<String?> emergencyContact = const Value.absent(),
            Value<String?> bloodType = const Value.absent(),
            Value<String?> allergies = const Value.absent(),
            Value<String?> chronicConditions = const Value.absent(),
            Value<String?> admissionNotes = const Value.absent(),
            required DateTime registrationDate,
            Value<String?> currentWard = const Value.absent(),
            Value<String?> assignedDoctor = const Value.absent(),
            required int lamportTimestamp,
            required String originDeviceId,
            required String lastModifiedDeviceId,
            required DateTime lastModifiedAt,
            Value<bool> isDeleted = const Value.absent(),
            Value<int?> parentLamport = const Value.absent(),
            Value<String?> parentRowHash = const Value.absent(),
            Value<String?> rowLeafHash = const Value.absent(),
            Value<bool> conflictPending = const Value.absent(),
            Value<DateTime?> syncedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              PatientsCompanion.insert(
            patientId: patientId,
            firstName: firstName,
            lastName: lastName,
            dateOfBirth: dateOfBirth,
            gender: gender,
            phoneNumber: phoneNumber,
            emergencyContact: emergencyContact,
            bloodType: bloodType,
            allergies: allergies,
            chronicConditions: chronicConditions,
            admissionNotes: admissionNotes,
            registrationDate: registrationDate,
            currentWard: currentWard,
            assignedDoctor: assignedDoctor,
            lamportTimestamp: lamportTimestamp,
            originDeviceId: originDeviceId,
            lastModifiedDeviceId: lastModifiedDeviceId,
            lastModifiedAt: lastModifiedAt,
            isDeleted: isDeleted,
            parentLamport: parentLamport,
            parentRowHash: parentRowHash,
            rowLeafHash: rowLeafHash,
            conflictPending: conflictPending,
            syncedAt: syncedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) =>
                  (e.readTable(table), $$PatientsTableReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: (
              {medicalRecordsRefs = false, vitalSignsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (medicalRecordsRefs) db.medicalRecords,
                if (vitalSignsRefs) db.vitalSigns
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (medicalRecordsRefs)
                    await $_getPrefetchedData<Patient, $PatientsTable,
                            MedicalRecord>(
                        currentTable: table,
                        referencedTable: $$PatientsTableReferences
                            ._medicalRecordsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$PatientsTableReferences(db, table, p0)
                                .medicalRecordsRefs,
                        referencedItemsForCurrentItem:
                            (item, referencedItems) => referencedItems
                                .where((e) => e.patientId == item.patientId),
                        typedResults: items),
                  if (vitalSignsRefs)
                    await $_getPrefetchedData<Patient, $PatientsTable,
                            VitalSign>(
                        currentTable: table,
                        referencedTable:
                            $$PatientsTableReferences._vitalSignsRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$PatientsTableReferences(db, table, p0)
                                .vitalSignsRefs,
                        referencedItemsForCurrentItem:
                            (item, referencedItems) => referencedItems
                                .where((e) => e.patientId == item.patientId),
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$PatientsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $PatientsTable,
    Patient,
    $$PatientsTableFilterComposer,
    $$PatientsTableOrderingComposer,
    $$PatientsTableAnnotationComposer,
    $$PatientsTableCreateCompanionBuilder,
    $$PatientsTableUpdateCompanionBuilder,
    (Patient, $$PatientsTableReferences),
    Patient,
    PrefetchHooks Function({bool medicalRecordsRefs, bool vitalSignsRefs})>;
typedef $$MedicalRecordsTableCreateCompanionBuilder = MedicalRecordsCompanion
    Function({
  required String recordId,
  required String patientId,
  required DateTime recordDate,
  required String recordType,
  required String recordData,
  required String recordedBy,
  required String recordedByRole,
  Value<String?> severity,
  required String status,
  required int lamportTimestamp,
  required String originDeviceId,
  required String lastModifiedDeviceId,
  required DateTime lastModifiedAt,
  Value<bool> isDeleted,
  Value<int?> parentLamport,
  Value<String?> parentRowHash,
  Value<String?> rowLeafHash,
  Value<bool> conflictPending,
  Value<DateTime?> syncedAt,
  Value<int> rowid,
});
typedef $$MedicalRecordsTableUpdateCompanionBuilder = MedicalRecordsCompanion
    Function({
  Value<String> recordId,
  Value<String> patientId,
  Value<DateTime> recordDate,
  Value<String> recordType,
  Value<String> recordData,
  Value<String> recordedBy,
  Value<String> recordedByRole,
  Value<String?> severity,
  Value<String> status,
  Value<int> lamportTimestamp,
  Value<String> originDeviceId,
  Value<String> lastModifiedDeviceId,
  Value<DateTime> lastModifiedAt,
  Value<bool> isDeleted,
  Value<int?> parentLamport,
  Value<String?> parentRowHash,
  Value<String?> rowLeafHash,
  Value<bool> conflictPending,
  Value<DateTime?> syncedAt,
  Value<int> rowid,
});

final class $$MedicalRecordsTableReferences
    extends BaseReferences<_$AppDatabase, $MedicalRecordsTable, MedicalRecord> {
  $$MedicalRecordsTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $PatientsTable _patientIdTable(_$AppDatabase db) =>
      db.patients.createAlias($_aliasNameGenerator(
          db.medicalRecords.patientId, db.patients.patientId));

  $$PatientsTableProcessedTableManager get patientId {
    final $_column = $_itemColumn<String>('patient_id')!;

    final manager = $$PatientsTableTableManager($_db, $_db.patients)
        .filter((f) => f.patientId.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_patientIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$MedicalRecordsTableFilterComposer
    extends Composer<_$AppDatabase, $MedicalRecordsTable> {
  $$MedicalRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get recordId => $composableBuilder(
      column: $table.recordId, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get recordDate => $composableBuilder(
      column: $table.recordDate, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get recordType => $composableBuilder(
      column: $table.recordType, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get recordData => $composableBuilder(
      column: $table.recordData, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get recordedBy => $composableBuilder(
      column: $table.recordedBy, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get recordedByRole => $composableBuilder(
      column: $table.recordedByRole,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get severity => $composableBuilder(
      column: $table.severity, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lamportTimestamp => $composableBuilder(
      column: $table.lamportTimestamp,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get originDeviceId => $composableBuilder(
      column: $table.originDeviceId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get isDeleted => $composableBuilder(
      column: $table.isDeleted, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get parentLamport => $composableBuilder(
      column: $table.parentLamport, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get parentRowHash => $composableBuilder(
      column: $table.parentRowHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get rowLeafHash => $composableBuilder(
      column: $table.rowLeafHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get conflictPending => $composableBuilder(
      column: $table.conflictPending,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get syncedAt => $composableBuilder(
      column: $table.syncedAt, builder: (column) => ColumnFilters(column));

  $$PatientsTableFilterComposer get patientId {
    final $$PatientsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.patientId,
        referencedTable: $db.patients,
        getReferencedColumn: (t) => t.patientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$PatientsTableFilterComposer(
              $db: $db,
              $table: $db.patients,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$MedicalRecordsTableOrderingComposer
    extends Composer<_$AppDatabase, $MedicalRecordsTable> {
  $$MedicalRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get recordId => $composableBuilder(
      column: $table.recordId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get recordDate => $composableBuilder(
      column: $table.recordDate, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get recordType => $composableBuilder(
      column: $table.recordType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get recordData => $composableBuilder(
      column: $table.recordData, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get recordedBy => $composableBuilder(
      column: $table.recordedBy, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get recordedByRole => $composableBuilder(
      column: $table.recordedByRole,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get severity => $composableBuilder(
      column: $table.severity, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lamportTimestamp => $composableBuilder(
      column: $table.lamportTimestamp,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
      column: $table.originDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get isDeleted => $composableBuilder(
      column: $table.isDeleted, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get parentLamport => $composableBuilder(
      column: $table.parentLamport,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get parentRowHash => $composableBuilder(
      column: $table.parentRowHash,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get rowLeafHash => $composableBuilder(
      column: $table.rowLeafHash, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get conflictPending => $composableBuilder(
      column: $table.conflictPending,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get syncedAt => $composableBuilder(
      column: $table.syncedAt, builder: (column) => ColumnOrderings(column));

  $$PatientsTableOrderingComposer get patientId {
    final $$PatientsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.patientId,
        referencedTable: $db.patients,
        getReferencedColumn: (t) => t.patientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$PatientsTableOrderingComposer(
              $db: $db,
              $table: $db.patients,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$MedicalRecordsTableAnnotationComposer
    extends Composer<_$AppDatabase, $MedicalRecordsTable> {
  $$MedicalRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get recordId =>
      $composableBuilder(column: $table.recordId, builder: (column) => column);

  GeneratedColumn<DateTime> get recordDate => $composableBuilder(
      column: $table.recordDate, builder: (column) => column);

  GeneratedColumn<String> get recordType => $composableBuilder(
      column: $table.recordType, builder: (column) => column);

  GeneratedColumn<String> get recordData => $composableBuilder(
      column: $table.recordData, builder: (column) => column);

  GeneratedColumn<String> get recordedBy => $composableBuilder(
      column: $table.recordedBy, builder: (column) => column);

  GeneratedColumn<String> get recordedByRole => $composableBuilder(
      column: $table.recordedByRole, builder: (column) => column);

  GeneratedColumn<String> get severity =>
      $composableBuilder(column: $table.severity, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get lamportTimestamp => $composableBuilder(
      column: $table.lamportTimestamp, builder: (column) => column);

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
      column: $table.originDeviceId, builder: (column) => column);

  GeneratedColumn<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId, builder: (column) => column);

  GeneratedColumn<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt, builder: (column) => column);

  GeneratedColumn<bool> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get parentLamport => $composableBuilder(
      column: $table.parentLamport, builder: (column) => column);

  GeneratedColumn<String> get parentRowHash => $composableBuilder(
      column: $table.parentRowHash, builder: (column) => column);

  GeneratedColumn<String> get rowLeafHash => $composableBuilder(
      column: $table.rowLeafHash, builder: (column) => column);

  GeneratedColumn<bool> get conflictPending => $composableBuilder(
      column: $table.conflictPending, builder: (column) => column);

  GeneratedColumn<DateTime> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  $$PatientsTableAnnotationComposer get patientId {
    final $$PatientsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.patientId,
        referencedTable: $db.patients,
        getReferencedColumn: (t) => t.patientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$PatientsTableAnnotationComposer(
              $db: $db,
              $table: $db.patients,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$MedicalRecordsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $MedicalRecordsTable,
    MedicalRecord,
    $$MedicalRecordsTableFilterComposer,
    $$MedicalRecordsTableOrderingComposer,
    $$MedicalRecordsTableAnnotationComposer,
    $$MedicalRecordsTableCreateCompanionBuilder,
    $$MedicalRecordsTableUpdateCompanionBuilder,
    (MedicalRecord, $$MedicalRecordsTableReferences),
    MedicalRecord,
    PrefetchHooks Function({bool patientId})> {
  $$MedicalRecordsTableTableManager(
      _$AppDatabase db, $MedicalRecordsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MedicalRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MedicalRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MedicalRecordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> recordId = const Value.absent(),
            Value<String> patientId = const Value.absent(),
            Value<DateTime> recordDate = const Value.absent(),
            Value<String> recordType = const Value.absent(),
            Value<String> recordData = const Value.absent(),
            Value<String> recordedBy = const Value.absent(),
            Value<String> recordedByRole = const Value.absent(),
            Value<String?> severity = const Value.absent(),
            Value<String> status = const Value.absent(),
            Value<int> lamportTimestamp = const Value.absent(),
            Value<String> originDeviceId = const Value.absent(),
            Value<String> lastModifiedDeviceId = const Value.absent(),
            Value<DateTime> lastModifiedAt = const Value.absent(),
            Value<bool> isDeleted = const Value.absent(),
            Value<int?> parentLamport = const Value.absent(),
            Value<String?> parentRowHash = const Value.absent(),
            Value<String?> rowLeafHash = const Value.absent(),
            Value<bool> conflictPending = const Value.absent(),
            Value<DateTime?> syncedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              MedicalRecordsCompanion(
            recordId: recordId,
            patientId: patientId,
            recordDate: recordDate,
            recordType: recordType,
            recordData: recordData,
            recordedBy: recordedBy,
            recordedByRole: recordedByRole,
            severity: severity,
            status: status,
            lamportTimestamp: lamportTimestamp,
            originDeviceId: originDeviceId,
            lastModifiedDeviceId: lastModifiedDeviceId,
            lastModifiedAt: lastModifiedAt,
            isDeleted: isDeleted,
            parentLamport: parentLamport,
            parentRowHash: parentRowHash,
            rowLeafHash: rowLeafHash,
            conflictPending: conflictPending,
            syncedAt: syncedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String recordId,
            required String patientId,
            required DateTime recordDate,
            required String recordType,
            required String recordData,
            required String recordedBy,
            required String recordedByRole,
            Value<String?> severity = const Value.absent(),
            required String status,
            required int lamportTimestamp,
            required String originDeviceId,
            required String lastModifiedDeviceId,
            required DateTime lastModifiedAt,
            Value<bool> isDeleted = const Value.absent(),
            Value<int?> parentLamport = const Value.absent(),
            Value<String?> parentRowHash = const Value.absent(),
            Value<String?> rowLeafHash = const Value.absent(),
            Value<bool> conflictPending = const Value.absent(),
            Value<DateTime?> syncedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              MedicalRecordsCompanion.insert(
            recordId: recordId,
            patientId: patientId,
            recordDate: recordDate,
            recordType: recordType,
            recordData: recordData,
            recordedBy: recordedBy,
            recordedByRole: recordedByRole,
            severity: severity,
            status: status,
            lamportTimestamp: lamportTimestamp,
            originDeviceId: originDeviceId,
            lastModifiedDeviceId: lastModifiedDeviceId,
            lastModifiedAt: lastModifiedAt,
            isDeleted: isDeleted,
            parentLamport: parentLamport,
            parentRowHash: parentRowHash,
            rowLeafHash: rowLeafHash,
            conflictPending: conflictPending,
            syncedAt: syncedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable(table),
                    $$MedicalRecordsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({patientId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins: <
                  T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic>>(state) {
                if (patientId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.patientId,
                    referencedTable:
                        $$MedicalRecordsTableReferences._patientIdTable(db),
                    referencedColumn: $$MedicalRecordsTableReferences
                        ._patientIdTable(db)
                        .patientId,
                  ) as T;
                }

                return state;
              },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ));
}

typedef $$MedicalRecordsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $MedicalRecordsTable,
    MedicalRecord,
    $$MedicalRecordsTableFilterComposer,
    $$MedicalRecordsTableOrderingComposer,
    $$MedicalRecordsTableAnnotationComposer,
    $$MedicalRecordsTableCreateCompanionBuilder,
    $$MedicalRecordsTableUpdateCompanionBuilder,
    (MedicalRecord, $$MedicalRecordsTableReferences),
    MedicalRecord,
    PrefetchHooks Function({bool patientId})>;
typedef $$VitalSignsTableCreateCompanionBuilder = VitalSignsCompanion Function({
  required String vitalId,
  required String patientId,
  required DateTime measurementTime,
  Value<double?> temperature,
  Value<int?> heartRate,
  Value<int?> systolicBp,
  Value<int?> diastolicBp,
  Value<int?> respiratoryRate,
  Value<int?> oxygenSaturation,
  required String measuredBy,
  Value<String?> notes,
  required int lamportTimestamp,
  required String originDeviceId,
  required String lastModifiedDeviceId,
  required DateTime lastModifiedAt,
  Value<bool> isDeleted,
  Value<String?> rowLeafHash,
  Value<String?> correctsVitalId,
  Value<DateTime?> syncedAt,
  Value<int> rowid,
});
typedef $$VitalSignsTableUpdateCompanionBuilder = VitalSignsCompanion Function({
  Value<String> vitalId,
  Value<String> patientId,
  Value<DateTime> measurementTime,
  Value<double?> temperature,
  Value<int?> heartRate,
  Value<int?> systolicBp,
  Value<int?> diastolicBp,
  Value<int?> respiratoryRate,
  Value<int?> oxygenSaturation,
  Value<String> measuredBy,
  Value<String?> notes,
  Value<int> lamportTimestamp,
  Value<String> originDeviceId,
  Value<String> lastModifiedDeviceId,
  Value<DateTime> lastModifiedAt,
  Value<bool> isDeleted,
  Value<String?> rowLeafHash,
  Value<String?> correctsVitalId,
  Value<DateTime?> syncedAt,
  Value<int> rowid,
});

final class $$VitalSignsTableReferences
    extends BaseReferences<_$AppDatabase, $VitalSignsTable, VitalSign> {
  $$VitalSignsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $PatientsTable _patientIdTable(_$AppDatabase db) =>
      db.patients.createAlias(
          $_aliasNameGenerator(db.vitalSigns.patientId, db.patients.patientId));

  $$PatientsTableProcessedTableManager get patientId {
    final $_column = $_itemColumn<String>('patient_id')!;

    final manager = $$PatientsTableTableManager($_db, $_db.patients)
        .filter((f) => f.patientId.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_patientIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }

  static $VitalSignsTable _correctsVitalIdTable(_$AppDatabase db) =>
      db.vitalSigns.createAlias($_aliasNameGenerator(
          db.vitalSigns.correctsVitalId, db.vitalSigns.vitalId));

  $$VitalSignsTableProcessedTableManager? get correctsVitalId {
    final $_column = $_itemColumn<String>('corrects_vital_id');
    if ($_column == null) return null;
    final manager = $$VitalSignsTableTableManager($_db, $_db.vitalSigns)
        .filter((f) => f.vitalId.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_correctsVitalIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$VitalSignsTableFilterComposer
    extends Composer<_$AppDatabase, $VitalSignsTable> {
  $$VitalSignsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get vitalId => $composableBuilder(
      column: $table.vitalId, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get measurementTime => $composableBuilder(
      column: $table.measurementTime,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get temperature => $composableBuilder(
      column: $table.temperature, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get heartRate => $composableBuilder(
      column: $table.heartRate, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get systolicBp => $composableBuilder(
      column: $table.systolicBp, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get diastolicBp => $composableBuilder(
      column: $table.diastolicBp, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get respiratoryRate => $composableBuilder(
      column: $table.respiratoryRate,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get oxygenSaturation => $composableBuilder(
      column: $table.oxygenSaturation,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get measuredBy => $composableBuilder(
      column: $table.measuredBy, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get notes => $composableBuilder(
      column: $table.notes, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lamportTimestamp => $composableBuilder(
      column: $table.lamportTimestamp,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get originDeviceId => $composableBuilder(
      column: $table.originDeviceId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get isDeleted => $composableBuilder(
      column: $table.isDeleted, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get rowLeafHash => $composableBuilder(
      column: $table.rowLeafHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get syncedAt => $composableBuilder(
      column: $table.syncedAt, builder: (column) => ColumnFilters(column));

  $$PatientsTableFilterComposer get patientId {
    final $$PatientsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.patientId,
        referencedTable: $db.patients,
        getReferencedColumn: (t) => t.patientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$PatientsTableFilterComposer(
              $db: $db,
              $table: $db.patients,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  $$VitalSignsTableFilterComposer get correctsVitalId {
    final $$VitalSignsTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.correctsVitalId,
        referencedTable: $db.vitalSigns,
        getReferencedColumn: (t) => t.vitalId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$VitalSignsTableFilterComposer(
              $db: $db,
              $table: $db.vitalSigns,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$VitalSignsTableOrderingComposer
    extends Composer<_$AppDatabase, $VitalSignsTable> {
  $$VitalSignsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get vitalId => $composableBuilder(
      column: $table.vitalId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get measurementTime => $composableBuilder(
      column: $table.measurementTime,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get temperature => $composableBuilder(
      column: $table.temperature, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get heartRate => $composableBuilder(
      column: $table.heartRate, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get systolicBp => $composableBuilder(
      column: $table.systolicBp, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get diastolicBp => $composableBuilder(
      column: $table.diastolicBp, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get respiratoryRate => $composableBuilder(
      column: $table.respiratoryRate,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get oxygenSaturation => $composableBuilder(
      column: $table.oxygenSaturation,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get measuredBy => $composableBuilder(
      column: $table.measuredBy, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get notes => $composableBuilder(
      column: $table.notes, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lamportTimestamp => $composableBuilder(
      column: $table.lamportTimestamp,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
      column: $table.originDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get isDeleted => $composableBuilder(
      column: $table.isDeleted, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get rowLeafHash => $composableBuilder(
      column: $table.rowLeafHash, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get syncedAt => $composableBuilder(
      column: $table.syncedAt, builder: (column) => ColumnOrderings(column));

  $$PatientsTableOrderingComposer get patientId {
    final $$PatientsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.patientId,
        referencedTable: $db.patients,
        getReferencedColumn: (t) => t.patientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$PatientsTableOrderingComposer(
              $db: $db,
              $table: $db.patients,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  $$VitalSignsTableOrderingComposer get correctsVitalId {
    final $$VitalSignsTableOrderingComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.correctsVitalId,
        referencedTable: $db.vitalSigns,
        getReferencedColumn: (t) => t.vitalId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$VitalSignsTableOrderingComposer(
              $db: $db,
              $table: $db.vitalSigns,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$VitalSignsTableAnnotationComposer
    extends Composer<_$AppDatabase, $VitalSignsTable> {
  $$VitalSignsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get vitalId =>
      $composableBuilder(column: $table.vitalId, builder: (column) => column);

  GeneratedColumn<DateTime> get measurementTime => $composableBuilder(
      column: $table.measurementTime, builder: (column) => column);

  GeneratedColumn<double> get temperature => $composableBuilder(
      column: $table.temperature, builder: (column) => column);

  GeneratedColumn<int> get heartRate =>
      $composableBuilder(column: $table.heartRate, builder: (column) => column);

  GeneratedColumn<int> get systolicBp => $composableBuilder(
      column: $table.systolicBp, builder: (column) => column);

  GeneratedColumn<int> get diastolicBp => $composableBuilder(
      column: $table.diastolicBp, builder: (column) => column);

  GeneratedColumn<int> get respiratoryRate => $composableBuilder(
      column: $table.respiratoryRate, builder: (column) => column);

  GeneratedColumn<int> get oxygenSaturation => $composableBuilder(
      column: $table.oxygenSaturation, builder: (column) => column);

  GeneratedColumn<String> get measuredBy => $composableBuilder(
      column: $table.measuredBy, builder: (column) => column);

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<int> get lamportTimestamp => $composableBuilder(
      column: $table.lamportTimestamp, builder: (column) => column);

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
      column: $table.originDeviceId, builder: (column) => column);

  GeneratedColumn<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId, builder: (column) => column);

  GeneratedColumn<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt, builder: (column) => column);

  GeneratedColumn<bool> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get rowLeafHash => $composableBuilder(
      column: $table.rowLeafHash, builder: (column) => column);

  GeneratedColumn<DateTime> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  $$PatientsTableAnnotationComposer get patientId {
    final $$PatientsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.patientId,
        referencedTable: $db.patients,
        getReferencedColumn: (t) => t.patientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$PatientsTableAnnotationComposer(
              $db: $db,
              $table: $db.patients,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }

  $$VitalSignsTableAnnotationComposer get correctsVitalId {
    final $$VitalSignsTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.correctsVitalId,
        referencedTable: $db.vitalSigns,
        getReferencedColumn: (t) => t.vitalId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$VitalSignsTableAnnotationComposer(
              $db: $db,
              $table: $db.vitalSigns,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return composer;
  }
}

class $$VitalSignsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $VitalSignsTable,
    VitalSign,
    $$VitalSignsTableFilterComposer,
    $$VitalSignsTableOrderingComposer,
    $$VitalSignsTableAnnotationComposer,
    $$VitalSignsTableCreateCompanionBuilder,
    $$VitalSignsTableUpdateCompanionBuilder,
    (VitalSign, $$VitalSignsTableReferences),
    VitalSign,
    PrefetchHooks Function({bool patientId, bool correctsVitalId})> {
  $$VitalSignsTableTableManager(_$AppDatabase db, $VitalSignsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$VitalSignsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$VitalSignsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$VitalSignsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> vitalId = const Value.absent(),
            Value<String> patientId = const Value.absent(),
            Value<DateTime> measurementTime = const Value.absent(),
            Value<double?> temperature = const Value.absent(),
            Value<int?> heartRate = const Value.absent(),
            Value<int?> systolicBp = const Value.absent(),
            Value<int?> diastolicBp = const Value.absent(),
            Value<int?> respiratoryRate = const Value.absent(),
            Value<int?> oxygenSaturation = const Value.absent(),
            Value<String> measuredBy = const Value.absent(),
            Value<String?> notes = const Value.absent(),
            Value<int> lamportTimestamp = const Value.absent(),
            Value<String> originDeviceId = const Value.absent(),
            Value<String> lastModifiedDeviceId = const Value.absent(),
            Value<DateTime> lastModifiedAt = const Value.absent(),
            Value<bool> isDeleted = const Value.absent(),
            Value<String?> rowLeafHash = const Value.absent(),
            Value<String?> correctsVitalId = const Value.absent(),
            Value<DateTime?> syncedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              VitalSignsCompanion(
            vitalId: vitalId,
            patientId: patientId,
            measurementTime: measurementTime,
            temperature: temperature,
            heartRate: heartRate,
            systolicBp: systolicBp,
            diastolicBp: diastolicBp,
            respiratoryRate: respiratoryRate,
            oxygenSaturation: oxygenSaturation,
            measuredBy: measuredBy,
            notes: notes,
            lamportTimestamp: lamportTimestamp,
            originDeviceId: originDeviceId,
            lastModifiedDeviceId: lastModifiedDeviceId,
            lastModifiedAt: lastModifiedAt,
            isDeleted: isDeleted,
            rowLeafHash: rowLeafHash,
            correctsVitalId: correctsVitalId,
            syncedAt: syncedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String vitalId,
            required String patientId,
            required DateTime measurementTime,
            Value<double?> temperature = const Value.absent(),
            Value<int?> heartRate = const Value.absent(),
            Value<int?> systolicBp = const Value.absent(),
            Value<int?> diastolicBp = const Value.absent(),
            Value<int?> respiratoryRate = const Value.absent(),
            Value<int?> oxygenSaturation = const Value.absent(),
            required String measuredBy,
            Value<String?> notes = const Value.absent(),
            required int lamportTimestamp,
            required String originDeviceId,
            required String lastModifiedDeviceId,
            required DateTime lastModifiedAt,
            Value<bool> isDeleted = const Value.absent(),
            Value<String?> rowLeafHash = const Value.absent(),
            Value<String?> correctsVitalId = const Value.absent(),
            Value<DateTime?> syncedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              VitalSignsCompanion.insert(
            vitalId: vitalId,
            patientId: patientId,
            measurementTime: measurementTime,
            temperature: temperature,
            heartRate: heartRate,
            systolicBp: systolicBp,
            diastolicBp: diastolicBp,
            respiratoryRate: respiratoryRate,
            oxygenSaturation: oxygenSaturation,
            measuredBy: measuredBy,
            notes: notes,
            lamportTimestamp: lamportTimestamp,
            originDeviceId: originDeviceId,
            lastModifiedDeviceId: lastModifiedDeviceId,
            lastModifiedAt: lastModifiedAt,
            isDeleted: isDeleted,
            rowLeafHash: rowLeafHash,
            correctsVitalId: correctsVitalId,
            syncedAt: syncedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable(table),
                    $$VitalSignsTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: (
              {patientId = false, correctsVitalId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins: <
                  T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic>>(state) {
                if (patientId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.patientId,
                    referencedTable:
                        $$VitalSignsTableReferences._patientIdTable(db),
                    referencedColumn: $$VitalSignsTableReferences
                        ._patientIdTable(db)
                        .patientId,
                  ) as T;
                }
                if (correctsVitalId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.correctsVitalId,
                    referencedTable:
                        $$VitalSignsTableReferences._correctsVitalIdTable(db),
                    referencedColumn: $$VitalSignsTableReferences
                        ._correctsVitalIdTable(db)
                        .vitalId,
                  ) as T;
                }

                return state;
              },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ));
}

typedef $$VitalSignsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $VitalSignsTable,
    VitalSign,
    $$VitalSignsTableFilterComposer,
    $$VitalSignsTableOrderingComposer,
    $$VitalSignsTableAnnotationComposer,
    $$VitalSignsTableCreateCompanionBuilder,
    $$VitalSignsTableUpdateCompanionBuilder,
    (VitalSign, $$VitalSignsTableReferences),
    VitalSign,
    PrefetchHooks Function({bool patientId, bool correctsVitalId})>;
typedef $$DeviceMetadataTableTableCreateCompanionBuilder
    = DeviceMetadataTableCompanion Function({
  required String deviceId,
  required String deviceName,
  Value<int> lamportClock,
  Value<DateTime?> lastSyncTime,
  required String deviceType,
  required DateTime firstSeenAt,
  Value<String> lastAckedLamportPerPeer,
  Value<bool> showConflictToasts,
  Value<int> rowid,
});
typedef $$DeviceMetadataTableTableUpdateCompanionBuilder
    = DeviceMetadataTableCompanion Function({
  Value<String> deviceId,
  Value<String> deviceName,
  Value<int> lamportClock,
  Value<DateTime?> lastSyncTime,
  Value<String> deviceType,
  Value<DateTime> firstSeenAt,
  Value<String> lastAckedLamportPerPeer,
  Value<bool> showConflictToasts,
  Value<int> rowid,
});

class $$DeviceMetadataTableTableFilterComposer
    extends Composer<_$AppDatabase, $DeviceMetadataTableTable> {
  $$DeviceMetadataTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get deviceId => $composableBuilder(
      column: $table.deviceId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get deviceName => $composableBuilder(
      column: $table.deviceName, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lamportClock => $composableBuilder(
      column: $table.lamportClock, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get lastSyncTime => $composableBuilder(
      column: $table.lastSyncTime, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get deviceType => $composableBuilder(
      column: $table.deviceType, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get firstSeenAt => $composableBuilder(
      column: $table.firstSeenAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastAckedLamportPerPeer => $composableBuilder(
      column: $table.lastAckedLamportPerPeer,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get showConflictToasts => $composableBuilder(
      column: $table.showConflictToasts,
      builder: (column) => ColumnFilters(column));
}

class $$DeviceMetadataTableTableOrderingComposer
    extends Composer<_$AppDatabase, $DeviceMetadataTableTable> {
  $$DeviceMetadataTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get deviceId => $composableBuilder(
      column: $table.deviceId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get deviceName => $composableBuilder(
      column: $table.deviceName, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lamportClock => $composableBuilder(
      column: $table.lamportClock,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get lastSyncTime => $composableBuilder(
      column: $table.lastSyncTime,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get deviceType => $composableBuilder(
      column: $table.deviceType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get firstSeenAt => $composableBuilder(
      column: $table.firstSeenAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastAckedLamportPerPeer => $composableBuilder(
      column: $table.lastAckedLamportPerPeer,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get showConflictToasts => $composableBuilder(
      column: $table.showConflictToasts,
      builder: (column) => ColumnOrderings(column));
}

class $$DeviceMetadataTableTableAnnotationComposer
    extends Composer<_$AppDatabase, $DeviceMetadataTableTable> {
  $$DeviceMetadataTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get deviceName => $composableBuilder(
      column: $table.deviceName, builder: (column) => column);

  GeneratedColumn<int> get lamportClock => $composableBuilder(
      column: $table.lamportClock, builder: (column) => column);

  GeneratedColumn<DateTime> get lastSyncTime => $composableBuilder(
      column: $table.lastSyncTime, builder: (column) => column);

  GeneratedColumn<String> get deviceType => $composableBuilder(
      column: $table.deviceType, builder: (column) => column);

  GeneratedColumn<DateTime> get firstSeenAt => $composableBuilder(
      column: $table.firstSeenAt, builder: (column) => column);

  GeneratedColumn<String> get lastAckedLamportPerPeer => $composableBuilder(
      column: $table.lastAckedLamportPerPeer, builder: (column) => column);

  GeneratedColumn<bool> get showConflictToasts => $composableBuilder(
      column: $table.showConflictToasts, builder: (column) => column);
}

class $$DeviceMetadataTableTableTableManager extends RootTableManager<
    _$AppDatabase,
    $DeviceMetadataTableTable,
    DeviceMetadataRow,
    $$DeviceMetadataTableTableFilterComposer,
    $$DeviceMetadataTableTableOrderingComposer,
    $$DeviceMetadataTableTableAnnotationComposer,
    $$DeviceMetadataTableTableCreateCompanionBuilder,
    $$DeviceMetadataTableTableUpdateCompanionBuilder,
    (
      DeviceMetadataRow,
      BaseReferences<_$AppDatabase, $DeviceMetadataTableTable,
          DeviceMetadataRow>
    ),
    DeviceMetadataRow,
    PrefetchHooks Function()> {
  $$DeviceMetadataTableTableTableManager(
      _$AppDatabase db, $DeviceMetadataTableTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DeviceMetadataTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DeviceMetadataTableTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DeviceMetadataTableTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> deviceId = const Value.absent(),
            Value<String> deviceName = const Value.absent(),
            Value<int> lamportClock = const Value.absent(),
            Value<DateTime?> lastSyncTime = const Value.absent(),
            Value<String> deviceType = const Value.absent(),
            Value<DateTime> firstSeenAt = const Value.absent(),
            Value<String> lastAckedLamportPerPeer = const Value.absent(),
            Value<bool> showConflictToasts = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              DeviceMetadataTableCompanion(
            deviceId: deviceId,
            deviceName: deviceName,
            lamportClock: lamportClock,
            lastSyncTime: lastSyncTime,
            deviceType: deviceType,
            firstSeenAt: firstSeenAt,
            lastAckedLamportPerPeer: lastAckedLamportPerPeer,
            showConflictToasts: showConflictToasts,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String deviceId,
            required String deviceName,
            Value<int> lamportClock = const Value.absent(),
            Value<DateTime?> lastSyncTime = const Value.absent(),
            required String deviceType,
            required DateTime firstSeenAt,
            Value<String> lastAckedLamportPerPeer = const Value.absent(),
            Value<bool> showConflictToasts = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              DeviceMetadataTableCompanion.insert(
            deviceId: deviceId,
            deviceName: deviceName,
            lamportClock: lamportClock,
            lastSyncTime: lastSyncTime,
            deviceType: deviceType,
            firstSeenAt: firstSeenAt,
            lastAckedLamportPerPeer: lastAckedLamportPerPeer,
            showConflictToasts: showConflictToasts,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$DeviceMetadataTableTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $DeviceMetadataTableTable,
    DeviceMetadataRow,
    $$DeviceMetadataTableTableFilterComposer,
    $$DeviceMetadataTableTableOrderingComposer,
    $$DeviceMetadataTableTableAnnotationComposer,
    $$DeviceMetadataTableTableCreateCompanionBuilder,
    $$DeviceMetadataTableTableUpdateCompanionBuilder,
    (
      DeviceMetadataRow,
      BaseReferences<_$AppDatabase, $DeviceMetadataTableTable,
          DeviceMetadataRow>
    ),
    DeviceMetadataRow,
    PrefetchHooks Function()>;
typedef $$SyncLogsTableCreateCompanionBuilder = SyncLogsCompanion Function({
  Value<int> id,
  required String peerDeviceId,
  required DateTime syncTimestamp,
  required String syncDirection,
  required int recordsSent,
  required int recordsReceived,
  required int conflictsResolved,
  required String syncStatus,
  Value<String?> errorDetails,
  Value<String?> metadata,
});
typedef $$SyncLogsTableUpdateCompanionBuilder = SyncLogsCompanion Function({
  Value<int> id,
  Value<String> peerDeviceId,
  Value<DateTime> syncTimestamp,
  Value<String> syncDirection,
  Value<int> recordsSent,
  Value<int> recordsReceived,
  Value<int> conflictsResolved,
  Value<String> syncStatus,
  Value<String?> errorDetails,
  Value<String?> metadata,
});

class $$SyncLogsTableFilterComposer
    extends Composer<_$AppDatabase, $SyncLogsTable> {
  $$SyncLogsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get peerDeviceId => $composableBuilder(
      column: $table.peerDeviceId, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get syncTimestamp => $composableBuilder(
      column: $table.syncTimestamp, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get syncDirection => $composableBuilder(
      column: $table.syncDirection, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get recordsSent => $composableBuilder(
      column: $table.recordsSent, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get recordsReceived => $composableBuilder(
      column: $table.recordsReceived,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get conflictsResolved => $composableBuilder(
      column: $table.conflictsResolved,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get errorDetails => $composableBuilder(
      column: $table.errorDetails, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get metadata => $composableBuilder(
      column: $table.metadata, builder: (column) => ColumnFilters(column));
}

class $$SyncLogsTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncLogsTable> {
  $$SyncLogsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get peerDeviceId => $composableBuilder(
      column: $table.peerDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get syncTimestamp => $composableBuilder(
      column: $table.syncTimestamp,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get syncDirection => $composableBuilder(
      column: $table.syncDirection,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get recordsSent => $composableBuilder(
      column: $table.recordsSent, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get recordsReceived => $composableBuilder(
      column: $table.recordsReceived,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get conflictsResolved => $composableBuilder(
      column: $table.conflictsResolved,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get errorDetails => $composableBuilder(
      column: $table.errorDetails,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get metadata => $composableBuilder(
      column: $table.metadata, builder: (column) => ColumnOrderings(column));
}

class $$SyncLogsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncLogsTable> {
  $$SyncLogsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get peerDeviceId => $composableBuilder(
      column: $table.peerDeviceId, builder: (column) => column);

  GeneratedColumn<DateTime> get syncTimestamp => $composableBuilder(
      column: $table.syncTimestamp, builder: (column) => column);

  GeneratedColumn<String> get syncDirection => $composableBuilder(
      column: $table.syncDirection, builder: (column) => column);

  GeneratedColumn<int> get recordsSent => $composableBuilder(
      column: $table.recordsSent, builder: (column) => column);

  GeneratedColumn<int> get recordsReceived => $composableBuilder(
      column: $table.recordsReceived, builder: (column) => column);

  GeneratedColumn<int> get conflictsResolved => $composableBuilder(
      column: $table.conflictsResolved, builder: (column) => column);

  GeneratedColumn<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => column);

  GeneratedColumn<String> get errorDetails => $composableBuilder(
      column: $table.errorDetails, builder: (column) => column);

  GeneratedColumn<String> get metadata =>
      $composableBuilder(column: $table.metadata, builder: (column) => column);
}

class $$SyncLogsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $SyncLogsTable,
    SyncLog,
    $$SyncLogsTableFilterComposer,
    $$SyncLogsTableOrderingComposer,
    $$SyncLogsTableAnnotationComposer,
    $$SyncLogsTableCreateCompanionBuilder,
    $$SyncLogsTableUpdateCompanionBuilder,
    (SyncLog, BaseReferences<_$AppDatabase, $SyncLogsTable, SyncLog>),
    SyncLog,
    PrefetchHooks Function()> {
  $$SyncLogsTableTableManager(_$AppDatabase db, $SyncLogsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncLogsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncLogsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncLogsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<String> peerDeviceId = const Value.absent(),
            Value<DateTime> syncTimestamp = const Value.absent(),
            Value<String> syncDirection = const Value.absent(),
            Value<int> recordsSent = const Value.absent(),
            Value<int> recordsReceived = const Value.absent(),
            Value<int> conflictsResolved = const Value.absent(),
            Value<String> syncStatus = const Value.absent(),
            Value<String?> errorDetails = const Value.absent(),
            Value<String?> metadata = const Value.absent(),
          }) =>
              SyncLogsCompanion(
            id: id,
            peerDeviceId: peerDeviceId,
            syncTimestamp: syncTimestamp,
            syncDirection: syncDirection,
            recordsSent: recordsSent,
            recordsReceived: recordsReceived,
            conflictsResolved: conflictsResolved,
            syncStatus: syncStatus,
            errorDetails: errorDetails,
            metadata: metadata,
          ),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            required String peerDeviceId,
            required DateTime syncTimestamp,
            required String syncDirection,
            required int recordsSent,
            required int recordsReceived,
            required int conflictsResolved,
            required String syncStatus,
            Value<String?> errorDetails = const Value.absent(),
            Value<String?> metadata = const Value.absent(),
          }) =>
              SyncLogsCompanion.insert(
            id: id,
            peerDeviceId: peerDeviceId,
            syncTimestamp: syncTimestamp,
            syncDirection: syncDirection,
            recordsSent: recordsSent,
            recordsReceived: recordsReceived,
            conflictsResolved: conflictsResolved,
            syncStatus: syncStatus,
            errorDetails: errorDetails,
            metadata: metadata,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$SyncLogsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $SyncLogsTable,
    SyncLog,
    $$SyncLogsTableFilterComposer,
    $$SyncLogsTableOrderingComposer,
    $$SyncLogsTableAnnotationComposer,
    $$SyncLogsTableCreateCompanionBuilder,
    $$SyncLogsTableUpdateCompanionBuilder,
    (SyncLog, BaseReferences<_$AppDatabase, $SyncLogsTable, SyncLog>),
    SyncLog,
    PrefetchHooks Function()>;
typedef $$MessageQueueTableCreateCompanionBuilder = MessageQueueCompanion
    Function({
  Value<int> id,
  required String messageId,
  required String messageType,
  required String payload,
  Value<String?> targetDeviceId,
  Value<int> priority,
  Value<int> retryCount,
  required DateTime createdAt,
  required DateTime nextRetryAt,
  Value<bool> sent,
});
typedef $$MessageQueueTableUpdateCompanionBuilder = MessageQueueCompanion
    Function({
  Value<int> id,
  Value<String> messageId,
  Value<String> messageType,
  Value<String> payload,
  Value<String?> targetDeviceId,
  Value<int> priority,
  Value<int> retryCount,
  Value<DateTime> createdAt,
  Value<DateTime> nextRetryAt,
  Value<bool> sent,
});

class $$MessageQueueTableFilterComposer
    extends Composer<_$AppDatabase, $MessageQueueTable> {
  $$MessageQueueTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get messageId => $composableBuilder(
      column: $table.messageId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get messageType => $composableBuilder(
      column: $table.messageType, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get payload => $composableBuilder(
      column: $table.payload, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get targetDeviceId => $composableBuilder(
      column: $table.targetDeviceId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get priority => $composableBuilder(
      column: $table.priority, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get retryCount => $composableBuilder(
      column: $table.retryCount, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get nextRetryAt => $composableBuilder(
      column: $table.nextRetryAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get sent => $composableBuilder(
      column: $table.sent, builder: (column) => ColumnFilters(column));
}

class $$MessageQueueTableOrderingComposer
    extends Composer<_$AppDatabase, $MessageQueueTable> {
  $$MessageQueueTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get messageId => $composableBuilder(
      column: $table.messageId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get messageType => $composableBuilder(
      column: $table.messageType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get payload => $composableBuilder(
      column: $table.payload, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get targetDeviceId => $composableBuilder(
      column: $table.targetDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get priority => $composableBuilder(
      column: $table.priority, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get retryCount => $composableBuilder(
      column: $table.retryCount, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get nextRetryAt => $composableBuilder(
      column: $table.nextRetryAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get sent => $composableBuilder(
      column: $table.sent, builder: (column) => ColumnOrderings(column));
}

class $$MessageQueueTableAnnotationComposer
    extends Composer<_$AppDatabase, $MessageQueueTable> {
  $$MessageQueueTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<String> get messageType => $composableBuilder(
      column: $table.messageType, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<String> get targetDeviceId => $composableBuilder(
      column: $table.targetDeviceId, builder: (column) => column);

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<int> get retryCount => $composableBuilder(
      column: $table.retryCount, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get nextRetryAt => $composableBuilder(
      column: $table.nextRetryAt, builder: (column) => column);

  GeneratedColumn<bool> get sent =>
      $composableBuilder(column: $table.sent, builder: (column) => column);
}

class $$MessageQueueTableTableManager extends RootTableManager<
    _$AppDatabase,
    $MessageQueueTable,
    QueuedMessage,
    $$MessageQueueTableFilterComposer,
    $$MessageQueueTableOrderingComposer,
    $$MessageQueueTableAnnotationComposer,
    $$MessageQueueTableCreateCompanionBuilder,
    $$MessageQueueTableUpdateCompanionBuilder,
    (
      QueuedMessage,
      BaseReferences<_$AppDatabase, $MessageQueueTable, QueuedMessage>
    ),
    QueuedMessage,
    PrefetchHooks Function()> {
  $$MessageQueueTableTableManager(_$AppDatabase db, $MessageQueueTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MessageQueueTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MessageQueueTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MessageQueueTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<String> messageId = const Value.absent(),
            Value<String> messageType = const Value.absent(),
            Value<String> payload = const Value.absent(),
            Value<String?> targetDeviceId = const Value.absent(),
            Value<int> priority = const Value.absent(),
            Value<int> retryCount = const Value.absent(),
            Value<DateTime> createdAt = const Value.absent(),
            Value<DateTime> nextRetryAt = const Value.absent(),
            Value<bool> sent = const Value.absent(),
          }) =>
              MessageQueueCompanion(
            id: id,
            messageId: messageId,
            messageType: messageType,
            payload: payload,
            targetDeviceId: targetDeviceId,
            priority: priority,
            retryCount: retryCount,
            createdAt: createdAt,
            nextRetryAt: nextRetryAt,
            sent: sent,
          ),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            required String messageId,
            required String messageType,
            required String payload,
            Value<String?> targetDeviceId = const Value.absent(),
            Value<int> priority = const Value.absent(),
            Value<int> retryCount = const Value.absent(),
            required DateTime createdAt,
            required DateTime nextRetryAt,
            Value<bool> sent = const Value.absent(),
          }) =>
              MessageQueueCompanion.insert(
            id: id,
            messageId: messageId,
            messageType: messageType,
            payload: payload,
            targetDeviceId: targetDeviceId,
            priority: priority,
            retryCount: retryCount,
            createdAt: createdAt,
            nextRetryAt: nextRetryAt,
            sent: sent,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$MessageQueueTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $MessageQueueTable,
    QueuedMessage,
    $$MessageQueueTableFilterComposer,
    $$MessageQueueTableOrderingComposer,
    $$MessageQueueTableAnnotationComposer,
    $$MessageQueueTableCreateCompanionBuilder,
    $$MessageQueueTableUpdateCompanionBuilder,
    (
      QueuedMessage,
      BaseReferences<_$AppDatabase, $MessageQueueTable, QueuedMessage>
    ),
    QueuedMessage,
    PrefetchHooks Function()>;
typedef $$StaffProfilesTableCreateCompanionBuilder = StaffProfilesCompanion
    Function({
  required String staffId,
  required String name,
  required String role,
  required DateTime createdAt,
  Value<bool> isActive,
  Value<int> rowid,
});
typedef $$StaffProfilesTableUpdateCompanionBuilder = StaffProfilesCompanion
    Function({
  Value<String> staffId,
  Value<String> name,
  Value<String> role,
  Value<DateTime> createdAt,
  Value<bool> isActive,
  Value<int> rowid,
});

class $$StaffProfilesTableFilterComposer
    extends Composer<_$AppDatabase, $StaffProfilesTable> {
  $$StaffProfilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get staffId => $composableBuilder(
      column: $table.staffId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get role => $composableBuilder(
      column: $table.role, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get isActive => $composableBuilder(
      column: $table.isActive, builder: (column) => ColumnFilters(column));
}

class $$StaffProfilesTableOrderingComposer
    extends Composer<_$AppDatabase, $StaffProfilesTable> {
  $$StaffProfilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get staffId => $composableBuilder(
      column: $table.staffId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get role => $composableBuilder(
      column: $table.role, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get isActive => $composableBuilder(
      column: $table.isActive, builder: (column) => ColumnOrderings(column));
}

class $$StaffProfilesTableAnnotationComposer
    extends Composer<_$AppDatabase, $StaffProfilesTable> {
  $$StaffProfilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get staffId =>
      $composableBuilder(column: $table.staffId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<bool> get isActive =>
      $composableBuilder(column: $table.isActive, builder: (column) => column);
}

class $$StaffProfilesTableTableManager extends RootTableManager<
    _$AppDatabase,
    $StaffProfilesTable,
    StaffProfile,
    $$StaffProfilesTableFilterComposer,
    $$StaffProfilesTableOrderingComposer,
    $$StaffProfilesTableAnnotationComposer,
    $$StaffProfilesTableCreateCompanionBuilder,
    $$StaffProfilesTableUpdateCompanionBuilder,
    (
      StaffProfile,
      BaseReferences<_$AppDatabase, $StaffProfilesTable, StaffProfile>
    ),
    StaffProfile,
    PrefetchHooks Function()> {
  $$StaffProfilesTableTableManager(_$AppDatabase db, $StaffProfilesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StaffProfilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StaffProfilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StaffProfilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> staffId = const Value.absent(),
            Value<String> name = const Value.absent(),
            Value<String> role = const Value.absent(),
            Value<DateTime> createdAt = const Value.absent(),
            Value<bool> isActive = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StaffProfilesCompanion(
            staffId: staffId,
            name: name,
            role: role,
            createdAt: createdAt,
            isActive: isActive,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String staffId,
            required String name,
            required String role,
            required DateTime createdAt,
            Value<bool> isActive = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StaffProfilesCompanion.insert(
            staffId: staffId,
            name: name,
            role: role,
            createdAt: createdAt,
            isActive: isActive,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$StaffProfilesTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $StaffProfilesTable,
    StaffProfile,
    $$StaffProfilesTableFilterComposer,
    $$StaffProfilesTableOrderingComposer,
    $$StaffProfilesTableAnnotationComposer,
    $$StaffProfilesTableCreateCompanionBuilder,
    $$StaffProfilesTableUpdateCompanionBuilder,
    (
      StaffProfile,
      BaseReferences<_$AppDatabase, $StaffProfilesTable, StaffProfile>
    ),
    StaffProfile,
    PrefetchHooks Function()>;
typedef $$ConflictBranchesTableCreateCompanionBuilder
    = ConflictBranchesCompanion Function({
  required String id,
  required String rowId,
  required String sourceTable,
  required int lamport,
  required int parentLamport,
  required String parentRowHash,
  required String rowHash,
  required String lastModifiedDeviceId,
  required DateTime lastModifiedAt,
  Value<bool> isDeleted,
  required String payloadJson,
  required DateTime observedAt,
  Value<int> rowid,
});
typedef $$ConflictBranchesTableUpdateCompanionBuilder
    = ConflictBranchesCompanion Function({
  Value<String> id,
  Value<String> rowId,
  Value<String> sourceTable,
  Value<int> lamport,
  Value<int> parentLamport,
  Value<String> parentRowHash,
  Value<String> rowHash,
  Value<String> lastModifiedDeviceId,
  Value<DateTime> lastModifiedAt,
  Value<bool> isDeleted,
  Value<String> payloadJson,
  Value<DateTime> observedAt,
  Value<int> rowid,
});

class $$ConflictBranchesTableFilterComposer
    extends Composer<_$AppDatabase, $ConflictBranchesTable> {
  $$ConflictBranchesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get rowId => $composableBuilder(
      column: $table.rowId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sourceTable => $composableBuilder(
      column: $table.sourceTable, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lamport => $composableBuilder(
      column: $table.lamport, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get parentLamport => $composableBuilder(
      column: $table.parentLamport, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get parentRowHash => $composableBuilder(
      column: $table.parentRowHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get rowHash => $composableBuilder(
      column: $table.rowHash, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get isDeleted => $composableBuilder(
      column: $table.isDeleted, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get observedAt => $composableBuilder(
      column: $table.observedAt, builder: (column) => ColumnFilters(column));
}

class $$ConflictBranchesTableOrderingComposer
    extends Composer<_$AppDatabase, $ConflictBranchesTable> {
  $$ConflictBranchesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get rowId => $composableBuilder(
      column: $table.rowId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sourceTable => $composableBuilder(
      column: $table.sourceTable, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lamport => $composableBuilder(
      column: $table.lamport, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get parentLamport => $composableBuilder(
      column: $table.parentLamport,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get parentRowHash => $composableBuilder(
      column: $table.parentRowHash,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get rowHash => $composableBuilder(
      column: $table.rowHash, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get isDeleted => $composableBuilder(
      column: $table.isDeleted, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get observedAt => $composableBuilder(
      column: $table.observedAt, builder: (column) => ColumnOrderings(column));
}

class $$ConflictBranchesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ConflictBranchesTable> {
  $$ConflictBranchesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get rowId =>
      $composableBuilder(column: $table.rowId, builder: (column) => column);

  GeneratedColumn<String> get sourceTable => $composableBuilder(
      column: $table.sourceTable, builder: (column) => column);

  GeneratedColumn<int> get lamport =>
      $composableBuilder(column: $table.lamport, builder: (column) => column);

  GeneratedColumn<int> get parentLamport => $composableBuilder(
      column: $table.parentLamport, builder: (column) => column);

  GeneratedColumn<String> get parentRowHash => $composableBuilder(
      column: $table.parentRowHash, builder: (column) => column);

  GeneratedColumn<String> get rowHash =>
      $composableBuilder(column: $table.rowHash, builder: (column) => column);

  GeneratedColumn<String> get lastModifiedDeviceId => $composableBuilder(
      column: $table.lastModifiedDeviceId, builder: (column) => column);

  GeneratedColumn<DateTime> get lastModifiedAt => $composableBuilder(
      column: $table.lastModifiedAt, builder: (column) => column);

  GeneratedColumn<bool> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => column);

  GeneratedColumn<DateTime> get observedAt => $composableBuilder(
      column: $table.observedAt, builder: (column) => column);
}

class $$ConflictBranchesTableTableManager extends RootTableManager<
    _$AppDatabase,
    $ConflictBranchesTable,
    ConflictBranch,
    $$ConflictBranchesTableFilterComposer,
    $$ConflictBranchesTableOrderingComposer,
    $$ConflictBranchesTableAnnotationComposer,
    $$ConflictBranchesTableCreateCompanionBuilder,
    $$ConflictBranchesTableUpdateCompanionBuilder,
    (
      ConflictBranch,
      BaseReferences<_$AppDatabase, $ConflictBranchesTable, ConflictBranch>
    ),
    ConflictBranch,
    PrefetchHooks Function()> {
  $$ConflictBranchesTableTableManager(
      _$AppDatabase db, $ConflictBranchesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ConflictBranchesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ConflictBranchesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ConflictBranchesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> rowId = const Value.absent(),
            Value<String> sourceTable = const Value.absent(),
            Value<int> lamport = const Value.absent(),
            Value<int> parentLamport = const Value.absent(),
            Value<String> parentRowHash = const Value.absent(),
            Value<String> rowHash = const Value.absent(),
            Value<String> lastModifiedDeviceId = const Value.absent(),
            Value<DateTime> lastModifiedAt = const Value.absent(),
            Value<bool> isDeleted = const Value.absent(),
            Value<String> payloadJson = const Value.absent(),
            Value<DateTime> observedAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              ConflictBranchesCompanion(
            id: id,
            rowId: rowId,
            sourceTable: sourceTable,
            lamport: lamport,
            parentLamport: parentLamport,
            parentRowHash: parentRowHash,
            rowHash: rowHash,
            lastModifiedDeviceId: lastModifiedDeviceId,
            lastModifiedAt: lastModifiedAt,
            isDeleted: isDeleted,
            payloadJson: payloadJson,
            observedAt: observedAt,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String rowId,
            required String sourceTable,
            required int lamport,
            required int parentLamport,
            required String parentRowHash,
            required String rowHash,
            required String lastModifiedDeviceId,
            required DateTime lastModifiedAt,
            Value<bool> isDeleted = const Value.absent(),
            required String payloadJson,
            required DateTime observedAt,
            Value<int> rowid = const Value.absent(),
          }) =>
              ConflictBranchesCompanion.insert(
            id: id,
            rowId: rowId,
            sourceTable: sourceTable,
            lamport: lamport,
            parentLamport: parentLamport,
            parentRowHash: parentRowHash,
            rowHash: rowHash,
            lastModifiedDeviceId: lastModifiedDeviceId,
            lastModifiedAt: lastModifiedAt,
            isDeleted: isDeleted,
            payloadJson: payloadJson,
            observedAt: observedAt,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$ConflictBranchesTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $ConflictBranchesTable,
    ConflictBranch,
    $$ConflictBranchesTableFilterComposer,
    $$ConflictBranchesTableOrderingComposer,
    $$ConflictBranchesTableAnnotationComposer,
    $$ConflictBranchesTableCreateCompanionBuilder,
    $$ConflictBranchesTableUpdateCompanionBuilder,
    (
      ConflictBranch,
      BaseReferences<_$AppDatabase, $ConflictBranchesTable, ConflictBranch>
    ),
    ConflictBranch,
    PrefetchHooks Function()>;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$PatientsTableTableManager get patients =>
      $$PatientsTableTableManager(_db, _db.patients);
  $$MedicalRecordsTableTableManager get medicalRecords =>
      $$MedicalRecordsTableTableManager(_db, _db.medicalRecords);
  $$VitalSignsTableTableManager get vitalSigns =>
      $$VitalSignsTableTableManager(_db, _db.vitalSigns);
  $$DeviceMetadataTableTableTableManager get deviceMetadataTable =>
      $$DeviceMetadataTableTableTableManager(_db, _db.deviceMetadataTable);
  $$SyncLogsTableTableManager get syncLogs =>
      $$SyncLogsTableTableManager(_db, _db.syncLogs);
  $$MessageQueueTableTableManager get messageQueue =>
      $$MessageQueueTableTableManager(_db, _db.messageQueue);
  $$StaffProfilesTableTableManager get staffProfiles =>
      $$StaffProfilesTableTableManager(_db, _db.staffProfiles);
  $$ConflictBranchesTableTableManager get conflictBranches =>
      $$ConflictBranchesTableTableManager(_db, _db.conflictBranches);
}
