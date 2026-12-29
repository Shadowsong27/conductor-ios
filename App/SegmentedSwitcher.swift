import SwiftUI

/// A segmented control in the board's look: a track on the page background, and an active segment on a card.
/// The native segmented picker cannot take theme colours, so the app uses this one.
struct SegmentedSwitcher<Option: Hashable>: View {
    enum Size {
        case regular
        case compact

        var trackHeight: CGFloat {
            self == .regular ? 34 : 28
        }

        var segmentHeight: CGFloat {
            self == .regular ? 30 : 24
        }

        var verticalPadding: CGFloat {
            self == .regular ? 3 : 0
        }

        var font: Font {
            self == .regular ? .subheadline : .footnote
        }
    }

    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var count: ((Option) -> Int?)? = nil
    var activeColor: ((Option) -> Color)? = nil
    var size: Size = .regular
    var horizontalInset: CGFloat = 16

    init(
        options: [Option],
        selection: Binding<Option>,
        title: @escaping (Option) -> String,
        count: ((Option) -> Int?)? = nil,
        activeColor: ((Option) -> Color)? = nil,
        size: Size = .regular,
        horizontalInset: CGFloat = 16
    ) {
        self.options = options
        self._selection = selection
        self.title = title
        self.count = count
        self.activeColor = activeColor
        self.size = size
        self.horizontalInset = horizontalInset
    }

    var body: some View {
        ZStack {
            // The visible track stays compact: 2 pt padding around the segments.
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .fill(Theme.background)
                .frame(height: size.trackHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: 1)
                )
            HStack(spacing: 2) {
                ForEach(options, id: \.self) { option in
                    segment(for: option)
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(.horizontal, horizontalInset)
        .padding(.vertical, size.verticalPadding)
    }

    private func segment(for option: Option) -> some View {
        let isSelected = option == selection
        let countValue = count?(option)
        return Button {
            selection = option
        } label: {
            HStack(spacing: 6) {
                Text(title(option))
                    .font(size.font.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(
                        isSelected
                            ? (activeColor?(option) ?? Theme.foreground)
                            : Theme.mutedForeground
                    )
                if let countValue {
                    Text("\(countValue)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(isSelected ? Theme.primary : Theme.mutedForeground)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule()
                                .fill(isSelected ? Theme.pillActiveBackground : Theme.accent)
                        )
                }
            }
            .frame(maxWidth: .infinity, minHeight: size.segmentHeight)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius - 2, style: .continuous)
                    .fill(isSelected ? Theme.card : Color.clear)
            )
            // The visible segment is the size's segment height; the tap area inside the label is at least 44 pt.
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(title(option))
        .accessibilityValue(countValue.map { "\($0)" } ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
