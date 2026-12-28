import Foundation
import SwiftUI
import UIKit
import ConductorCore

@MainActor
struct DecisionDetailView: View {
    @ObservedObject var model: DeskModel
    let decision: DeskDecision
    let credentials: ServerCredentials
    let transport: HTTPTransport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                contextSection
                if let brief = decision.brief, !brief.steps.isEmpty {
                    stepsSection(brief.steps)
                }
                if !decision.options.isEmpty {
                    optionsSection
                }
                wordsSection
                if let error = model.state.drafts[decision.id]?.error {
                    InlineErrorLine(text: error)
                }
                sendButton
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Decision")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ChatThreadView(
                        source: .decision(id: decision.id),
                        credentials: credentials,
                        transport: transport,
                        title: "Decision chat"
                    )
                } label: {
                    Label("Ask Conductor", systemImage: "bubble.left")
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(decision.title)
                .font(.headline)
                .foregroundStyle(Theme.foreground)
            Text(headerMetadata)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
        }
    }

    private var headerMetadata: String {
        var parts: [String] = []
        if let key = decision.projectKey, !key.isEmpty {
            parts.append(key)
        }
        let kind = decisionKindText(decision)
        if !kind.isEmpty {
            parts.append(kind)
        }
        let memberKeys = decision.members.compactMap { $0.itemKey }.filter { !$0.isEmpty }
        if !memberKeys.isEmpty {
            parts.append(memberKeys.joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var contextSection: some View {
        if let brief = decision.brief {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Context")
                if !brief.context.lead.isEmpty {
                    Text(brief.context.lead)
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                }
                ForEach(brief.context.bullets.indices, id: \.self) { index in
                    bulletRow(brief.context.bullets[index])
                }
                sectionTitle("Ask")
                    .padding(.top, 8)
                if !brief.ask.question.isEmpty {
                    Text(brief.ask.question)
                        .font(.subheadline)
                        .foregroundStyle(Theme.foreground)
                }
                ForEach(brief.ask.bullets.indices, id: \.self) { index in
                    bulletRow(brief.ask.bullets[index])
                }
            }
        } else if let context = decision.context, !context.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Context")
                Text(context)
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
            }
        }
    }

    private func bulletRow(_ bullet: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)
            Text(bullet)
                .font(.subheadline)
                .foregroundStyle(Theme.foreground)
        }
    }

    private func stepsSection(_ steps: [DeskStep]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Steps")
            ForEach(steps.indices, id: \.self) { index in
                stepRow(index: index, step: steps[index])
            }
        }
    }

    private func stepRow(index: Int, step: DeskStep) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text("\(index + 1).")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.mutedForeground)
                Text(step.text)
                    .font(.subheadline)
                    .foregroundStyle(Theme.foreground)
            }
            if let cmd = step.cmd, !cmd.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Text(cmd)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Theme.foreground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        UIPasteboard.general.string = cmd
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Copy command")
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .fill(Theme.card)
                )
            }
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Options")
            ForEach(decision.options, id: \.id) { option in
                optionRow(option)
            }
        }
    }

    private func optionRow(_ option: DeskOption) -> some View {
        let draft = model.state.drafts[decision.id]
        let isPicked = draft?.picked == option.id
        let isRecommended = decision.recommendation?.optionId == option.id
        let isSending = draft?.isSending ?? false
        return Button {
            model.setPicked(option.id, for: decision.id)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isPicked ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isPicked ? Theme.primary : Theme.mutedForeground)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(option.label)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.foreground)
                        if isRecommended {
                            Text("Recommended")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.foreground)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill(Theme.card)
                                )
                        }
                    }
                    ForEach(option.consequences.indices, id: \.self) { index in
                        Text(option.consequences[index])
                            .font(.footnote)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    if isRecommended, let why = decision.recommendation?.why, !why.isEmpty {
                        Text(why)
                            .font(.footnote)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .strokeBorder(isPicked ? Theme.primary : Theme.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSending)
    }

    private var wordsSection: some View {
        TextField(
            "Or answer in your own words",
            text: Binding(
                get: { model.state.drafts[decision.id]?.words ?? "" },
                set: { model.setWords($0, for: decision.id) }
            ),
            axis: .vertical
        )
        .font(.subheadline)
        .lineLimit(1...5)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
        .disabled(model.state.drafts[decision.id]?.isSending ?? false)
    }

    private var sendLabel: String {
        let picked = model.state.drafts[decision.id]?.picked
        if let picked, let option = decision.options.first(where: { $0.id == picked }) {
            return "Send: \(option.label)"
        }
        return "Send answer"
    }

    private var sendButton: some View {
        Button {
            Task { await send() }
        } label: {
            Text(sendLabel)
                .foregroundStyle(Theme.primaryForeground)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.primary)
        .disabled(!model.canSend(for: decision.id))
    }

    private func send() async {
        await model.answer(id: decision.id)
        if !model.state.decisions.contains(where: { $0.id == decision.id }) {
            dismiss()
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.mutedForeground)
    }
}
