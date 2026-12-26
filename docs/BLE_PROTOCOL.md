# VITRO (Veepoo) BLE Protocol Specification

Clean-room specification derived from GATT inspection of the physical **VITRO** screenless health band and Veepoo's public BLE command/response reference. This project uses **zero vendor SDKs** and **zero network access** — all communication happens directly over Bluetooth Low Energy (`CoreBluetooth` on iOS, WinRT BLE on Windows).

> **Privacy note:** The vendor JS/iOS SDK normally posts the band's MAC address and device number to `https://www.vphband.com:9001/api/system/addsdkuserinfo` during `0xA1` verification. Our implementation omits all network calls completely.

---

## 1. Advertising & GATT Services

- **Device Name:** `VITRO`
- **Advertised Service:** `FEE7`
- **Manufacturer Data Company ID:** `0xF8F8` (followed by 6-byte MAC address in little-endian / reversed order)
  - Example from `VITRO`: `F8F8 FF EE DD CC BB AA ...` -> MAC `AA:BB:CC:DD:EE:FF`

| Service / Characteristic | UUID | Properties | Purpose |
|---|---|---|---|
| **Primary Device Service** | `F0080001-0451-4000-B000-000000000000` | Primary | Main control & health data |
| Notify Characteristic | `F0080002-0451-4000-B000-000000000000` | Notify | Band -> Phone responses & streams |
| Write Characteristic | `F0080003-0451-4000-B000-000000000000` | Write Without Response | Phone -> Band commands |
| ECG / Multi Service | `F0020001-0451-4000-B000-000000000000` | Primary | ECG / PPG raw waveform stream |
| ECG Notify Characteristic | `F0020002-0451-4000-B000-000000000000` | Notify | Real-time `0x88` 24-bit ADC waveform |
| ECG Write Characteristic | `F0020003-0451-4000-B000-000000000000` | Write Without Response | Reserved |
| Dial / Resource Service | `F0030001-0451-4000-B000-000000000000` | Primary | Unused on screenless band |
| Legacy / Vendor Service | `FEE7` | Primary | Advertising / WeChat compat |
| Auxiliary Services | `AE00` / `AE40` | Primary | Chipset/OTA auxiliary |

---

## 2. Frame Format

- Every command sent to `F0080003` is **zero-padded to 20 bytes** (no outer checksum for standard commands).
- Multi-byte integers are **little-endian** unless explicitly marked big-endian (`BE`).
- Time fields are standard unsigned binary integers (not BCD).
- Byte `0` is the **opcode**.

---

## 3. Core Commands & Responses

### 3.1 Password Verification / Handshake (`0xA1`)

**TX (20 bytes):**
| Byte(s) | Value / Field | Notes |
|---|---|---|
| `0` | `0xA1` | Opcode |
| `1..3` | `0x00, 0x00, 0x00` | Default password `0000` |
| `4..5` | `year` (UInt16 **BE**) | e.g., `2026` -> `0x07, 0xEA` |
| `6` | `month` (1–12) | Binary |
| `7` | `day` (1–31) | Binary |
| `8` | `hour` (0–23) | Binary |
| `9` | `minute` (0–59) | Binary |
| `10` | `second` (0–59) | Binary |
| `11` | `0x00` | Reserved |
| `12` | `isPairFlag` | `0x01` normal, `0x00` on iOS initial pair |
| `13` | `timezoneOffset` (Int8) | Quarter-hour units from UTC (e.g., UTC+4 = `+16` = `0x10`) |
| `14..19` | `0x00` | Padding |

**RX:**
| Byte(s) | Field | Notes |
|---|---|---|
| `0` | `0xA1` | Opcode |
| `3` | `ack` | `0` fail, `1` pass, `2` setupFail, `3` setupOK, `4` readFail, `5` readOK, `6` verified |
| `4..5` | `deviceId` (UInt16 **BE**) | Numeric device ID |
| `6..9` | `fwVersion` | Formatted `b6.b7.b8.b9-<deviceId>` |
| `11` | `raiseHand` | `1` open, `2` unsupported |
| `12..17` | `mac` (6 bytes, reversed) | Displayed uppercase `XX:XX:XX:XX:XX:XX` |
| `18` | `findPhone` | `0` unsupported, `1` open, `2` close |
| `19` | `wearFlag` | `0` unsupported, `1` open, `2` close |

