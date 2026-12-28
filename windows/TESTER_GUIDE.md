# Duetoo for Windows — Beta Tester Guide (Spec 044)

Thank you for testing **Duetoo for Windows** with your Android tablet!

## 1. Requirements
- **PC:** Windows 10 (22H2+) or Windows 11 (x64)
- **Tablet / Phone:** Android device with the **Duetoo APK** installed
- **Connection:** Same Wi-Fi network **or** USB cable (`adb reverse tcp:7100 tcp:7100`)

## 2. Installing (`DuetooSetup-<version>-x64.exe`)
1. Download `DuetooSetup-<version>-x64.exe` (or the portable `.zip`).
2. Because this is an **unsigned beta build**, Windows SmartScreen may show *"Windows protected your PC"* — click **More info → Run anyway**.
3. Follow the installer steps. It automatically adds the Windows Firewall rule for **TCP port 7100**.

## 3. Running Quick Self-Checks
```powershell
Duetoo.exe --version
Duetoo.exe --smoke-test
Duetoo.exe --test-capture
```

## 4. Pairing & Live Mirror Test
1. Launch **Duetoo** on Windows. It prints your PC name, Host ID, IPv4 addresses, and advertises `_duetoo._tcp.local`.
2. Open **Duetoo** on your Android tablet and pick your Windows PC.
3. Compare the **6-digit SAS code** shown on both screens, then type **`y`** + Enter in the Windows window.
4. Confirm encrypted Mirror video starts on the tablet.
5. Disconnect and reconnect — trusted reconnect should work **automatically with zero code**.

## 5. What to Share in Bug Reports
- Windows version (`winver`) & Android tablet model / Android version
- Connection type (`Wi-Fi` or `USB`)
- Console output from `Duetoo.exe` (copy/paste or screenshot)
- Whether `--test-capture` succeeded
