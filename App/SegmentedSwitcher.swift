import SwiftUI

/// A segmented control in the board's look: a track on the page background, and an active segment on a card.
/// The native segmented picker cannot take theme colours, so the app uses this one.
struct SegmentedSwitcher<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var count: ((Option) -> Int?)? = nil

    init(
        options: [Option],
        selection: Binding<Option>,
        title: @escaping (Option) -> String,
        count: ((Option) -> Int?)? = nil
    ) {
        self.options = options
        self._selection = selection
        self.title = title
        self.count = count
    }

    var body: some View {
        ZStack {
            // The visible track stays compact: 2 pt padding around the 30 pt segments.
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .fill(Theme.background)
                .frame(height: 34)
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
        .padding(.horizontal, 16)
        .padding(.vertical, 3)
    }

    private func segment(for option: Option) -> some View {
        let isSelected = option == selection
        let countValue = count?(option)
        return Button {
            selection = option
        } label: {
            HStack(spacing: 6) {
                Text(title(option))
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Theme.foreground : Theme.mutedForeground)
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
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius - 2, style: .continuous)
                    .fill(isSelected ? Theme.card : Color.clear)
            )
            // The visible segment is 30 pt; the tap area inside the label is at least 44 pt.
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title(option))
        .accessibilityValue(countValue.map { "\($0)" } ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
