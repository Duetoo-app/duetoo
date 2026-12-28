# Duetoo Windows 11 Host (Spec 028 — Phase 28b)

This directory defines the architecture and protocol-parity contract for the native **Windows 11 Duetoo Host** (`windows/`).

The Windows host speaks the **exact same encrypted wire protocol** as the macOS host (`HELLO v3` + `ChaCha20-Poly1305` + Spec 029 `CTRL` capability channel), so the existing Duetoo Android app connects to Windows 11 with **zero Android changes**.

## Planned Module Architecture

| Layer | Windows 11 Technology | macOS Equivalent |
|---|---|---|
| Virtual Display (Extend) | **IddCx 1.10+** Indirect Display Driver (UMDF2) | `CGVirtualDisplay` (`VirtualDisplayManager.swift`) |
| Display Capture (Mirror & Extend) | **DXGI Desktop Duplication** (`IDXGIOutputDuplication`) | `ScreenCaptureKit` (`ScreenCaptureManager.swift`) |
| Hardware Video Encode | **Media Foundation** H.264 / HEVC (`MFT_CATEGORY_VIDEO_ENCODER`) | `VideoToolbox` (`VTCompressionSession`) |
| Touch & Pro Stylus Input | **`InjectSyntheticPointerInput`** (`POINTER_TYPE_TOUCH` & `POINTER_TYPE_PEN` with `pressure`, `tiltX`, `tiltY`, `PEN_FLAG_ERASER`, `PEN_FLAG_BARREL`) | `CGEvent` (`TouchInjector.swift`, `PenStylusInjector.swift`) |
| Discovery | **Win32 DNS-SD** (`DnsServiceRegister` for `_duetoo._tcp.local`, TXT `dn`/`id`/`v`) | `NWListener.Service` (`NetworkServer.swift`) |
| Pairing & Key Storage | **Windows Credential Manager / DPAPI** + `libsodium` / CNG `ChaCha20-Poly1305` + `X25519` | `Keychain` + `CryptoKit` |
| UI & Tray | **WinUI 3** System Tray + Control Center | `AppKit` Menu Bar + `SwiftUI` Control Center |

## Solution Layout (Milestone 3 — Spec 032)

```text
windows/
├── Duetoo.Windows.sln
├── Directory.Build.props
├── src/
│   ├── Duetoo.Core/               # Pure protocol, crypto, policy (net8.0, TreatWarningsAsErrors)
│   ├── Duetoo.Windows.Platform/   # Win32/WinRT/DXGI/MF/DNS-SD adapters (net8.0-windows10.0.19041.0)
│   └── Duetoo.Windows.App/        # Desktop host executable (Duetoo.exe)
├── tests/
│   └── Duetoo.Core.Tests/         # xUnit + Coverlet + shared protocol/fixtures/*.json tests
├── driver/                        # Reserved for UMDF2 IddCx virtual display driver (Spec 035)
└── scripts/
    └── build-windows.ps1          # Restore, build, test, publish self-contained Duetoo.exe
```

## Build Prerequisites (`windows-latest` CI Runner)

Building and testing the Windows host requires:
1. **.NET 8 SDK** (for `Duetoo.Windows.sln` — built automatically by `.github/workflows/windows.yml`)
2. Visual Studio 2022 + Windows 11 SDK + **Windows Driver Kit (WDK)** (for the `IddCx` UMDF2 virtual display driver in Spec 035)
3. Shared wire-protocol fixture verification against every vector in [`../protocol/fixtures/`](../protocol/fixtures/)

Local/CI command:

```powershell
pwsh -File windows/scripts/build-windows.ps1 -Configuration Release -PublishSingleFile
```

See [`PROTOCOL_PARITY.md`](PROTOCOL_PARITY.md) for the exact capability IDs, wire framing, and fixture verification checklist that the Windows host CI job must pass before shipping.
