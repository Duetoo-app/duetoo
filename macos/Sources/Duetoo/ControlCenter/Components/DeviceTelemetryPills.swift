import DuetooCore
import SwiftUI

/// Status, transport/latency, and battery pills displayed on the Devices Hub hero card.
struct DeviceTelemetryPills: View {
    let row: DeviceRow
    let telemetry: DeviceTelemetry?
    let latencyMs: Int?

    var body: some View {
        HStack(spacing: 8) {
            statusPill
            if row.status == .connected {
                transportPill
            }
            if row.status == .connected, let battery = telemetry?.batteryPercent {
                batteryPill(percent: battery, isCharging: telemetry?.isCharging ?? false)
            }
        }
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
                .shadow(
                    color: row.status == .connected ? BrandTheme.emerald.opacity(0.65) : .clear,
                    radius: 3
                )

            Text(statusLabel)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(statusTextColor)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(statusPillBackground))
        .overlay(Capsule().stroke(statusPillBorder, lineWidth: 1))
    }

    private var transportPill: some View {
        let transportLabel = ControlCenterPresenter.shortTransportLabel(row.transport)
        let iconName = row.transport == .usbCable ? "cable.connector" : "wifi"
        let text = latencyMs.map { "\(transportLabel) · \($0)ms" } ?? transportLabel

        return HStack(spacing: 5) {
            Image(systemName: iconName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(BrandTheme.muted)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(BrandTheme.cream.opacity(0.88))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(BrandTheme.inkRaised))
        .overlay(Capsule().stroke(BrandTheme.hairline, lineWidth: 1))
    }

    private func batteryPill(percent: Int, isCharging: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: batterySymbol(percent: percent, isCharging: isCharging))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(
                    isCharging
                        ? BrandTheme.emerald
                        : (percent <= 15 ? Color.red.opacity(0.9) : BrandTheme.muted)
                )
            Text("\(percent)%")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(BrandTheme.cream.opacity(0.88))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(BrandTheme.inkRaised))
        .overlay(Capsule().stroke(BrandTheme.hairline, lineWidth: 1))
    }

    private var statusColor: Color {
        switch row.status {
        case .connected: return BrandTheme.emerald
        case .pendingApproval: return BrandTheme.copper
        case .trusted: return BrandTheme.muted.opacity(0.55)
        }
    }

    private var statusLabel: String {
        switch row.status {
        case .connected: return "Connected"
        case .pendingApproval: return "Pending"
        case .trusted: return "Standby"
        }
    }

    private var statusTextColor: Color {
        switch row.status {
        case .connected: return BrandTheme.emerald
        case .pendingApproval: return BrandTheme.sand
        case .trusted: return BrandTheme.muted
        }
    }

    private var statusPillBackground: Color {
        switch row.status {
        case .connected: return Color(hex: 0x13261E)
        case .pendingApproval: return Color(hex: 0x2A1F16)
        case .trusted: return BrandTheme.inkRaised
        }
    }

    private var statusPillBorder: Color {
        switch row.status {
        case .connected: return BrandTheme.emerald.opacity(0.32)
        case .pendingApproval: return BrandTheme.copper.opacity(0.35)
        case .trusted: return BrandTheme.hairline
        }
    }

    private func batterySymbol(percent: Int, isCharging: Bool) -> String {
        if isCharging { return "battery.100.bolt" }
        switch percent {
        case 85...100: return "battery.100"
        case 60..<85: return "battery.75"
        case 35..<60: return "battery.50"
        case 15..<35: return "battery.25"
        default: return "battery.0"
        }
    }
}