---

### 3.2 Time Sync (`0xA5`) & Read Time (`0xA6`)

**TX Sync (`0xA5`):**
`[0xA5, yearHi, yearLo, month, day, hour, minute, second, format(1=24h,2=12h), 0x00]`

**RX Sync (`0xA5`):**
Byte `1`: `0x01` = success.

**TX Read (`0xA6`):** `[0xA6, 0x00]`
**RX Read (`0xA6`):**
- `1..2`: year (BE), `3`: month, `4`: day, `5`: hour, `6`: minute, `7`: second, `8`: format.

---

### 3.3 Battery Level (`0xA0`)

**TX:** `[0xA0, 0x00]`

**RX:**
| Byte(s) | Field | Notes |
|---|---|---|
| `0` | `0xA0` | Opcode |
| `1` | `powerMode` | `0` normal, `1` charging, `2` lowPressure, `3` fullyCharged |
| `5` | `isPercent` | `1` = byte `6` is percent (`0–100`), `0` = byte `6` is level (`0–4`) |
| `6` | `value` | Percentage (`0–100`) or level (`0–4`) |
| `7` | `voltageState` | `1` normal, else low voltage |

---

### 3.4 Personal Profile (`0xA3`)

**TX:** `[0xA3, heightCm, weightKg, age, sex(0=F/1=M), stepGoalHi, stepGoalLo, sleepGoalMinHi, sleepGoalMinLo]`
(Note: `stepGoal` and `sleepGoal` are UInt16 BE.)

**RX:** Byte `1`: `!= 0` means success.

---

### 3.5 Daily Steps / Calories / Distance (`0xA8` & `0xD8`)

**TX Steps Only (`0xA8`):** `[0xA8, dayOffset]` (`0`=today, `1`=yesterday, `2`=2 days ago, `3`=real-time)
**RX (`0xA8`):**
- `1..4`: UInt32 **BE** step count (`0xFFFFFFFF` = unavailable)
- `5`: dayOffset

**TX Full Summary (`0xD8`):** `[0xD8, dayOffset]` (`0..4`)
**RX (`0xD8`):**
- `1`: dayOffset
- `2..5`: steps (UInt32 **LE**)
- `6..9`: distance in meters (UInt32 **LE**)
- `10..13`: calories in kcal (UInt32 **LE**)

---

### 3.6 Real-Time Heart Rate (`0xD0`)

**TX:** `[0xD0, 0x01]` start / `[0xD0, 0x00]` stop

**RX:**
| Byte | Field | Notes |
|---|---|---|
| `0` | `0xD0` | Opcode |
| `1` | `heartRate` | BPM; `1` indicates **not worn** |
| `2` | `heartState` | Measurement state |
| `5` | `watchState` | `0` or `2` = OK, otherwise busy |

---

### 3.7 Real-Time SpO2 (`0x80`)

**TX:** `[0x80, 0x01, 0x00]` start / `[0x80, 0x02, 0x00]` stop

**RX:**
| Byte | Field | Notes |
|---|---|---|
| `0` | `0x80` | Opcode |
| `2` | `state` | `0` or `4` = OK, otherwise busy |
| `3` | `spo2` | Percent; `1` indicates **not worn** |

---

### 3.8 Real-Time Temperature (`0x87`)

**TX:** `[0x87, 0x01, 0x01]` start / `[0x87, 0x01, 0x02]` stop

**RX:**
| Byte(s) | Field | Notes |
|---|---|---|
| `2` | `switch` | `1` on |
| `3` | `state` | `0` or `7` = valid |
| `4` | `progress` | `0–100` |
| `5..6` | `bodyTempX10` (UInt16 **LE**) | Divide by `10.0` (°C) |
| `7..8` | `surfaceTempX10` (UInt16 **LE**) | Divide by `10.0` (°C) |

---

### 3.9 Find Band / Vibrate (`0xB5`)

