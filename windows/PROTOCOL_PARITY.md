# Windows 11 Host Protocol Parity Contract

Every Windows 11 host implementation MUST pass 100% byte-for-byte round-trip verification against the shared fixtures in `protocol/fixtures/` before any PR touching `windows/` can merge.

## 1. Transport, Handshake & Security Parity

- **TCP port:** `7100` (binds all interfaces; USB cable works identically via `adb reverse tcp:7100 tcp:7100`).
- **mDNS service:** `_duetoo._tcp.` with TXT keys `dn` (host display name), `id` (host ID hex), `v` (protocol version).
- **Handshake:** `HELLO v3` (`magic = "DUET"`, `version = 3`) + `HACK` / `HREJ` + P-256 ephemeral ECDH key exchange + 6-digit SAS / QR pairing + `ChaCha20-Poly1305` sealed frames (Spec 015).
- **Permission Gate (Spec 012 & Spec 028 D3=A):** When a trusted device is set to `View only` (`DevicePermission = 0`), the host MUST drop all inbound `TouchEvent` and `0x0034 PEN_STYLUS` (`PEN_EVENT`) messages and release any active synthetic pointer/pen contact immediately.

## 2. Spec 029 Control Capabilities Parity Table

| Capability ID | Name | Shared Fixture | Windows Host Responsibility |
|---|---|---|---|
| `0x0001` | `CORE` | `protocol/fixtures/control-v1.json`, `control-scenarios-v1.json` | Multiplexed control channel, flow-control windows, keepalive `PING`/`PONG` |
| `0x0010` | `FILE_TRANSFER` | `protocol/fixtures/file-transfer-v1.json` | Bidirectional File Drop into `%USERPROFILE%\Downloads\Duetoo` |
| `0x0011` | `CLIPBOARD` | `protocol/fixtures/clipboard-v1.json` | Opt-in `AddClipboardFormatListener` Win32 clipboard sync |
| `0x0020` | `NOTIFICATIONS` | `protocol/fixtures/notifications-v1.json` | Windows Toast notifications (`ToastNotificationManager`) for Android alerts |
| `0x0030` | `REVERSE_CAST` | `protocol/fixtures/reverse-cast-v1.json`, `cast-annexb-v1.json` | Media Foundation H.264/HEVC decode into a native WinUI window |
| `0x0031` | `REVERSE_CAST_INPUT` | `protocol/fixtures/reverse-cast-input-v1.json` | Mouse/keyboard/nav forwarding to Android during Reverse Cast |
| `0x0032` | `SHARED_KM` | `protocol/fixtures/shared-km-v1.json` | `WH_MOUSE_LL` / `WH_KEYBOARD_LL` edge-crossing shared mouse & keyboard |
| `0x0033` | `WEBCAM_MIC` | `protocol/fixtures/webcam-mic-v1.json` | Virtual Camera Frame Server (`IMFVirtualCamera`) from Android camera |
| `0x0034` | `PEN_STYLUS` | `protocol/fixtures/pen-stylus-v1.json` | `InjectSyntheticPointerInput` (`POINTER_TYPE_PEN`): linear `0..65535` → `0..1024` Windows pressure, `tiltX`/`tiltY` `-90..90` degrees, hover, eraser, barrel buttons |
| `0x0040` | `DEVICE_HUB` | *(wire messages in `DeviceHubMessages`)* | Live device telemetry & 1-tap feature launch from Control Center |

## 3. Pen Stylus Mapping on Windows 11 (`0x0034 PEN_STYLUS`)

When receiving `0x0001 PEN_EVENT` (15 bytes big-endian):
- `normX`, `normY` (`0..65535`) → mapped onto the device's bound monitor `RECT` (`ptPixelLocation`).
- `pressure` (`0..65535`, linear per Spec 028 D4=A) → scaled linearly to Win32 `POINTER_PEN_INFO.pressure` (`0..1024`).
- `tiltX`, `tiltY` (`-90..90` degrees) → passed directly to `POINTER_PEN_INFO.tiltX` / `tiltY`.
- `toolType == 1 (ERASER)` → set `PEN_FLAG_ERASER` in `penFlags`.
- `buttons & 0x01` → set `PEN_FLAG_BARREL` in `penFlags`.
- `action == HOVER_ENTER / HOVER_MOVE` → `POINTER_FLAG_INRANGE | POINTER_FLAG_UPDATE` (without `POINTER_FLAG_INCONTACT`).
- `action == DOWN / MOVE` → `POINTER_FLAG_INRANGE | POINTER_FLAG_INCONTACT | POINTER_FLAG_DOWN/UPDATE`.
- `action == UP / CANCEL` → `POINTER_FLAG_UP` (or `POINTER_FLAG_CANCELED`).
