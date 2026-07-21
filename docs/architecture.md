# HMS Offline - System Architecture & Data Flow

> Offline-first hospital management system for humanitarian crisis zones.
> BLE mesh networking with SQLite/Drift local storage.
> Parent-match conflict detection with manual field-level merge;
> digest-driven anti-entropy reconciled by manifest set-diff.
> (The original Last-Write-Wins design was superseded — see
> `sync-design-evolution.md` §8 and §11 for the evolution.)

---

## 1. System Overview

```
                         HUMANITARIAN FIELD SITE
    ================================================================

    Floor 3      [Phone C]                    [Phone D]
                      |                             |
                      BLE                          BLE
                      |                             |
                 [ESP32 Node 2] ----BLE---- [ESP32 Node 3]
                      |
                      BLE (multi-hop)
                      |
    Floor 1      [ESP32 Node 1]
                   /        \
                 BLE        BLE
                /              \
          [Phone A]        [Phone B]


    Legend:
    [Phone X]       = Flutter app (iOS/Android) — stores patient data locally
    [ESP32 Node X]  = Store-and-forward relay — routes messages, no patient data storage
    ----BLE----     = Bluetooth Low Energy connection (~10m range)
```

Each phone is fully autonomous: it stores all patient data in a local SQLite
database and operates without any central server. Phones sync by connecting to
ESP32 relay peripherals; relay-to-relay BLE links extend that path across the
site. Direct phone-to-phone BLE is not implemented (see §4.2).

---

## 2. Component Architecture

```mermaid
graph TB
    subgraph "Flutter Mobile App"
        UI["UI Layer<br/>Screens + Widgets"]
        BLoC["BLoC Layer<br/>PatientBloc, VitalBloc,<br/>RecordBloc, SyncBloc"]
        Repo["Repository Layer<br/>PatientRepo, VitalRepo,<br/>RecordRepo, SyncRepo"]
        DB["Drift Database<br/>SQLite — 8 tables"]

        subgraph "Sync Stack"
            SE["SyncEngine<br/>Orchestrates sync protocol"]
            CR["Conflict detection (parent-match)<br/>+ manual field-level merge"]
            LC["LamportClockService<br/>Logical clock for causality"]
            ST["SyncTransport<br/>(abstract interface)"]
        end

        BT["BleTransport<br/>flutter_reactive_ble"]
    end

    subgraph "ESP32 Mesh Node"
        BLE_S["NimBLE GATT Server<br/>Advertise + Accept connections"]
        MR["MessageRouter<br/>Forward, queue, dedup"]
        MQ["MessageQueue<br/>FIFO, 50 items, 5min TTL"]
        DC["DeduplicationCache<br/>Ring buffer, 512 IDs"]
        ND["NodeDiscovery<br/>(multi-hop only)"]
    end

    UI --> BLoC
    BLoC --> Repo
    Repo --> DB
    BLoC --> SE
    SE --> CR
    SE --> LC
    SE --> ST
    ST --> BT
    BT -.->|BLE| BLE_S
    BLE_S --> MR
    MR --> MQ
    MR --> DC
    MR -.->|BLE multi-hop| ND
```

---

## 3. Database Schema

Current schema version is **v9**. The schema evolved across the
conflict-resilience and local measurement work; the migration history
is in `lib/data/database/app_database.dart::MigrationStrategy` and
the per-step rationale lives in `docs/sync-design-evolution.md`.

