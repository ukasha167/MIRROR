import MirrorRenderer
import SwiftUI

/// One cell wide and two high. It fills from below. As on an iPhone, a drag moves it from where it is, so it does not jump
/// under the pointer. A click without a drag moves it to that place.
struct QuickSlider<Sign: View>: View {
    let name: String
    let value: Double?
    /// Of the sign on the light part.
    let tint: Color
    let layout: QuickSettingsLayout
    @ViewBuilder let sign: () -> Sign
    let onHold: (Bool) -> Void
    let onChange: (Double) -> Void
    /// The value under the hand at the start of a drag.
    @State private var start: Double?

    private var share: CGFloat { CGFloat((value ?? 0) / 100) }
    private var percent: String { value.map { "\(Int($0.rounded()))%" } ?? words("Unavailable") }
    private var corner: CGFloat { layout.cell / 2 }

    var body: some View {
        let height = layout.double
        ZStack {
            Rectangle().fill(.white.opacity(0.001))
            picture(.white)
            // The light part cuts through the sign, so the sign is readable at every place.
            ZStack {
                Color.white
                picture(tint)
            }
            .mask(alignment: .bottom) { Rectangle().frame(height: height * share) }
        }
        .frame(width: layout.cell, height: height)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .modifier(QuickGlass(shape: RoundedRectangle(cornerRadius: corner, style: .continuous)))
        .scaleEffect(start != nil && !MotionSettings.reducesMotion ? 1.04 : 1)
        .animation(.spring(duration: 0.3), value: start != nil)
        // A click, and what the phone says, move it softly. The hand moves it itself.
        .animation(start == nil ? .easeOut(duration: 0.2) : nil, value: value)
        .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { drag in
                guard let value else { return }
                let from = start ?? value
                if start == nil {
                    start = value
                    onHold(true)
                }
                guard Self.isDrag(drag.translation) || value != from else { return }
                onChange(Self.value(from: from, moved: drag.translation.height, height: height))
            }
            .onEnded { drag in
                guard let from = start else { return }
                start = nil
                if !Self.isDrag(drag.translation), value == from { onChange(Double(1 - drag.location.y / height) * 100) }
                onHold(false)
            })
        .help("\(name): \(percent)")
        .opacity(value == nil ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(percent)
        .accessibilityAdjustableAction { direction in
            guard let value else { return }
            onChange(value + (direction == .increment ? 10 : -10))
        }
    }

    private func picture(_ colour: Color) -> some View {
        sign()
            .font(.system(size: layout.cell * 0.36, weight: .medium))
            .foregroundStyle(colour)
            .frame(width: layout.cell, height: layout.cell * 0.4)
            .padding(.bottom, layout.cell * 0.28)
            .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private static func isDrag(_ moved: CGSize) -> Bool { abs(moved.height) >= 3 }
}

extension QuickSlider {
    /// `moved`: downwards, in points.
    nonisolated static func value(from start: Double, moved: CGFloat, height: CGFloat) -> Double {
        guard height > 0 else { return start }
        return min(max(start - Double(moved / height) * 100, 0), 100)
    }
}
