# ApexBLE — Industrial BLE Telemetry Engine & GATT Diagnostics Cockpit

[![Swift 6](https://img.shields.io/badge/Swift-6.0%20Strict%20Concurrency-F05138.svg)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%2017%2B%20%7C%20macOS%2014%2B-00E5FF.svg)](#)
[![Architecture](https://img.shields.io/badge/Architecture-Actor%20%2B%20Combine%20%2B%20SwiftUI-00FF85.svg)](#)

**Code Name:** `//ApexBLE-Engine` · **Repository:** `ApexBLE-iOS`

`ApexBLE` is a production-grade iOS Bluetooth Low Energy (BLE) telemetry engine, GATT explorer, raw binary packet analyzer, and ActivityKit Live Activity cockpit engineered for high-frequency hardware streams (50 Hz–200 Hz) with zero data races under **Swift 6 Strict Concurrency**.

---

## Why `ApexBLE` Exists

Most BLE demos break when peripherals disconnect, stall the main thread at 100 Hz, or rely on unsafe pointer casts across unaligned payloads. `ApexBLE` solves real-world hardware/firmware integration challenges:

1. **Swift 6 Actor-Isolated CoreBluetooth Engine (`BLECentralActor`):** Isolates `CBCentralManager` and `CBPeripheral` callbacks onto a dedicated serial `DispatchQueue` driver and bridges immutable `Sendable` DTOs into multi-subscriber `AsyncStream` hubs (`AsyncStreamHub`).
2. **Zero-Copy, Alignment-Safe Binary Unpacking (`BinaryByteReader`):** Parses `UInt8`, `Int8`, `UInt16`, `Int16`, `UInt32`, `Float32`, `Float64`, and arbitrary bitmasks using `UnsafeRawBufferPointer.loadUnaligned(as:)` without ARM64 alignment traps.
3. **Table-Driven CRC-16 Integrity (`CRC16`):** Verifies every incoming `ApexWire v1` frame with a 256-entry `CRC-16/CCITT-FALSE` lookup table (plus `CRC-16/MODBUS` support).
4. **Lock-Synchronized Ring Buffer (`CircularBuffer`):** Backed by `OSAllocatedUnfairLock` for O(1) deterministic overwrite-on-full buffering (`2,048` packet capacity) and overflow metrics without `@unchecked Sendable`.
5. **Combine Backpressure Pipeline (`TelemetryPipelineViewModel`):** Throttles 100 Hz–200 Hz hardware streams to 60 fps (`16 ms`) for jitter-free SwiftUI Canvas oscilloscope rendering while computing 1-second windowed throughput (`KB/s`), sampling rate (`Hz`), and wrapping `UInt8` sequence-gap packet loss.
6. **Background State Restoration & L2CAP Streaming:** Supports `CBCentralManagerOptionRestoreIdentifierKey` (`bluetooth-central` background mode) and direct `CBL2CAPChannel` (`PSM 0x0084`) socket streaming.
7. **Lock Screen & Dynamic Island (`ActivityKit` + `WidgetKit`):** Projects live throughput, packet rate, battery, RSSI, and packet-drop alerts to the iOS Lock Screen and Dynamic Island.
8. **Built-In Industrial Hardware Emulator (`BLESimulatorTransport`):** Enables full-stack testing on the iOS Simulator (where Apple disables physical BLE radios) with configurable packet-drop and CRC-corruption fault injection.

---

## The Four Engineering Pillars

| Pillar | Implementation in `ApexBLE` | Key Files |
| :--- | :--- | :--- |
| **IoT / BLE** | GATT tree discovery, CCCD notify toggling, register writes (`0xFFE2`), L2CAP CoC (`0x0084`), `ApexWire v1` binary protocol, `.pcap` Wireshark export | [`BLECentralActor.swift`](ApexBLE/Core/BLE/BLECentralActor.swift), [`TelemetryPacket.swift`](ApexBLE/Core/Decoder/TelemetryPacket.swift), [`PCAPExporter.swift`](ApexBLE/Core/Decoder/PCAPExporter.swift) |
| **Swift Concurrency** | `actor BLECentralActor`, `actor L2CAPChannelManager`, `actor AsyncStreamHub`, `Task` lifecycle cancellation, `SWIFT_STRICT_CONCURRENCY = complete` | [`BLEAsyncStream.swift`](ApexBLE/Core/BLE/BLEAsyncStream.swift), [`L2CAPChannelManager.swift`](ApexBLE/Core/BLE/L2CAPChannelManager.swift) |
| **Combine** | `PassthroughSubject` backpressure bridge with `.throttle(for: .milliseconds(16))` and `.collect(.byTime(.seconds(1)))` | [`TelemetryPipelineViewModel.swift`](ApexBLE/Features/TelemetryMonitor/TelemetryPipelineViewModel.swift) |
| **SwiftUI + ActivityKit** | GPU-accelerated `Canvas` oscilloscope with min-max downsampling, Avionics Precision Instrumentation theme, SwiftData session logs, Dynamic Island widget | [`RealtimeTelemetryChart.swift`](ApexBLE/Features/TelemetryMonitor/RealtimeTelemetryChart.swift), [`BLELiveActivityWidget.swift`](ApexBLEWidgets/BLELiveActivityWidget.swift) |

---

## Screens & How to Use the App

### 1. Telemetry Cockpit & Scanner Console (`Cockpit` Tab)
- **EMU / LIVE Switch (Top Right):** Automatically defaults to **EMU** (`BLESimulatorTransport`) on iOS Simulator and **LIVE** (`CBCentralManager`) on physical iPhones. Tap to switch anytime.
- **Connect & Stream:** Tap `CONNECT` on `APEX-SENSOR-X1`, `Nordic_UART_09A`, `InvenSense_IMU_RAW`, or `Medical_Patch_BLE`. The connected hardware card displays negotiated MTU (`247 B`), active L2CAP PSM (`0x0084`), RSSI bar meter, and a one-tap **PIN TO ISLAND** button for Live Activities.
- **RF Fault Injection (`⚙️` Slider Button):** Inject synthetic packet drops (`0%–25%`) and CRC-16 bit errors (`0%–20%`) in Emulator mode to verify loss counters and Dynamic Island warning states.
- **State Restoration Audit (`RESTORE STATE ID`):** Inspects `CBCentralManagerOptionRestoreIdentifierKey`, persisted peripheral UUIDs, subscribed characteristics, and restoration count.

### 2. Hex Stream & Raw Payload Inspector (`Hex Stream` Tab)
- **Schema Color Highlighting:** Live hex rows color-code each byte range by field role:
  - **Cyan (`0..1`)**: Sync Preamble `0x55AA`
  - **Amber (`2..3`)**: Sequence Counter + Status Bitmask
  - **White (`4..9`)**: 3-Axis IMU Acceleration (`Int16` LE)
  - **Muted (`10..13`)**: Temperature, Battery %, Sample Rate Code
  - **Green / Red (`14..15`)**: `CRC-16/CCITT-FALSE` (green when valid, red on mismatch)
- **Decoded Telemetry Frame:** Tap any captured row to inspect unpacked fields and bitflags.
- **Freeze Buffer / Export PCAP / Inject Write:** Lock the live stream for forensic inspection, export a Wireshark-compatible `.pcap` (`DLT_USER0`) file via the iOS Share Sheet, or transmit raw hex bytes to any characteristic.

### 3. GATT Tree & Characteristics Cockpit (`GATT Tree` Tab)
- Expand Services (`0x180F` Battery, `0x180D` Heart & Motion, `0xFFE0` Custom Industrial Telemetry) to inspect Characteristics and CCCD Descriptors (`0x2902`).
- Toggle **Notify** subscriptions (indicated by a glowing amber LED dot), trigger on-demand **Read Now**, open an **L2CAP `0x0084`** channel, or **Write Register** on `0xFFE2` using quick presets (`00 01` = 50 Hz, `01 01` = 100 Hz, `02 01` = 200 Hz).

### 4. Telemetry Monitor & Live Activity (`Telemetry` Tab)
- Displays real-time 3-axis IMU oscilloscope waveforms (`X` in Phosphor Green, `Y` in Cryo Cyan, `Z` readout), bandwidth envelope (`KB/s`), CRC valid/error totals, ActivityKit Live Activity controls, and archived **SwiftData** `SessionLog` records created on disconnect.

---

## Wire Protocol Summary (`ApexWire v1` — 16 Bytes)

```text
Offset:   00 01 |  02 |  03  | 04 05 | 06 07 | 08 09 | 10 11 |  12  |  13  | 14 15
Field:   [SYNC ]|[SEQ]|[FLAG]|[ACC_X]|[ACC_Y]|[ACC_Z]|[TEMP ]|[BATT]|[RATE]|[CRC16]
Type:    u16 BE   u8    bits   i16 LE  i16 LE  i16 LE  i16 LE   u8     u8     u16 LE
```

See [`docs/PROTOCOL_SPEC.md`](docs/PROTOCOL_SPEC.md) for bitmask maps, GATT UUID tables, and `.pcap` framing, and [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for concurrency internals.

---

## Repository Structure

```text
ApexBLE-iOS/
├── .github/workflows/ios-ci.yml        # Swift 6 unit tests, Xcode iOS build, SwiftLint
├── Package.swift                       # SwiftPM package exporting ApexBLECore (Swift 6)
├── ApexBLE.xcodeproj/                  # Xcode project (App + Widget Extension + Tests)
├── ApexBLE/
│   ├── App/                            # ApexBLEApp & AppState root wiring
│   ├── Core/                           # SwiftPM-tested platform-independent BLE engine
│   │   ├── BLE/                        # BLECentralActor, AsyncStreamHub, Restoration, L2CAP, Emulator
│   │   ├── Decoder/                    # BinaryByteReader, CRC16, TelemetryPacketCodec, PCAPExporter
│   │   └── RingBuffer/                 # CircularBuffer (OSAllocatedUnfairLock)
│   ├── Data/                           # SwiftData models & ModelContainer
│   ├── Features/                       # Scanner, HexInspector, PeripheralDetail, TelemetryMonitor, LiveActivity
│   ├── UI/                             # Avionics Precision Instrumentation design system & gauges
│   └── Resources/                      # Info.plist (bluetooth-central + Live Activities), Assets
├── ApexBLEWidgets/                     # WidgetKit + ActivityKit Dynamic Island extension
├── ApexBLETests/                       # Swift Testing unit & concurrency stress suites
└── docs/                               # ARCHITECTURE.md & PROTOCOL_SPEC.md
```

---

## Getting Started

### Requirements
- **Xcode 16.0+** (verified on Xcode 27.2 / Swift 6.4.2)
- **iOS 17.0+** deployment target (macOS 14+ supported for `ApexBLECore` SwiftPM tests)

### 1. Run the Core Engine Unit Tests (SwiftPM)
```bash
swift test --parallel
```

### 2. Run in Xcode (iOS Simulator or Physical iPhone)
1. Open `ApexBLE.xcodeproj` in Xcode.
2. Select the **ApexBLE** scheme and an iPhone 15 Pro / 16 Pro simulator (to preview Dynamic Island) or a physical iPhone (for live CoreBluetooth hardware scanning).
3. Press `Cmd + R` to build and launch.
   - **On Simulator:** The app launches in **EMU** mode automatically with 4 simulated BLE nodes and 100 Hz streaming.
   - **On Physical Device:** Grant Bluetooth permission when prompted; the app defaults to **LIVE** mode and supports background state restoration (`com.apexble.central.restore-id`).

### 3. Build from CLI
```bash
xcodebuild clean build \
  -project ApexBLE.xcodeproj \
  -scheme ApexBLE \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO
```