```mermaid
erDiagram
    Patients {
        text patientId PK
        text firstName
        text lastName
        datetime dateOfBirth
        text gender
        text phoneNumber
        text emergencyContact
        text bloodType
        text allergies
        text chronicConditions
        text admissionNotes
        datetime registrationDate
        text currentWard
        text assignedDoctor
        int lamportTimestamp
        text originDeviceId
        text lastModifiedDeviceId
        datetime lastModifiedAt
        bool isDeleted
        int parentLamport "Phase A — null on creates"
        text parentRowHash "Phase A — null on creates"
        text rowLeafHash "Phase A — cached Merkle leaf"
        bool conflictPending "Phase A — denormalised flag"
        datetime syncedAt "v9 — local first inbound persistence"
    }

    VitalSigns {
        text vitalId PK
        text patientId FK
        datetime measurementTime
        real temperature
        int heartRate
        int systolicBp
        int diastolicBp
        int respiratoryRate
        int oxygenSaturation
        text measuredBy
        text notes
        int lamportTimestamp
        text originDeviceId
        text lastModifiedDeviceId
        datetime lastModifiedAt
        bool isDeleted
        text rowLeafHash "Phase A — cached Merkle leaf"
        text correctsVitalId FK "Phase A — G-Set correction ref"
        datetime syncedAt "v9 — local first inbound persistence"
    }

    MedicalRecords {
        text recordId PK
        text patientId FK
        datetime recordDate
        text recordType
        text recordData
        text recordedBy
        text recordedByRole
        text severity
        text status
        int lamportTimestamp
        text originDeviceId
        text lastModifiedDeviceId
        datetime lastModifiedAt
        bool isDeleted
        int parentLamport "Phase A — null on creates"
        text parentRowHash "Phase A — null on creates"
        text rowLeafHash "Phase A — cached Merkle leaf"
        bool conflictPending "Phase A — denormalised flag"
        datetime syncedAt "v9 — local first inbound persistence"
    }

    ConflictBranches {
        text id PK "Phase A — new in v7"
        text rowId
        text tableName
        int lamport
        int parentLamport
        text parentRowHash
        text rowHash
        text lastModifiedDeviceId
        datetime lastModifiedAt
        bool isDeleted
        text payloadJson
        datetime observedAt
    }

    DeviceMetadata {
        text deviceId PK
        text deviceName
        text deviceType
        int lamportClock
        text lastAckedLamportPerPeer "v2 — per-peer watermark hint"
        datetime lastSyncTime
        datetime firstSeenAt
        bool showConflictToasts "Phase B v8 — toast preference"
    }

    SyncLogs {
        int id PK
        text peerDeviceId
        text direction
        int recordsSent
        int recordsReceived
        int conflictsResolved
        text status
        text errorDetails
        text metadata "v3 — JSON sidecar"
        datetime syncedAt
    }

    MessageQueue {
        int id PK
        text messageType
        text targetDeviceId
        text payload
        int priority
        int retryCount
        text status
        datetime createdAt
    }

    StaffProfiles {
        text staffId PK
        text name
        text role
        datetime createdAt
        bool isActive
    }

    Patients ||--o{ VitalSigns : "has"
    Patients ||--o{ MedicalRecords : "has"
    Patients ||--o{ ConflictBranches : "branched by row_id"
    MedicalRecords ||--o{ ConflictBranches : "branched by row_id"
    VitalSigns ||--o{ VitalSigns : "corrected by corrects_vital_id"
```

### Per-table sync metadata

Every mutable syncable row (`Patients`, `MedicalRecords`) carries:

- `lamportTimestamp` — logical clock value at time of last write.
- `originDeviceId` — device that first created this row.
- `lastModifiedDeviceId` / `lastModifiedAt` — provenance for the
  conflict UI.
- `isDeleted` — soft-delete flag.
- `parentLamport` + `parentRowHash` (Phase A) — the version the editor
  was looking at when they pressed save. Null on creates. Used by
  `SyncEngine.processDataUpdate` to fast-forward (parents match) or
  raise a conflict branch (parents differ). See
  `docs/conflict-resilience-design.md` §4 for the
  semantics.
- `rowLeafHash` (Phase A) — SHA-128 of the row's content + lamport +
  is_deleted. Maintained transactionally on every write so
  `MerkleTreeBuilder` can read it directly. Nullable to allow the
  migration of pre-existing rows to defer recomputation until next
  write.
- `conflictPending` (Phase A) — denormalised cache of
  `EXISTS(conflict_branches WHERE row_id = …)`, kept in sync by
  `ConflictQueueService` and the periodic
  `ConflictReconciler`.

`VitalSigns` does **not** carry `parentLamport` / `parentRowHash` /
`conflictPending`. Vitals are an immutable G-Set: any inbound write
on an existing `vital_id` is rejected, and corrections go through a
new row whose `correctsVitalId` FK points at the row being corrected.

