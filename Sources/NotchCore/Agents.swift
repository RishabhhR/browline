import Foundation

/// What one coding agent session is doing. Holds no prompts, replies or file contents.
public struct AgentSession: Codable, Equatable, Identifiable, Sendable {
    public enum State: String, Codable, Sendable { case working, waiting, finished, failed }
    public enum Agent: String, Codable, CaseIterable, Sendable {
        case claude, codex
        public var name: String { self == .claude ? "Claude Code" : "Codex" }
    }

    public var agent: Agent
    public var session: String
    public var folder: String
    public var state: State
    public var date: Date
    /// The app the agent runs in, such as Terminal.
    public var host: String?

    public var id: String { "\(agent.rawValue)-\(session)" }

    public init(agent: Agent, session: String, folder: String, state: State, date: Date, host: String? = nil) {
        (self.agent, self.session, self.folder, self.state, self.date, self.host) = (agent, session, folder, state, date, host)
    }

    public enum Change: Equatable { case set(AgentSession), remove(id: String), ignore }

    /// Reads what an agent sends to a hook.
    public static func change(agent: Agent, input: Data, now: Date = .now, host: String? = nil) -> Change {
        guard let o = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
              let event = o["hook_event_name"] as? String,
              let raw = o["session_id"] as? String else { return .ignore }
        // It becomes a file name.
        let session = String(raw.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }.prefix(80))
        guard !session.isEmpty else { return .ignore }
        let state: State
        switch event {
        case "UserPromptSubmit", "PostToolUse", "PostToolUseFailure": state = .working
        case "PermissionRequest": state = .waiting
        case "Notification":
            guard ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"].contains(o["notification_type"] as? String) else { return .ignore }
            state = .waiting
        case "Stop", "Interrupt": state = .finished
        case "StopFailure": state = .failed
        case "SessionEnd": return .remove(id: "\(agent.rawValue)-\(session)")
        default: return .ignore
        }
        let folder = ((o["cwd"] as? String ?? "") as NSString).lastPathComponent
        return .set(AgentSession(agent: agent, session: session, folder: String(folder.prefix(80)), state: state, date: now, host: host))
    }

    /// Keeps the name a session started with: an agent reports the folder of each command, which moves around.
    public func following(_ old: AgentSession?) -> AgentSession {
        guard let old, old.id == id else { return self }
        var s = self
        if !old.folder.isEmpty { s.folder = old.folder }
        s.host = host ?? old.host
        return s
    }

    /// Agents don't report being interrupted or killed, so an old "working" stops counting.
    public func isStale(now: Date = .now) -> Bool {
        now.timeIntervalSince(date) > (state == .working ? 30 * 60 : 4 * 3600)
    }
}

/// Adds and removes Browline's entries in an agent's hooks file, and leaves everything else as it was.
public enum HookFile {
    static let events: [AgentSession.Agent: [String]] = [
        .claude: ["UserPromptSubmit", "PostToolUse", "PostToolUseFailure", "PermissionRequest", "Notification", "Stop", "StopFailure", "SessionEnd"],
        .codex: ["UserPromptSubmit", "PostToolUse", "PermissionRequest", "Stop", "Interrupt", "SessionEnd"],
    ]

    public static func isConnected(_ text: String, script: String) -> Bool {
        guard case .object(let hooks)? = (try? JSONText(text))?["hooks"] else { return false }
        return hooks.contains { ours($0.1, script) }
    }

    public static func connect(_ text: String, agent: AgentSession.Agent, script: String) throws -> String {
        var root = try JSONText(try disconnect(text, script: script))
        var hooks: [(String, JSONText)] = []
        if case .object(let existing)? = root["hooks"] { hooks = existing }
        // Three seconds is the most Codex allows for some events, and plenty: the script takes a twentieth of one.
        // Codex approves the exact text of a hook, so changing any of this makes people approve it again.
        // Does nothing, quietly, if Browline has been deleted.
        let command = "[ ! -x \"\(script)\" ] || \"\(script)\" \(agent.rawValue)"
        let entry = JSONText.object([("hooks", .array([.object([("type", .string("command")), ("command", .string(command)), ("timeout", .raw("3"))])]))])
        for event in events[agent]! {
            if let i = hooks.firstIndex(where: { $0.0 == event }) {
                guard case .array(let list) = hooks[i].1 else { throw JSONText.Problem() }
                hooks[i].1 = .array(list + [entry])
            } else { hooks.append((event, .array([entry]))) }
        }
        root["hooks"] = .object(hooks)
        return root.text + "\n"
    }

