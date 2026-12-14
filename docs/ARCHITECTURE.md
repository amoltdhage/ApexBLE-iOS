# ApexBLE Architecture (`//ApexBLE-Engine`)

`ApexBLE` is engineered around a strict four-layer hardware-to-UI architecture designed for sustained 50Hz–200Hz BLE sensor streams with zero data races under **Swift 6 Strict Concurrency** (`SWIFT_STRICT_CONCURRENCY = complete`).

---

## 1. End-to-End Hardware-to-UI Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                         PHYSICAL / EMULATED HARDWARE                    │
│   BLE Radio (CBCentralManager / CBPeripheral / CBL2CAPChannel)          │
│   OR Deterministic Hardware Emulator (BLESimulatorTransport)            │
└───────────────────────────────┬─────────────────────────────────────────┘
                                │ serial DispatchQueue -> Sendable DTOs
                                ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                     SWIFT CONCURRENCY ACTOR LAYER                       │
│   BLECentralActor                                                       │
│   ├── CircularBuffer<CapturedPacket> (OSAllocatedUnfairLock, 2048 cap)  │
│   ├── AsyncStreamHub<Element> (multi-subscriber fan-out streams)        │
│   ├── L2CAPChannelManager (CoC PSM 0x0084 non-blocking socket reader)   │
│   └── BLEStateRestorationStore (CBCentralManagerOptionRestoreIdentifier)│
└───────────────────────────────┬─────────────────────────────────────────┘
                                │ AsyncStream<CapturedPacket>
                                ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                    ZERO-COPY DECODER + COMBINE PIPELINE                 │
│   BinaryByteReader (loadUnaligned) + CRC16 (CCITT-FALSE lookup table)   │
│   TelemetryPipelineViewModel:                                           │
│   ├── Pipeline A: .throttle(16ms, RunLoop.main) -> 60fps Canvas trace   │
│   └── Pipeline B: .collect(.byTime(1s))         -> KB/s, Hz, Drop %, CRC│
└───────────────────────────────┬─────────────────────────────────────────┘
                                │ @Observable @MainActor
                                ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                    SWIFTUI + ACTIVITYKIT PRESENTATION                   │
│   1. ScannerCockpitView (Link Card, Oscilloscope, Discovery, Restore)   │
│   2. HexStreamView (Schema Color Map, Freeze Lock, .pcap Export, Write) │
│   3. GATTTreeView (Services, Characteristics, CCCD Notify, Registers)   │
│   4. TelemetryDashboardView + BLELiveActivityWidget (Dynamic Island)    │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Concurrency & Isolation Strategy

### Why `CoreBluetoothDriver` + `BLECentralActor`
In CoreBluetooth, `CBPeripheral`, `CBService`, `CBCharacteristic`, and `CBL2CAPChannel` are Objective-C reference types that do not conform to `Sendable`. Passing them across Swift 6 actor boundaries triggers `#RegionIsolation` compile errors and risks concurrent mutation.

`ApexBLE` solves this cleanly:
1. `CoreBluetoothDriver` owns `CBCentralManager` and runs **exclusively** on a serial `DispatchQueue` (`com.apexble.corebluetooth.serial`).
2. Every delegate callback (`didDiscover`, `didConnect`, `didUpdateValueFor`, `willRestoreState`, `didOpen channel`) transforms Objective-C objects into immutable `Sendable` value models (`DiscoveredPeripheral`, `GATTServiceModel`, `CapturedPacket`) before hopping onto `BLECentralActor`.
3. `L2CAPChannelBox` safely transfers `CBL2CAPChannel` ownership into `L2CAPChannelManager`, which executes stream reads on a detached task.

### Multi-Subscriber `AsyncStreamHub`
Traditional `AsyncStream` wrappers store a single `Continuation?`, which silently drops previous observers whenever a second screen subscribes. `AsyncStreamHub<Element: Sendable>` maintains `[UUID: AsyncStream<Element>.Continuation]` with automatic `onTermination` cleanup so `TelemetryPipelineViewModel`, `HexStreamViewModel`, and `ScannerViewModel` observe the same live packet stream simultaneously.

---

## 3. Memory & Frame-Rate Discipline

- **Lock-Synchronized Ring Buffer (`CircularBuffer`):** Backed by `OSAllocatedUnfairLock<Storage>` rather than `NSLock`, avoiding Objective-C dispatch overhead and guaranteeing O(1) overwrite-on-full semantics without requiring `@unchecked Sendable`.
- **Combine Backpressure:** Raw 100Hz–200Hz packets never trigger 200 SwiftUI layout passes per second. `.throttle(for: .milliseconds(16), latest: true)` caps UI mutations to 60fps while `.collect(.byTime(1s))` computes throughput (KB/s), sampling rate (Hz), and sequence-gap packet loss.
- **Min-Max Oscilloscope Downsampling:** `RealtimeTelemetryChart` uses `Canvas(rendersAsynchronously: true)` with `.drawingGroup()` GPU rasterization and min-max binning so peak spikes are never visually erased when downsampled.

---

## 4. Background State Restoration

`BLECentralActor` initializes `CBCentralManager` with:
- `CBCentralManagerOptionRestoreIdentifierKey: "com.apexble.central.restore-id"`
- `Info.plist` `UIBackgroundModes: ["bluetooth-central"]`

When iOS terminates the suspended app and later wakes it for a BLE event, `willRestoreState` re-attaches peripheral delegates, re-discovers services if required, updates `BLEStateRestorationStore`, and surfaces the audit trail inside the Cockpit's **Restore State ID** inspector.