All three syncable tables carry nullable `syncedAt` metadata added in
schema v9. It records the local wall-clock time when this device first
persists an inbound row; locally created rows remain null. The value is
device-local, immutable after first arrival, and excluded from content and
Merkle hashes so peers cannot diverge merely because they observed a row at
different times. It supports manual convergence-latency measurement from
`lastModifiedAt` to `syncedAt`.

The `version` column that existed in the v0–v6 schema was dropped in
legacy-field cleanup — no consumer read it and the parent-match
columns replace the role it was hand-waved into filling.

### `conflict_branches` (new in v7)

When an inbound `data_update` cannot fast-forward, the incoming row
is preserved in `conflict_branches` rather than overwriting the
local row. The conflict resolution modal reads from this table to
render every branch side-by-side. On user resolution,
`ConflictResolutionService` writes a single merged row and clears
every branch for that `(table_name, row_id)` pair atomically.

---

## 4. BLE Sync Protocol

### 4.1 Phone-to-ESP32 (Relay Mode)

```mermaid
sequenceDiagram
    participant A as Phone A
    participant ESP as ESP32 Relay
    participant B as Phone B

    Note over A,B: Phone A connects to ESP32
    A->>ESP: BLE Connect
    A->>ESP: Read DEVICE_INFO char
    ESP-->>A: {"deviceType":"esp32_relay",...}

    Note over A,ESP: Phone A sends sync request
    A->>ESP: SYNC_REQUEST {lastSyncTime, deviceId}
    ESP-->>A: Flush queued messages (if any)
    ESP-->>A: ACK

    Note over A,ESP: Phone A sends local delta
    A->>ESP: DATA_UPDATE {dataType:"patients", records:[...]}
    ESP->>ESP: Dedup check + TTL check
    ESP->>ESP: Enqueue for offline phones
    ESP-->>B: Forward to connected Phone B
    ESP-->>A: ACK

    A->>ESP: DATA_UPDATE {dataType:"vital_signs", records:[...]}
    ESP->>ESP: Dedup + Queue + Forward
    ESP-->>B: Forward
    ESP-->>A: ACK

    Note over B,ESP: Phone B connects later
    B->>ESP: BLE Connect
    B->>ESP: SYNC_REQUEST
    ESP-->>B: Flush ALL queued messages
    ESP-->>B: ACK
    B->>ESP: DATA_UPDATE (B's local changes)
    ESP-->>A: Forward to Phone A (if connected)
    ESP-->>B: ACK
```

### 4.2 Phone-to-Phone (Direct P2P) — **deferred, not implemented**

Phone-to-phone direct mode was scoped at design time but is **not in
the current build**. The phone-side BLE stack
(`flutter_reactive_ble`) is central-mode only — it can scan and
connect *to* a peripheral but cannot advertise as one. The system
therefore relies on an ESP32 relay as the BLE peripheral that both
phones connect to. `PeerDeviceInfo` is constructed inline at
`sync_engine.dart` with `deviceType = ESP32 (assumed)` rather than
read from a `readDeviceInfo` characteristic, because the iOS/Android
BLE stacks were observed to return cached garbage for that read
during prototyping. There is no direct phone-to-phone sequence in the
shipped system: all phone sync follows §4.1 through an ESP32 relay.
Adding peripheral-mode phone support would require a new native or
platform implementation and is outside this repository's current
scope.

### 4.3 Multi-Hop Relay (ESP32 Mesh)

```mermaid
sequenceDiagram
    participant A as Phone A
    participant N1 as ESP32 Node 1
    participant N2 as ESP32 Node 2
    participant B as Phone B

    Note over A,B: Phone A near Node 1, Phone B near Node 2

    A->>N1: DATA_UPDATE {ttl=5, hopCount=0}
    N1->>N1: Dedup + Queue
    N1->>N2: Forward {ttl=4, hopCount=1}
    N2->>N2: Dedup + Queue
    N2->>B: Forward {ttl=4, hopCount=1}

    Note over N1,N2: TTL decremented at each hop<br/>Message dropped if TTL reaches 0
```

---

## 5. Conflict Resolution

The system replaces row-level Last-Writer-Wins with **parent-match
conflict detection**. The full design rationale is in
`docs/conflict-resilience-design.md`; this section
captures the production flow as it exists in code.

### 5.1 Inbound `data_update` decision tree