    public static func disconnect(_ text: String, script: String) throws -> String {
        var root = try JSONText(text.allSatisfy(\.isWhitespace) ? "{}" : text)
        guard case .object = root else { throw JSONText.Problem() }
        guard let current = root["hooks"] else { return root.text + "\n" }
        guard case .object(let hooks) = current else { throw JSONText.Problem() }
        let kept = hooks.compactMap { name, value -> (String, JSONText)? in
            guard case .array(let list) = value, ours(value, script) else { return (name, value) }
            let rest = list.filter { !ours(.array([$0]), script) }
            return rest.isEmpty ? nil : (name, .array(rest))
        }
        root["hooks"] = kept.isEmpty && !hooks.isEmpty ? nil : .object(kept)
        return root.text + "\n"
    }

    private static func ours(_ groups: JSONText, _ script: String) -> Bool {
        guard case .array(let list) = groups else { return false }
        return list.contains { group in
            guard case .array(let handlers)? = group["hooks"] else { return false }
            return handlers.contains { if case .string(let c)? = $0["command"] { c.contains(script) } else { false } }
        }
    }
}

/// JSON that keeps its key order and its numbers exactly as written, so editing someone's settings file doesn't shuffle it.
public indirect enum JSONText {
    case object([(String, JSONText)]), array([JSONText]), string(String), raw(String)

    public struct Problem: Error {}

    public init(_ text: String) throws {
        // Foundation checks the syntax, so the reader below only has to split it up.
        guard let data = text.data(using: .utf8), (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) != nil else { throw Problem() }
        var reader = Reader(s: Array(data))
        self = try reader.value()
    }

    subscript(key: String) -> JSONText? {
        get { if case .object(let o) = self { o.first { $0.0 == key }?.1 } else { nil } }
        set {
            guard case .object(var o) = self else { return }
            if let i = o.firstIndex(where: { $0.0 == key }) {
                if let newValue { o[i].1 = newValue } else { o.remove(at: i) }
            } else if let newValue { o.append((key, newValue)) }
            self = .object(o)
        }
    }

    public var text: String { write(0) }

    private func write(_ depth: Int) -> String {
        let pad = String(repeating: "  ", count: depth + 1), end = String(repeating: "  ", count: depth)
        switch self {
        case .raw(let r): return r
        case .string(let s): return Self.quote(s)
        case .array(let a): return a.isEmpty ? "[]" : "[\n" + a.map { pad + $0.write(depth + 1) }.joined(separator: ",\n") + "\n\(end)]"
        case .object(let o): return o.isEmpty ? "{}" : "{\n" + o.map { "\(pad)\(Self.quote($0.0)): \($0.1.write(depth + 1))" }.joined(separator: ",\n") + "\n\(end)}"
        }
    }

    private static func quote(_ s: String) -> String {
        let e = JSONEncoder()
        e.outputFormatting = .withoutEscapingSlashes
        return String(decoding: (try? e.encode(s)) ?? Data("\"\"".utf8), as: UTF8.self)
    }

    private struct Reader {
        let s: [UInt8]
        var i = 0

        mutating func skip() { while i < s.count, [32, 9, 10, 13].contains(s[i]) { i += 1 } }

        mutating func string() throws -> String {
            let from = i
            i += 1
            while i < s.count, s[i] != 34 { i += s[i] == 92 ? 2 : 1 }
            guard i < s.count else { throw Problem() }
            i += 1
            return try JSONDecoder().decode(String.self, from: Data(s[from..<i]))
        }

        mutating func value() throws -> JSONText {
            skip()
            guard i < s.count else { throw Problem() }
            switch s[i] {
            case 34: return .string(try string())
            case 123:
                var out: [(String, JSONText)] = []
                i += 1; skip()
                while i < s.count, s[i] != 125 {
                    let key = try string()
                    skip(); i += 1
                    out.append((key, try value()))
                    skip()
                    if i < s.count, s[i] == 44 { i += 1; skip() }
                }
                i += 1
                return .object(out)
            case 91:
                var out: [JSONText] = []
                i += 1; skip()
                while i < s.count, s[i] != 93 {
                    out.append(try value())
                    skip()
                    if i < s.count, s[i] == 44 { i += 1; skip() }
                }
                i += 1
                return .array(out)
            default:
                let from = i
                while i < s.count, ![44, 93, 125, 32, 9, 10, 13].contains(s[i]) { i += 1 }
                return .raw(String(decoding: s[from..<i], as: UTF8.self))
            }
        }
    }
}
