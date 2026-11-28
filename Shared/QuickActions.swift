import Foundation

/// A one-tap AI action on the text already in the field (the chips under "Ask anything…").
struct QuickAction: Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String
    let instruction: String
    /// Shown until the user turns it off (the rest start hidden, to keep the row short).
    var onByDefault = true

    /// Every action Bloop knows, in the default order.
    static let all: [QuickAction] = [
        .init(id: "fix", title: "Fix grammar", icon: "checkmark.seal",
              instruction: "Fix the spelling, grammar and punctuation of this text. Keep the meaning and tone."),
        .init(id: "rewrite", title: "Rewrite", icon: "arrow.triangle.2.circlepath",
              instruction: "Rewrite this text so it reads more clearly and naturally."),
        .init(id: "shorter", title: "Shorter", icon: "arrow.down.right.and.arrow.up.left",
              instruction: "Make this text much shorter while keeping the key point."),
        .init(id: "longer", title: "Longer", icon: "arrow.up.left.and.arrow.down.right",
              instruction: "Expand this text with a little more detail, in the same voice. Keep it natural and don't pad it."),
        .init(id: "formal", title: "Formal", icon: "briefcase",
              instruction: "Rewrite this text in a polite, professional tone."),
        .init(id: "friendly", title: "Friendly", icon: "face.smiling",
              instruction: "Rewrite this text in a warm, friendly, casual tone."),
        .init(id: "emoji", title: "Add emoji", icon: "sparkles",
              instruction: "Add a few fitting emoji to this text without changing the words."),
        .init(id: "simpler", title: "Simpler", icon: "textformat.abc",
              instruction: "Rewrite this text in plain, simple words that anyone can understand. Keep the meaning."),
        .init(id: "polite", title: "Polite", icon: "hands.clap",
              instruction: "Rewrite this text so it is more polite and considerate, without making it longer than needed.",
              onByDefault: false),
        .init(id: "confident", title: "Confident", icon: "bolt",
              instruction: "Rewrite this text so it sounds confident and direct. Remove hedging and apologies.",
              onByDefault: false),
        .init(id: "reply", title: "Reply", icon: "arrowshape.turn.up.left",
              instruction: "This text is a message someone sent. Write a short, natural reply to it. Return only the reply.",
              onByDefault: false),
        .init(id: "continue", title: "Continue", icon: "text.append",
              instruction: "Continue this text with one or two more sentences in the same voice. Return the original text followed by the continuation.",
              onByDefault: false),
        .init(id: "summarize", title: "Summarize", icon: "text.line.first.and.arrowtriangle.forward",
              instruction: "Summarize this text in one or two short sentences.",
              onByDefault: false),
        .init(id: "bullets", title: "Bullet points", icon: "list.bullet",
              instruction: "Turn this text into a short list of bullet points, one idea per line, each starting with \"• \".",
              onByDefault: false),
        .init(id: "email", title: "Email", icon: "envelope",
              instruction: "Turn this text into a clear, well-organised email with a greeting and a sign-off. Keep it brief.",
              onByDefault: false),
        .init(id: "english", title: "To English", icon: "character.bubble",
              instruction: "Translate this text into natural English. If it is already English, return it unchanged.",
              onByDefault: false),
    ]

    /// Every action in the user's order (new actions from an update go at the end).
    static var ordered: [QuickAction] {
        let saved = BloopSettings.quickActionOrder
        let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        let known = saved.compactMap { byID[$0] }
        return known + all.filter { !saved.contains($0.id) }
    }

    /// The actions to show on the keyboard, in the user's order.
    static var enabled: [QuickAction] { ordered.filter(\.isOn) }

    var isOn: Bool { BloopSettings.quickActionSwitches[id] ?? onByDefault }
}

extension BloopSettings {
    /// Quick action ids in the order the user arranged them (empty = default order).
    static var quickActionOrder: [String] {
        get { defaults.stringArray(forKey: "quickActionOrder") ?? [] }
        set { defaults.set(newValue, forKey: "quickActionOrder") }
    }

    /// Quick actions the user turned on or off, by id (others follow `onByDefault`).
    static var quickActionSwitches: [String: Bool] {
        get { defaults.dictionary(forKey: "quickActionSwitches") as? [String: Bool] ?? [:] }
        set { defaults.set(newValue, forKey: "quickActionSwitches") }
    }
}