```mermaid
flowchart TD
    START["Inbound data_update"] --> DEDUP{messageId in<br/>recent LRU?}
    DEDUP -->|Yes| SKIP1["Drop silently<br/>Bug A — Phase E"]
    DEDUP -->|No| TICK["Update Lamport clock<br/>tick = max(local, sender) + 1"]

    TICK --> LOOKUP{Local row<br/>exists?}
    LOOKUP -->|No, and<br/>table = patients<br/>or medical_records| INSERT["INSERT — G-Set on create"]
    LOOKUP -->|No, and<br/>table = vital_signs| INSERT
    LOOKUP -->|Yes, and<br/>table = vital_signs| REJECT["Reject — vital is immutable<br/>(Bug: malformed write)"]
    LOOKUP -->|Yes, mutable table| STRUCT{Same lamport AND<br/>same content hash AND<br/>same isDeleted?}

    STRUCT -->|Yes| SKIP2["Skip silently<br/>Bug D — Phase E"]
    STRUCT -->|No| PARENT{parent_lamport == local.lamport<br/>AND parent_row_hash == local.row_hash?}

    PARENT -->|Yes| FF["Fast-forward<br/>UPDATE row"]
    PARENT -->|No| SENTINEL{parent_row_hash ==<br/>sentinelHash(local + local_branches)?}

    SENTINEL -->|Yes| RESOLVED["Adopt remote's resolution<br/>Clear conflict_branches<br/>Set conflict_pending = false"]
    SENTINEL -->|No| BRANCH["Append to conflict_branches<br/>Set conflict_pending = true<br/>Fire ConflictRaised event"]

    INSERT --> DONE["Done"]
    REJECT --> DONE
    SKIP1 --> DONE
    SKIP2 --> DONE
    FF --> DONE
    RESOLVED --> DONE
    BRANCH --> DONE

    style SKIP1 fill:#95a5a6,color:#fff
    style SKIP2 fill:#95a5a6,color:#fff
    style REJECT fill:#95a5a6,color:#fff
    style FF fill:#27ae60,color:#fff
    style RESOLVED fill:#27ae60,color:#fff
    style INSERT fill:#3498db,color:#fff
    style BRANCH fill:#e74c3c,color:#fff
```

The receiver-side guards (`SKIP1`, `SKIP2`, `REJECT`) are
defence-in-depth: each enforces a layer-local invariant that holds
regardless of how the network behaves. The conflict-resolution path
(`BRANCH`) is the only one that surfaces user-visible work.

### 5.2 Manual resolution flow

When a row enters `conflict_branches` the
`ConflictResolutionScreen` reads every branch alongside the local
row, presents each field side-by-side as cards, lets the user pick
per-field, and writes a single merged row through
`ConflictResolutionService`:

```mermaid
flowchart LR
    MODAL["ConflictResolutionScreen"] --> PICK["User picks per-field<br/>via card taps"]
    PICK --> ASSEMBLE["Assemble merged row"]
    ASSEMBLE --> SERVICE["ConflictResolutionService<br/>.resolvePatient(merged)"]
    SERVICE --> TXN["Transaction:"]
    TXN --> UPSERT["UPSERT merged row<br/>with sentinel parent_row_hash<br/>= sentinelHash(local + all branches)"]
    TXN --> CLEAR["DELETE conflict_branches<br/>WHERE table = ? AND row_id = ?"]
    TXN --> FLAG["UPDATE row SET<br/>conflict_pending = false"]
    UPSERT --> PROPAGATE["Outbound data_update<br/>via the normal sync loop"]
    PROPAGATE --> PEER["Remote peer's SENTINEL<br/>check matches → clears<br/>their conflict_branches too"]
```

The sentinel `parent_row_hash` is the bridge that lets a manual
resolution close conflicts on **other** devices automatically. A
peer that holds the same branch set computes the same sentinel and
recognises the resolution; it adopts the merged row silently and
clears its own `conflict_branches`. See
`docs/conflict-resilience-design.md` §7 for the formal
invariant.

### 5.3 Lamport Clock Rules

