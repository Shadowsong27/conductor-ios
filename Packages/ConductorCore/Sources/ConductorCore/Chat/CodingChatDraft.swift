import Foundation

public struct CodingChatDraft: Sendable, Equatable {
    public enum Workspace: Sendable, Equatable {
        case repository(id: String?)
        case newFolder
        case folder(path: String)
    }

    public var harness: CodingHarness
    public var workspace: Workspace
    public var worktree: Bool
    public var mode: CodingMode
    public var model: String
    public var effort: String
    public var label: String
    public var options: CodingChatOptions?

    public init(
        harness: CodingHarness = .claude,
        workspace: Workspace = .repository(id: nil),
        worktree: Bool = true,
        mode: CodingMode = .build,
        model: String = "",
        effort: String = "",
        label: String = "",
        options: CodingChatOptions? = nil
    ) {
        self.harness = harness
        self.workspace = workspace
        self.worktree = worktree
        self.mode = mode
        self.model = model
        self.effort = effort
        self.label = label
        self.options = options
    }

    public var buildAvailable: Bool {
        switch workspace {
        case .repository:
            return worktree
        case .newFolder, .folder:
            return true
        }
    }

    public func isHarnessReady(_ harness: CodingHarness) -> Bool {
        guard let options else {
            return true
        }
        return options.option(for: harness)?.chatReady == true
    }

    public var harnessReady: Bool {
        isHarnessReady(harness)
    }

    public mutating func selectReadyHarnessIfNeeded() {
        guard !harnessReady,
              let ready = options?.harnesses.first(where: { $0.chatReady })
        else {
            return
        }
        selectHarness(ready.harness)
    }

    public var request: CodingChatCreate? {
        guard harnessReady else {
            return nil
        }
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let labelValue: String? = trimmedLabel.isEmpty
            ? nil
            : String(trimmedLabel.prefix(80))
        let modelValue = trimmedNonEmpty(model)
        let effortValue = modelValue == nil ? nil : trimmedNonEmpty(effort)
        let modeValue: CodingMode = buildAvailable ? mode : .plan
        switch workspace {
        case .repository(let id):
            guard let repoId = trimmedNonEmpty(id) else {
                return nil
            }
            return CodingChatCreate(
                label: labelValue,
                harness: harness,
                model: modelValue,
                effort: effortValue,
                mode: modeValue,
                repoId: repoId,
                cwd: nil,
                worktree: worktree
            )
        case .newFolder:
            return CodingChatCreate(
                label: labelValue,
                harness: harness,
                model: modelValue,
                effort: effortValue,
                mode: modeValue,
                repoId: nil,
                cwd: nil,
                worktree: nil
            )
        case .folder(let path):
            guard let cwd = trimmedNonEmpty(path) else {
                return nil
            }
            return CodingChatCreate(
                label: labelValue,
                harness: harness,
                model: modelValue,
                effort: effortValue,
                mode: modeValue,
                repoId: nil,
                cwd: cwd,
                worktree: nil
            )
        }
    }

    public mutating func selectHarness(_ harness: CodingHarness) {
        self.harness = harness
        model = ""
        effort = ""
    }

    public mutating func selectWorkspace(_ workspace: Workspace) {
        self.workspace = workspace
        if case .folder = workspace {
            mode = .plan
        } else {
            mode = .build
        }
    }

    public mutating func selectModel(_ model: String) {
        self.model = model
        let offered = options?.option(for: harness)?
            .models.first { $0.model == model }?.efforts ?? []
        effort = CodingChatThreadCore.defaultEffort(current: effort, offered: offered)
    }

    public mutating func selectEffort(_ effort: String) {
        self.effort = effort
    }
}