**TX:** `[0xB5, 0x0A]` start / `[0xB5, 0x0B]` stop

---

### 3.10 Device Feature Flags (`0xA7`) & Switch Settings (`0xB8`)

- **TX Read Switches (`0xB8`):** `[0xB8, 0x02]`
- **RX (`0xB8`):** Two 20-byte packages identified by byte `19` (`0` = package 1, `1` = package 2).
  - Package 1: byte `2` metric (`1` metric / `2` imperial), `3` timeFormat (`1` 24h / `2` 12h), `4` autoHR, `5` autoBP, `10` lowOxygenRemind, `12` autoHRV, `16` autoPPG. (`1`=open, `2`=close, `0`=unsupported).
  - Package 2: byte `4` autoTemperature, `5` tempUnit (`1`=°C, `2`=°F), `9` pressure/stress switch.
- **To Update a Switch:** Echo back the cached 20-byte package with byte `1` set to `0x01` and the target byte updated to `0x01` (on) or `0x02` (off).

---

### 3.11 Precise Sleep Data (`0xE0`)

**TX:** `[0xE0, dayOffset]` (`0`=today, `1`=yesterday, `2`=2 days ago)

**RX (Multi-Packet Stream):**
- Byte `0`: `0xE0`
- Byte `1`: remaining packets count (`0` marks final packet)
- Byte `2`: valid flag (`0` = no sleep data)
- Byte `3`: `dayOffset`
- Bytes `4..end`: concatenated stream chunks.

Concatenated payload contains TLV blocks framed by `0xA1 <lenLo> <lenHi> ...`:
- `0xA3 <len> <payload>`: Sleep summary
  - `0..3`: fall-asleep time (`MM, dd, HH, mm`)
  - `4..7`: wake time (`MM, dd, HH, mm`)
  - `9`: nightScore, `10`: deepSleepScore, `11`: sleepEfficiencyScore, `12`: fallAsleepEfficiencyScore, `13`: sleepTimeScore, `15`: sleepQuality
  - Sub-tail (`payload[17 .. len-2]`): UInt16 **LE** durations (minutes):
    - `[2..3]`: deepSleepMin
    - `[4..5]`: lightSleepMin
    - `[6..7]`: other/REM sleepMin
    - `[8..9]`: totalSleepMin
    - `[10..11]`: firstDeepSleepMin
    - `[12..13]`: nightTotalMin
    - `[14..15]`: nightDeepSleepMean
  - `payload[len-1]`: `sleepType` (`2` = ZhongKe 2-bit packed curve, else 16-bit curve)
- `0xA4 <len> <payload>`: `insomniaScore` (`[1]`), `insomniaCount` (`[2]`)
- `0xA5 <lenLo> <lenHi> <payload>`: Sleep curve
  - If `sleepType == 2`: each byte encodes 4× 2-bit stages (MSB first), mapping raw `3 -> 4`. Length in bytes is `ceil(rawLen / 4)`.
  - Otherwise: each 2-byte big-endian word yields stage `(word >> 13) & 0x07`.

---

### 3.12 Daily 5-Minute Origin Health Data (`0xDF`)

**TX:** `[0xDF, pkgLo, pkgHi, dayOffset, 0x00]` where `pkg = packageIndex + 1` (1-based).

**RX (Verified on live VITRO fw `00.42.07.00-5875`):**
- Sending `[0xDF, 0x01, 0x00, dayOffset, 0x00]` causes the band to **auto-stream all packages** until the end sentinel — do **not** send per-package `ORIGIN_NEXT` requests.
- End sentinel: `[0xDF, 0xFF, 0xFF, totalLo, totalHi, ...]` (e.g. `DF FF FF DD 00 ...` = 221 records complete).
- `subIndex == 0` is **metadata header only** (do NOT append to TLV buffer):
  - Bytes `1..2`: current package number (UInt16 **LE**)
  - Byte `3`: `0x00`
  - Bytes `4..5`: total packages (UInt16 **LE**, e.g. `0x00DD` = 221)
  - Byte `6`: total sub-packets (`N`, e.g. `2`)
  - Byte `13`: frame length (`205` bytes with large MTU)