```mermaid
flowchart LR
    subgraph "On local event (create/edit/delete)"
        TICK["clock = clock + 1<br/>Attach clock to record"]
    end

    subgraph "On receiving remote message"
        UPDATE["clock = max(clock, remote_clock) + 1"]
    end

    subgraph "Persist"
        SAVE["Save clock to DeviceMetadata<br/>after every change"]
    end

    TICK --> SAVE
    UPDATE --> SAVE
```

Lamport timestamps are still maintained for total-order
auditability, but they are no longer the resolution criterion. The
parent-match check uses Lamport *equality* against the parent
field, not Lamport *order* over conflicting writes.

---

## 6. ESP32 Node Internal Architecture

```mermaid
flowchart TB
    subgraph "BLE Layer"
        ADV["Advertise Service UUID"]
        GATT["GATT Server<br/>3 Characteristics"]
        CONN["Connection Callbacks<br/>onConnect / onDisconnect"]
    end

    subgraph "Message Processing"
        BUF["MessageBuffer<br/>Reassemble chunked writes<br/>(512-byte MTU)"]
        PARSE["MessageParser<br/>JSON deserialize<br/>Extract fields"]
    end

    subgraph "Routing Engine"
        ROUTER["MessageRouter"]
        DEDUP["DeduplicationCache<br/>Ring buffer: 512 IDs"]
        QUEUE["MessageQueue<br/>FIFO: 50 items, 5min TTL"]
        RT["RoutingTable<br/>Track phones + peers<br/>by connHandle + deviceId"]
    end

    subgraph "Multi-Hop (mesh build only)"
        DISC["NodeDiscovery<br/>BLE scan for peers"]
        PEER["Peer Connections<br/>NimBLE Client mode"]
    end

    ADV --> CONN
    CONN --> BUF
    BUF -->|Complete JSON| PARSE
    PARSE -->|sync_request| ROUTER
    PARSE -->|data_update| ROUTER
    ROUTER --> DEDUP
    ROUTER --> QUEUE
    ROUTER --> RT
    ROUTER -.->|Forward| PEER
    DISC --> PEER

    GATT -.->|Notify| RT
```

### GATT Service Structure

| Characteristic | UUID suffix | Properties | Purpose |
|---|---|---|---|
| Device Info | `...567891` | READ | Returns `{"deviceId","deviceName","deviceType","lamportClock"}` |
| Data Transfer | `...567892` | WRITE + NOTIFY | All message exchange (sync_request, data_update, ack) |
| Sync Control | `...567893` | WRITE | Reserved for future use |

Service UUID: `a1b2c3d4-e5f6-7890-abcd-ef1234567890`

---

## 7. Flutter App Screen Flow

```mermaid
flowchart TB
    LAUNCH["App Launch"] --> CHECK{StaffProfile<br/>exists?}
    CHECK -->|No| ONBOARD["Onboarding Screen<br/>Name + Role"]
    CHECK -->|Yes| HOME
    ONBOARD -->|Save profile| HOME

    HOME["Home Screen<br/>Patient count, peer count,<br/>last sync, quick actions"]

    HOME --> PATIENTS["Patient List<br/>Search, filter by ward"]
    HOME --> SYNC["Sync Status<br/>BLE scan, device list,<br/>sync history"]
    HOME --> SETTINGS["Settings<br/>Theme, device name,<br/>auto-sync, export"]

    PATIENTS --> ADD_P["Add Patient"]
    PATIENTS --> DETAIL["Patient Detail<br/>4 tabs"]

    DETAIL --> TAB1["Demographics<br/>Edit patient"]
    DETAIL --> TAB2["Medical History<br/>Add record"]
    DETAIL --> TAB3["Vital Signs<br/>Chart + Add vitals"]
    DETAIL --> TAB4["Active Treatments<br/>Filtered records"]

    style ONBOARD fill:#f39c12,color:#fff
    style HOME fill:#3498db,color:#fff
    style SYNC fill:#27ae60,color:#fff
```

---

## 8. Test Suite Architecture

