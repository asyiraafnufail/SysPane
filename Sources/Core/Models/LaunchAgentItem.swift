import Foundation

public enum LaunchAgentScope: String, Equatable, Sendable {
    case userAgent
    case systemAgent
    case systemDaemon
}

public enum LaunchAgentState: Equatable, Sendable {
    case loaded(pid: Int?)
    case idle
}

public struct LaunchAgentItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let scope: LaunchAgentScope
    public let state: LaunchAgentState
    public let plistURL: URL
    public let program: String?
    public let runAtLoad: Bool
    public let disabled: Bool

    public init(
        id: String,
        label: String,
        scope: LaunchAgentScope,
        state: LaunchAgentState,
        plistURL: URL,
        program: String?,
        runAtLoad: Bool,
        disabled: Bool
    ) {
        self.id = id
        self.label = label
        self.scope = scope
        self.state = state
        self.plistURL = plistURL
        self.program = program
        self.runAtLoad = runAtLoad
        self.disabled = disabled
    }
}
