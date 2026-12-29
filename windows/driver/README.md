# Duetoo Virtual Display Driver (`IddCx` UMDF2 — Spec 035)

This directory is reserved for the native C++20 **UMDF2 Indirect Display Driver (`DuetooIdd`)** built with the Windows Driver Kit (WDK) in **Spec 035**.

Keeping the driver isolated under `windows/driver/` guarantees that user-mode `Duetoo.exe` builds and tests (`Duetoo.Windows.sln`) stay fast and never block on WDK installation.
