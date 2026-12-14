# ApexBLE Wire & Diagnostic Protocol Specification (`ApexWire v1`)

This document specifies the binary frame layout, checksum verification, GATT profile, L2CAP channel parameters, and Wireshark `.pcap` export format implemented by `ApexBLE`.

---

## 1. Binary Telemetry Frame (`ApexWire v1` — 16 Bytes)

Every sensor frame fits inside the baseline 20-byte BLE ATT MTU (`MTU >= 23`), while scaling cleanly to negotiated 247-byte and 512-byte MTUs or L2CAP CoC streams.

| Byte Offset | Width | Field | Type & Endianness | Encoding / Scale |
| :--- | :--- | :--- | :--- | :--- |
| `0..1` | 2 B | Sync Preamble | `UInt16` Big-Endian | Constant `0x55AA` |
| `2` | 1 B | Sequence Counter | `UInt8` | Wrapping `0...255` (used for air-interface packet loss) |
| `3` | 1 B | Status Bitmask | `UInt8` | Bit 0: `L2CAP`, Bit 1: `Calibrated`, Bits `2..3`: `PowerMode` |
| `4..5` | 2 B | Accel X | `Int16` Little-Endian | milli-g (`value * 0.001 g`) |
| `6..7` | 2 B | Accel Y | `Int16` Little-Endian | milli-g (`value * 0.001 g`) |
| `8..9` | 2 B | Accel Z | `Int16` Little-Endian | milli-g (`value * 0.001 g`) |
| `10..11` | 2 B | Temperature | `Int16` Little-Endian | centi-°C (`value * 0.01 °C`) |
| `12` | 1 B | Battery Level | `UInt8` | `0...100 %` |
| `13` | 1 B | Sample Rate Code | `UInt8` | `1 = 50 Hz`, `2 = 100 Hz`, `3 = 200 Hz` |
| `14..15` | 2 B | Checksum | `UInt16` Little-Endian | **CRC-16/CCITT-FALSE** over bytes `0..<14` |

### Status Bitmask (`Byte 3`)
- **Bit 0 (`0x01`):** `1` = L2CAP CoC active, `0` = ATT GATT Notify only
- **Bit 1 (`0x02`):** `1` = IMU factory calibration locked
- **Bits 2–3 (`0x0C`):** Hardware Power Mode (`0` Standby, `1` Low Power, `2` Nominal, `3` High Performance)
- **Bits 4–7 (`0xF0`):** Reserved peripheral diagnostic flags

---

## 2. Checksum Algorithms (`CRC16.swift`)

- **Primary Frame Checksum:** `CRC-16/CCITT-FALSE`
  - Polynomial: `0x1021`
  - Initial Value: `0xFFFF`
  - Reflect Input / Output: `false`
  - Final XOR: `0x0000`
  - Canonical Test Vector (`"123456789"`): `0x29B1`
- **Secondary Industrial Checksum:** `CRC-16/MODBUS`
  - Polynomial: `0x8005` (reflected `0xA001`)
  - Initial Value: `0xFFFF`
  - Canonical Test Vector (`"123456789"`): `0x4B37`

---

## 3. GATT Service & Characteristic Table

| Service UUID | Name | Characteristic UUID | Properties | Register / Payload Behavior |
| :--- | :--- | :--- | :--- | :--- |
| `0x180F` | Battery Service | `0x2A19` | Read, Notify | 1-byte `UInt8` battery percentage (`0...100`) |
| `0x180D` | Heart & Motion | `0x2A37` | Notify | 16-byte `ApexWire v1` frames |
| `0xFFE0` | Custom Industrial Telemetry | `0xFFE1` | Notify, WriteNoResp | High-rate sensor FIFO (`ApexWire v1`) |
| `0xFFE0` | Custom Industrial Telemetry | `0xFFE2` | Read, Write | 2-byte Config Register: `[RateCode, L2CAPEnable]` |
| `0xFFE0` | Custom Industrial Telemetry | `0xFFE3` | Read, Write | 2-byte L2CAP PSM (`0x0084` little-endian `[0x84, 0x00]`) |

### Configuration Register (`0xFFE2`) Presets
- `00 01`: 50 Hz sampling, L2CAP enabled
- `01 01`: 100 Hz sampling, L2CAP enabled
- `02 01`: 200 Hz sampling, L2CAP enabled

---

## 4. Wireshark `.pcap` Export (`PCAPExporter.swift`)

`PCAPExporter` writes standard little-endian `libpcap` v2.4 files (`0xA1B2C3D4`) using `DLT_USER0` (`147`), wrapping each captured packet with a 4-byte ApexBLE metadata prefix (`[Direction, Channel, LengthLE_Lo, LengthLE_Hi]`) followed by the raw BLE payload.
