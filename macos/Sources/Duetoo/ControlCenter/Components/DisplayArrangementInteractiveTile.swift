import DuetooCore
import SwiftUI

/// Draggable Duetoo tablet/phone tile used inside `DisplayArrangementCanvas`.
///
/// Only displays in **Extend** mode (`isDraggable == true`) may be dragged to
/// reposition the real macOS virtual display topology. Mirrored devices stay
/// tap-to-select only.
struct DisplayArrangementInteractiveTile: View {
    let display: ControlCenterConnectedDisplay
    let compact: Bool
    let isDraggable: Bool
    let onSelect: () -> Void
    let onDragChanged: (CGSize) -> Void
    let onDragEnded: (CGSize) -> Void

    @State private var dragOffset: CGSize = .zero
    @State private var isDragging = false

    var body: some View {
        tileContent
            .offset(dragOffset)
            .scaleEffect(isDragging ? 1.04 : 1.0)
            .zIndex(isDragging ? 10 : 0)
            .shadow(
                color: isDragging ? BrandTheme.copper.opacity(0.45) : .clear,
                radius: isDragging ? 16 : 0,
                y: isDragging ? 6 : 0
            )
            .contentShape(Rectangle())
            .onTapGesture {
                onSelect()
            }
            .gesture(
                isDraggable ? dragGesture : nil
            )
            .animation(.easeOut(duration: 0.14), value: isDragging)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    onSelect()
                }
                dragOffset = value.translation
                onDragChanged(value.translation)
            }
            .onEnded { value in
                let finalTranslation = value.translation
                isDragging = false
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    dragOffset = .zero
                }
                onDragEnded(finalTranslation)
            }
    }

    private var tileContent: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11)
                    .fill(
                        LinearGradient(
                            colors: display.isSelected || isDragging
                                ? [Color(hex: 0x2C231A), Color(hex: 0x16171C)]
                                : [Color(hex: 0x221E1B), Color(hex: 0x14161B)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .stroke(
                                (display.isSelected || isDragging)
                                    ? BrandTheme.copper
                                    : Color.white.opacity(0.16),
                                lineWidth: (display.isSelected || isDragging) ? 1.8 : 1.2
                            )
                    )
                    .shadow(
                        color: display.isSelected ? BrandTheme.copper.opacity(0.32) : .clear,
                        radius: 10
                    )

                VStack(spacing: 3) {
                    Text("[\(display.displayIndex)]")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(BrandTheme.copperGradient)
                    Text(display.deviceName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 12)
                    Text(isDraggable ? display.modeTitle : "\(display.modeTitle) · Fixed")
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(BrandTheme.muted)
                        .lineLimit(1)
                }
                .padding(.top, 8)

                VStack {
                    HStack {
                        if display.isStreaming {
                            Circle()
                                .fill(BrandTheme.emerald)
                                .frame(width: 6, height: 6)
                                .shadow(color: BrandTheme.emerald.opacity(0.7), radius: 3)
                                .padding(.leading, 2)
                        }
                        Spacer()
                        Text(display.modeBadge)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(BrandTheme.sand)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color(hex: 0x2A1F16).opacity(0.85)))
                            .overlay(Capsule().stroke(BrandTheme.copper.opacity(0.4), lineWidth: 1))
                    }
                    Spacer()
                }
                .padding(8)
            }
            .frame(width: compact ? 184 : 196, height: 128)

            DisplayArrangementSpecPill(
                text: display.specPill,
                isHighlighted: display.isSelected || isDragging
            )
        }
    }
}

/// Dashed warm copper ghost badge showing the magnetic snap edge while dragging.
struct DisplayArrangementSnapGhost: View {
    let edge: DisplayArrangementGeometry.SnapEdge
    let compact: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: iconName)
                .font(.system(size: 10, weight: .semibold))
            Text("Dock \(edge.rawValue.capitalized)")
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(BrandTheme.sand)
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .background(
            Capsule().fill(Color(hex: 0x2A1F16).opacity(0.92))
        )
        .overlay(
            Capsule().stroke(
                BrandTheme.copper.opacity(0.75),
                style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])
            )
        )
        .frame(maxWidth: compact ? 160 : 200)
    }

    private var iconName: String {
        switch edge {
        case .left: return "arrow.left.to.line"
        case .right: return "arrow.right.to.line"
        case .top: return "arrow.up.to.line"
        case .bottom: return "arrow.down.to.line"
        }
    }
}
