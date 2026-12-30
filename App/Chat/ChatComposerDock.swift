import SwiftUI
import ConductorCore

/// The composer of Coding Chat and Epic Chat: the queue tray directly above one floating card.
/// The card holds a borderless input and a toolbar with the picker triggers on the left and
/// Stop (only while running) and Send on the right. Conductor Chat keeps its own composer.
@MainActor
struct ChatComposerDock<Controls: View>: View {
    static var queueTrayMaxHeight: CGFloat {
        156
    }

    @Binding var text: String
    let placeholder: String
    let focus: FocusState<Bool>.Binding
    let accessibilityId: String
    let isRunning: Bool
    let isStopping: Bool
    let canSend: Bool
    let editEnabled: Bool
    let queued: [CodingQueuedMessage]
    let removingIds: Set<String>
    let onEdit: (String) -> Void
    let onRemove: (String) -> Void
    let onSend: () -> Void
    let onStop: () -> Void
    let controls: Controls

    init(
        text: Binding<String>,
        placeholder: String,
        focus: FocusState<Bool>.Binding,
        accessibilityId: String,
        isRunning: Bool,
        isStopping: Bool,
        canSend: Bool,
        editEnabled: Bool = true,
        queued: [CodingQueuedMessage],
        removingIds: Set<String>,
        onEdit: @escaping (String) -> Void,
        onRemove: @escaping (String) -> Void,
        onSend: @escaping () -> Void,
        onStop: @escaping () -> Void,
        @ViewBuilder controls: () -> Controls
    ) {
        self._text = text
        self.placeholder = placeholder
        self.focus = focus
        self.accessibilityId = accessibilityId
        self.isRunning = isRunning
        self.isStopping = isStopping
        self.canSend = canSend
        self.editEnabled = editEnabled
        self.queued = queued
        self.removingIds = removingIds
        self.onEdit = onEdit
        self.onRemove = onRemove
        self.onSend = onSend
        self.onStop = onStop
        self.controls = controls()
    }

    var body: some View {
        VStack(spacing: 5) {
            if !queued.isEmpty {
                queueTray
            }
            composerCard
        }
        .padding(.top, 6)
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    /// The queue sits above the card and scrolls once it would pass the height cap, so a long queue
    /// does not cover the transcript above the keyboard.
    private var queueTray: some View {
        ScrollView {
            VStack(spacing: 5) {
                ForEach(queued, id: \.id) { item in
                    QueuedMessageCard(
                        message: item,
                        isBusy: removingIds.contains(item.id),
                        canEdit: editEnabled,
                        onEdit: { onEdit(item.id) },
                        onRemove: { onRemove(item.id) }
                    )
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxHeight: Self.queueTrayMaxHeight)
    }

    private var composerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(
                "",
                text: $text,
                prompt: Text(placeholder).foregroundStyle(Theme.mutedForeground),
                axis: .vertical
            )
            .lineLimit(1...5)
            .chatFont(.body)
            .foregroundStyle(Theme.foreground)
            .textFieldStyle(.plain)
            .focused(focus)
            .accessibilityIdentifier(accessibilityId)
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    controls
                }
                Spacer(minLength: 5)
                HStack(spacing: 0) {
                    if isRunning {
                        stopButton
                    }
                    sendButton
                }
            }
            .padding(.trailing, -3)
        }
        .padding(.top, 10)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    focus.wrappedValue ? Theme.primary.opacity(0.55) : Theme.border,
                    lineWidth: 1
                )
        )
        .shadow(color: Theme.cardShadow, radius: 10, x: 0, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-composer-card")
    }

    private var stopButton: some View {
        Button(action: onStop) {
            Image(systemName: "stop.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.destructive)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Theme.destructive.opacity(0.16)))
                .overlay(Circle().strokeBorder(Theme.destructive.opacity(0.45), lineWidth: 1))
                .frame(width: 38, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isStopping)
        .accessibilityLabel("Stop")
    }

    private var sendButton: some View {
        Button(action: onSend) {
            Image(systemName: "arrow.up")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(canSend ? Theme.primaryForeground : Theme.mutedForeground)
                .frame(width: 32, height: 32)
                .background(Circle().fill(canSend ? Theme.primary : Theme.accent))
                .frame(width: 38, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel("Send")
    }
}