```mermaid
graph TB
    subgraph "Test Runners"
        FT["flutter test<br/>--tags=simulation"]
        CLI["dart run test/mesh_cli.dart<br/>--scenario=X --phones=N"]
    end

    subgraph "Test Scenarios"
        A["A: Convergence<br/>N phones sync,<br/>all get same data"]
        B["B: Conflict<br/>2 phones edit same record,<br/>parent-match raises a branch for manual merge"]
        C["C: Tombstone<br/>Delete beats edit<br/>regardless of Lamport"]
        D["D: Partition Healing<br/>Network split + rejoin,<br/>full reconvergence"]
        E["E: Lamport Ordering<br/>Out-of-order messages<br/>applied correctly"]
        F["F: Scale<br/>20 phones x 50 patients<br/>= 1000 records"]
        G["G: Data Integrity<br/>Post-condition on all<br/>scenarios"]
    end

    subgraph "Test Infrastructure"
        TM["TestMesh<br/>Orchestrator"]
        VP["VirtualPhone (N)<br/>Real SyncEngine +<br/>in-memory Drift DB"]
        MB["MessageBus<br/>Fault injection:<br/>drop, latency, partition"]
        VR["VirtualEsp32Relay<br/>Dart port of ESP32<br/>routing logic"]
        IPT["InProcessTransport<br/>SyncTransport impl<br/>backed by MessageBus"]
    end

    subgraph "Production Code (reused in tests)"
        SE2["SyncEngine"]
        CR2["ConflictResolver"]
        LC2["LamportClockService"]
        DB2["Drift AppDatabase<br/>(in-memory)"]
    end

    FT --> A & B & C & D & E & F
    CLI --> A & B & C & D & E & F
    A & B & C & D & E & F --> G
    A & B & C & D & E & F --> TM
    TM --> VP
    VP --> IPT
    IPT --> MB
    MB --> VR
    VP --> SE2
    VP --> CR2
    VP --> LC2
    VP --> DB2
```

### Test Scenario Data Flow

```mermaid
sequenceDiagram
    participant TM as TestMesh
    participant VP1 as VirtualPhone 1
    participant VP2 as VirtualPhone 2
    participant MB as MessageBus
    participant VR as VirtualEsp32Relay

    Note over TM: Phase 1: Setup
    TM->>VP1: setup() — in-memory DB, clock, repos
    TM->>VP2: setup() — in-memory DB, clock, repos
    TM->>VR: create relay on bus

    Note over TM: Phase 2: Seed
    TM->>VP1: createPatient("Alice")
    TM->>VP2: createPatient("Bob")

    Note over TM: Phase 3: Sync
    TM->>VP1: syncWith("relay")
    VP1->>MB: sendMessage(SYNC_REQUEST)
    MB->>VR: route to relay
    VR->>MB: flush queue to VP1
    VP1->>MB: sendMessage(DATA_UPDATE, patients)
    MB->>VR: route to relay
    VR->>MB: forward to VP2
    MB->>VP2: deliver message
    VP2->>VP2: processDataUpdate → insert "Alice"

    TM->>VP2: syncWith("relay")
    VP2->>MB: sendMessage(DATA_UPDATE, patients)
    MB->>VR: route to relay
    VR->>MB: forward to VP1
    MB->>VP1: deliver message
    VP1->>VP1: processDataUpdate → insert "Bob"

    Note over TM: Phase 4: Verify
    TM->>VP1: allPatients() → [Alice, Bob]
    TM->>VP2: allPatients() → [Alice, Bob]
    TM->>TM: verifyConvergence() → PASS
```

### Fault Injection Capabilities

```mermaid
flowchart LR
    subgraph "FaultConfig"
        DR["dropRate: 0.0-1.0<br/>Random message loss"]
        LR2["latencyRange: (min, max)ms<br/>Simulated network delay"]
        RO["reorderMessages: bool<br/>Randomize delivery order"]
    end

    subgraph "MessageBus"
        PART["partition(groupA, groupB)<br/>Block cross-group messages"]
        HEAL["healPartition()<br/>Restore full connectivity"]
    end

    DR --> MB2["MessageBus.route()"]
    LR2 --> MB2
    RO --> MB2
    PART --> MB2
    HEAL --> MB2
```

---

## 9. Message Format

All messages between devices use this JSON envelope:

```json
{
  "messageId": "uuid-v4",
  "messageType": "sync_request | data_update | ack | ping",
  "senderDeviceId": "device-uuid",
  "senderLamportClock": 42,
  "timestamp": "2026-04-11T15:30:00.000Z",
  "ttl": 5,
  "hopCount": 0,
  "payload": { ... }
}
```

