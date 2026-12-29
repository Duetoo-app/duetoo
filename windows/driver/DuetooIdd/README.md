# DuetooIdd — UMDF2 Indirect Display Driver (Spec 035)

Minimal C++20 `IddCx` 1.10+ virtual display driver scaffold providing true **Extend Mode** on Windows 10/11.

## IPC Control Protocol (Named Pipe `\\.\pipe\DuetooIddControl`)
- `PLUG <id> <width> <height> <refreshHz> <dpi>` → creates a virtual monitor bound to the client process PID.
- `UNPLUG <id>` → removes the virtual monitor.
- `STATUS` → returns driver version & active monitor count.
- **Orphan-display safety:** on pipe disconnect or heartbeat timeout (> 2 s), the driver automatically unplugs every monitor owned by the disconnected PID.

## Building & Beta Testing
Requires Visual Studio 2022 + Windows 11 SDK + **Windows Driver Kit (WDK)**.
For unsigned beta testing, run `scripts/install-driver.ps1` on a test-signing-enabled Windows PC; public releases use Microsoft attestation / EV signing.
