import Foundation
import FoundationModels

/// What the user wants the model to do.
enum AITask: Sendable {
    /// Free-form question ("how many ounces in a cup").
    case ask(String)
    /// Answer a question using web results as grounding.
    case summarize(query: String, sources: [SearchResult])
    /// Transform text already in the field (fix, rewrite, shorten, …).
    case transform(instruction: String, text: String)
}

enum AIServiceError: LocalizedError {
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let why): why
        }
    }
}

/// Thin wrapper around Apple's Foundation Models (the model behind Apple Intelligence).
/// It's free: inference runs on-device, or on Apple's Private Cloud Compute when enabled.
enum AIService {
    static let baseInstructions = """
    You are a fast assistant built into a phone keyboard. Be extremely concise: \
    answer in one to three short sentences of plain text. No markdown, no headings, \
    no preamble like "Sure" or "Here is". If the user asks for text to send (a message, \
    reply, caption), output only that text.
    """

    enum Support: Equatable {
        /// Apple Intelligence is on and the model is ready.
        case available
        /// This iPhone supports it, but it's turned off or still downloading (the reason says which).
        case needsSetup(String)
        /// This iPhone can't run Apple Intelligence: AI features are hidden.
        case unsupported
    }

    static var support: Support {
        switch SystemLanguageModel.default.availability {
        case .available: return .available
        case .unavailable(.deviceNotEligible): return .unsupported
        default: return .needsSetup(onDeviceUnavailableReason ?? "Apple Intelligence isn't available right now.")
        }
    }

    /// Human-readable reason the on-device model can't run, or nil if it can.
    static var onDeviceUnavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.deviceNotEligible):
            return "This iPhone doesn't support Apple Intelligence (needs iPhone 15 Pro or newer)."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Turn on Apple Intelligence in Settings → Apple Intelligence & Siri."
        case .unavailable(.modelNotReady):
            return "Apple Intelligence is still downloading. Try again in a few minutes."
        case .unavailable:
            return "Apple Intelligence isn't available right now."
        }
    }

    static func prompt(for task: AITask) -> String {
        switch task {
        case .ask(let q):
            return q
        case .summarize(let query, let sources):
            let ctx = sources.prefix(5).enumerated().map { i, s in
                "[\(i + 1)] \(s.title): \(s.snippet)"
            }.joined(separator: "\n")
            return """
            Web results:
            \(ctx)

            Using only the web results above, answer briefly: \(query)
            If the results don't contain the answer, say so in one sentence.
            """
        case .transform(let instruction, let text):
            return """
            \(instruction) Output only the resulting text, nothing else.

            Text:
            \(text)
            """
        }
    }

    /// Streams the growing answer text. Each element is the full answer so far.
    static func stream(_ task: AITask) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let work = Task {
                do {
                    let prompt = prompt(for: task)
                    let options = GenerationOptions(temperature: 0.4, maximumResponseTokens: 400)

                    #if BLOOP_PCC
                    if BloopSettings.aiModel == .privateCloud, #available(iOS 27.0, *) {
                        let pcc = PrivateCloudComputeLanguageModel()
                        if pcc.isAvailable {
                            do {
                                let session = LanguageModelSession(model: pcc, instructions: baseInstructions)
                                for try await snap in session.streamResponse(to: prompt, options: options) {
                                    continuation.yield(snap.content)
                                }
                                continuation.finish()
                                return
                            } catch is CancellationError {
                                throw CancellationError()
                            } catch {
                                // Quota reached, missing entitlement, offline… fall through to on-device.
                            }
                        }
                    }
                    #endif

                    if let reason = onDeviceUnavailableReason {
                        throw AIServiceError.unavailable(reason)
                    }
                    let session = LanguageModelSession(instructions: baseInstructions)
                    for try await snap in session.streamResponse(to: prompt, options: options) {
                        continuation.yield(snap.content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    /// Loads the model into memory ahead of time so the first answer is faster.
    static func prewarm() {
        guard onDeviceUnavailableReason == nil else { return }
        LanguageModelSession(instructions: baseInstructions).prewarm()
    }
}