### Payload by message type

**sync_request:**
```json
{
  "lastSyncTime": "2026-04-11T15:00:00.000Z",
  "knownDevices": [],
  "dataTypes": ["patients", "medical_records", "vital_signs"]
}
```

**data_update:**
```json
{
  "dataType": "patients",
  "operation": "update",
  "records": [
    {
      "patientId": "uuid",
      "firstName": "Jane",
      "lastName": "Doe",
      "lamportTimestamp": 15,
      "lastModifiedDeviceId": "device-uuid",
      "lastModifiedAt": "2026-04-11T15:30:00.000Z",
      "isDeleted": false
    }
  ]
}
```

**ack:**
```json
{
  "acknowledgedMessageId": "uuid-of-original-message",
  "status": "success",
  "recordsProcessed": 3,
  "conflictsDetected": 1
}
```

---

## 10. Project status

### Implemented components and validation surfaces

| Component | Status | Tests |
|---|---|---|
| **Flutter App** | | |
| Drift schema v9 (8 tables, 8 DAOs, conflict_branches table, local `syncedAt` measurement) | Done | migration and DAO coverage |
| Repositories + LamportClockService | Done | Drift-in-memory coverage |
| SyncEngine with parent-match conflict detection (Phase A) | Done | `sync_engine_parent_match_test.dart` + telemetry tests |
| ConflictQueueService + ConflictReconciler | Done | dedicated tests |
| Anti-entropy: Merkle digest detector + **manifest set-diff** reconciliation (Phase G — superseded the Phase C bisection walk, which is kept dormant) | Done | `manifest_sync_coordinator_test.dart`, `sync_engine_merkle_wiring_test.dart` |
| Conflict UI (Phase B): inbox, modal, banner, dot, toast | Done | widget tests + 4 golden snapshots |
| Patient/Vital/Record/Sync BLoCs | Done | bloc-tests with mocks |
| go_router + drawer shell | Done | - |
| Debug instrumentation + Phase D telemetry events | Done | 9 event types covered |
| **ESP32 Firmware** | | |
| NimBLE GATT server + chunked writes | Done | Hardware-verified |
| MessageRouter + Queue + Dedup | Done | Native-test path for parser |
| Per-peer queue delivery tracking (Phase E Bug E) | Done | mirrored in `virtual_esp32_relay.dart` |
| Multi-hop NodeDiscovery | Done | Hardware-verified, `pio run -e mesh` clean |
| Anti-entropy wire-types dispatch (`manifest_*`, `batch_row_*`; dormant `merkle_walk_*` / `row_request`) | Done | Native parser test |
| **Test Suite** | | |
| Mesh simulator (VirtualPhone + MessageBus + VirtualEsp32Relay) | Done | convergence and fault scenarios |
| Fault injection (drop, latency, partition, heal) | Done | Phase 6 scenarios |
| Scenario DSL + assertion engine (`harness/scenarios`) | Done | package-level assertion and scenario coverage |
| ESP32 native unity tests | Done | frame, transport, registry, replay, and test-mode coverage |

### Production-stack fidelity in the test harness

The `harness/site_runner/` Mac app spawns each simulated phone (one per
configured sim slot) using the **same `BLEManager` + `BleTransport` +
`TetherSession` stack** the production mobile app uses, bundled in a
`SimPhoneNode`. Discovery, auto-tether on first ESP32 sighting,
exponential reconnect backoff (1/2/4/8/16 s), RSSI-based roaming, and
`BlePreflight` gating are inherited from the production code paths —
not reimplemented in the harness. This is the load-bearing fidelity
property that lets convergence and latency observations from harness runs
exercise the real app stack.

A legacy `RealBleTransport` is retained for unit tests that use
`MockBleAdapter` to drive transport-level logic without spinning up a
real BLE stack — `SiteRunner` falls through to it when no
`bleManagerFactory` is supplied.

### Hardware-validated scenarios