- `subIndex 1..N`: concatenate bytes `4..end` into the TLV record buffer; when `subIndex == N`, parse and reset buffer.

**TLV Tags inside each record:**
| Tag | Meaning | Format |
|---|---|---|
| `0xB1` | Date/Time | `MM, dd, HH, mm` |
| `0xB2` | Steps/Activity | `steps(U16 BE), movement(U16 BE), distance(U16 BE), calories(U16 BE), -, wear(U8: 0x00=worn, 0x01/0x02=off-wrist)` |
| `0xB3` | Sleep data | byte array |
| `0xB4` | Pulse rate | 5× byte HR values (1 per min) |
| `0xB5` | Heart rate | 5× byte HR values (fallback when `0xB4` all 0) |
| `0xB6` | Respiration rate | byte array |
| `0xB7` | HRV / RR50 | `[0]` type, `[1..]` RR50 array (`0xFF` = invalid) |
| `0xB8` | Blood pressure | `systolic(U8), diastolic(U8)` |
| `0xB9` | SpO2 block | first 5 bytes: SpO2 % values (extra 5-byte slices for apnea/hypoxia if supported) |
| `0xC1` | Pressure / Stress | byte array |
| `0xC3` | Body / Surface Temp | `surfaceX10(U16 LE), bodyX10(U16 LE)` (`0x0000` = unavailable) |

---

### 3.14 Live Hardware Verification Log (`VITRO` FW `00.42.07.00-5875`)

Captured directly over WinRT BLE on a sample device (`AA:BB:CC:DD:EE:FF` anonymized):
- `0xA1` Auth RX: `A1 00 00 06 16 F3 00 42 07 00 00 01 FF EE DD CC BB AA 00 00` → `ack=6 (verified)`, `fw=00.42.07.00-5875`
- Unsolicited post-auth burst: `0xA7` (×4 capability flags: `wholeDayBloodOxygen`, `wholeDayHRV`, `bodyTemp=5`, `pressure=2`), `0xAD` (×2), `0xB8` (×2), `0xBD` (×1)
- `0xA0` Battery RX: `A0 00 00 00 46 01 46 01 ...` → `70%`, normal, voltage OK
- `0xA6` Time Read RX: `A6 07 EA 0C 19 12 19 31 01 ...` → `2026-12-25 18:25:49`, 24h
- `0xD8` Summary RX: `D8 00 60 01 00 00 F9 00 00 00 A9 00 00 00 ...` → `352 steps, 249 m, 169 kcal`
- `0xA8` Steps RX: `A8 00 00 01 60 00 ...` → `352 steps`
- `0xDF` Daily Stream: 221 auto-streamed records ending in `DF FF FF DD 00 ...`; verified real HR (`68`, `62`, `59 bpm`), SpO2 (`98%`, `96%`), HRV RR50 (`[90,82,84,77]`), BP (`116/84`), Stress (`13`), Surface/Body Temp (`34.2°C / 36.3°C`)

---

### 3.13 ECG Measurement (`0x93`) & Raw ADC Stream (`0x88` on `F0020002`)

**TX Start/Stop on `F0080003` (20-byte padded):**
- Start ECG: `[0x93, 0x01, 0x01, 0x01, 0x00, ...]`
- Stop ECG: `[0x93, 0x01, 0x02, 0x01, 0x00, ...]`

**Capability Flag (`0xA7`, Package 2 `b[19] == 0x02`):**
- `b[15]`: `ecgType` (`0x0B` = `11` on physical VITRO fw `00.42.07.00-5875`).