| Topology | Outcome | Recorded in |
|---|---|---|
| 2 phones / 1 ESP32 / no faults | Converges without conflicts | `docs/sync-design-evolution.md` §9 |
| 2 phones / 1 ESP32 / concurrent creates | Both rows propagate, no spurious branches | as above |
| 2 phones / 1 ESP32 / Merkle round after fresh-DB wipe | Empty roots correctly trigger reconciliation | Bug B in §9.3 |
| 2 phones / 1 ESP32 / empty-phone backfill of `medical_records` | Fresh phone pulls full history via manifest set-diff; all tables converge | `sync-design-evolution.md` §11 (2026-06-03) |
| 2 phones / 2 ESP32 chain | Bidirectional multi-hop reconciliation and fresh-device backfill converge | `sync-design-evolution.md` §13 |
| 3 ESP32 triangle | Forms and converges under light incremental load | `sync-design-evolution.md` §14 |

The three-node triangle has not been validated under heavy bulk load; redundant
flood traffic can exhaust the constrained BLE buffer pool. The current
lock-based flood design targets a small mesh of roughly four relays or fewer.

### Known issues

| Issue | Impact | Status |
|---|---|---|
| Cold-start jank (`Choreographer skipped N frames`) | Visible startup pause in debug builds | Deferred production polish; move SHA-256 + decode to an isolate if revisited. |
| iOS background sync | Sync is foreground-only on iOS | A native BGTaskScheduler integration is not implemented. |
| iOS BLE `readDeviceInfo` returns cached garbage | Phone-to-phone direct mode deferred | Workaround in place (peer assumed = ESP32 relay). See §4.2. |
| Full evaluation dataset not yet captured | Some result tables remain empty | Procedures are in `docs/evaluation-runbook.md`. |

### Next

- [ ] Complete the evaluation runs in `docs/evaluation-runbook.md`.
- [ ] Validate heavy bulk convergence on the three-relay triangle.

---

## Always-on Mesh Sync (2026-04-26)

The "manual scan + manual sync" UX has been replaced with an auto-tethered,
continuous, conflict-aware model. The production design is described below.

### Component map

```mermaid
flowchart LR
    BLE[BLEManager] --> TS[TetherSession]
    TS -->|status stream| ASS[AutoSyncScheduler]
    TS -->|status stream| Pill[TetherPill / Banner]
    ASS -->|performSync| SE[SyncEngine]
    SE -->|inbound diff| CN[ConflictNotifier]
    CN -->|events| Toast[ConflictToastHost]
    CN -->|json| SLM[(sync_logs.metadata)]
    SLM --> Sheet[ConflictDiffSheet]
```

### State machine (`TetherSession`)

Eight states surfaced on a single `Stream<TetherStatus>`. Transitions are
driven by:
- `onAppForeground` (Idle → Searching after preflight passes)
- BLE manager events (deviceDiscovered → connect, deviceConnected → Tethered,
  deviceDisconnected → Reconnecting backoff)
- `FlutterReactiveBle.statusStream` (poweredOff → AdapterOff)
- Periodic background scan while Tethered (RSSI hysteresis → roam)

Roaming: a different ESP32 observed at RSSI ≥ current + 10 dBm for 2
consecutive sightings triggers a clean handoff. Reconnect uses
1-2-4-8-16s exponential backoff, then falls back to a fresh Searching scan.

### Sync semantics

Per-peer `lastAckedLamport` stored as JSON in
`device_metadata.last_acked_lamport_per_peer` replaces wall-clock
`lastSyncTime` as the consistency boundary. Outbound delta queries rows
where `lamportTimestamp > lastAckedLamport[peer]`. SyncBloc advances the
watermark from each ACK's `highestLamportSeen` field — populated by ESP32
firmware.

This eliminates the wall-clock skew bug that previously caused iPhone
edits to occasionally fail to propagate to Android.

### Conflict capture & UX

Every inbound `data_update` write goes through `ConflictNotifier`:

- `captureInsert` for new rows
- `captureUpdate` with field-level before/after diff (ignoring
  `lastModifiedAt` etc.)
- `captureTombstone` for soft-deletes

Events stream live to a Material SnackBar (attributed by staff name) and
are JSON-encoded into `sync_logs.metadata` for the diff sheet on the sync
history view.

### Schema versions

| Version | Change |
|---|---|
| 1 → 2 | `device_metadata.last_acked_lamport_per_peer TEXT DEFAULT '{}'` |
| 2 → 3 | `sync_logs.metadata TEXT NULL` |

Both migrations are additive; existing rows preserved.