**RX Control / Progress (`0x93` on `F0080002`, `b[1] == 0x01`, `dataType = b[3]`, `progress = b[19]`):**
- `0x00`: `samplingFreq` UInt16 LE (`b[4..5]`), `waveFreq` UInt16 LE (`b[6..7]`).
- `0x01`: `wristStatus` (`b[4]`), `hr1` (`b[5]`), `hr2` (`b[6]`), `hrv` (`b[7]`, `0xFF`=invalid), `br1`/`br2` (`b[10..11]`), `wearStatus` (`b[12]`: `0`=contact OK, `1`=lead off), `QTc` UInt16 LE (`b[14..15]`).
- `0x02`: `leadOffType` (`b[4]`), `heartRate` (`b[13]`), `respRate` (`b[14]`), `hrv` (`b[15]`), `QTc` UInt16 LE (`b[16..17]`).
- `0x05`: Final diagnostic buffer chunks (`b[4]` index, `b[5]` total, `b[6..19]` 14 bytes).
- `0x04`: Recording complete (`buf[0]` leadOff, `buf[9]` HR, `buf[10]` RR, `buf[11]` HRV, `buf[12..13]` QTc UInt16 LE).

**RX Raw Waveform (`0x88` on `F0020002`, `b[1] != 0x01`):**
- Payload slice `b[1 ..< b.count - 4]` carries 3-byte big-endian signed 24-bit ADC words.
- For `ecgType == 11` (`0x0B`): sentinel `0xFFFFFF` is skipped; `mV = Double(signed24) * 1000.0 * 1.8 / (20.0 * 131072.0)`.

---

### 3.14 Multi-Alarm Sync (`0xB9`, CRC-16/MODBUS)

**TX Read:** `[0xB9, 0x03]` (padded to 20 bytes)
**TX Set / Delete (variable-length, min 20 bytes):**
- `inner = [0xB1, 0x08, alarmId, enabled(1/0), repeatMask(bit0=Mon..bit6=Sun), hour, minute, 0x30(set)/0x00(del), 0x00, 0x00, 0xB2, nameLen, ...utf8Name]`
- `a1Block = [0xA1, inner.count, ...inner]`
- `crc = CRC16_MODBUS(a1Block)` (init `0xFFFF`, poly `0xA001`)
- `frame = [0xB9, 0x02(set)/0x01(del), 0x01, 0x01, 0xA0, 0x02, crcLo, crcHi, ...a1Block]`

**RX:**
- `b[1] == 0x03 / 0x04 / 0x05`: One or more `0xA1` TLV alarm records starting at `b[4]`.
- `b[1] == 0x06`: Alarm deleted on band (`b[4]` = `alarmId`).
- `b[1] == 0x07`: Alarm toggled on band (`b[4]` = `alarmId`, `b[5]` = `enabled`).

---

### 3.15 Body Composition / BIA (`0x93 0x04`)

**Capability Flag (`0xA7`, Package 4 `b[19] == 0x04`):**
- `b[2]`: `bodyCompositionType` (`0x01` enabled on physical VITRO fw `00.42.07.00-5875`).

**TX Start/Stop on `F0080003` (20-byte padded):**
- Start BIA: `[0x93, 0x04, 0x01, 0x00, ...]` (send current `0xA3` height/weight/age/sex profile first).
- Stop BIA: `[0x93, 0x04, 0x02, 0x00, ...]`

**RX (`0x93 0x04` on `F0080002`):**
- `b[3] == 0x00` (progress): `b[4]` = percent (`0–100`), `b[5]` = lead status (`0` contact OK, `1` lead off).
- `b[3] == 0x01` (multi-packet result): `b[4]` = chunk index, `b[5]` = total chunks, `b[6..19]` = payload bytes concatenated.
- Assembled buffer holds 14 consecutive `UInt16 LE` values starting at offset `2` (`÷ 10.0`):
  BMI, Body Fat %, Fat Mass (kg), Lean Body Mass (kg), Muscle Rate %, Muscle Mass (kg), Subcutaneous Fat %, Body Water %, Water Mass (kg), Skeletal Muscle Rate %, Bone Mass (kg), Protein Rate %, Protein Mass (kg), Basal Metabolic Rate (kcal).
- Optional timestamp block at offset `30`: `[0xA1, 0x07, yy-2000, MM, dd, HH, mm, ss]`.

---

### 3.16 Disconnect (`0xAF`) & Factory Reset (`0xF1`)

- **Disconnect:** `[0xAF, 0x00]`
- **Factory Reset (destructive!):** `[0xF1, 0x80]` (not exposed as an accidental button)
