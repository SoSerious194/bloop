// Next-word accuracy benchmark: how often the word the person actually typed next is among
// the three suggestions, for each suggestion engine.
//
// Build and run from the repo root (needs Resources/ngrams.txt and, for the Wikipedia test
// set, the holdout file written by `Tools/gen_ngrams.py corpus`):
//
//   swiftc -O -parse-as-library -o /tmp/predictbench Shared/Settings.swift Shared/GiphyService.swift Keyboard/NGramModel.swift \
//     Keyboard/NextWordPredictor.swift Keyboard/AIPredictor.swift Tools/PredictBench/*.swift
//   /tmp/predictbench [path/to/holdout.txt] [--ai N]
//
// `--ai N` also scores Apple Intelligence on N positions per test set (needs a Mac with
// Apple Intelligence; about half a second per guess).
// `--sweep` tries blend weights for the Wikipedia engine (see NextWordPredictor.weights).
import Foundation
import FoundationModels

/// Everyday messages: the kind of text people actually type on a phone keyboard.
let chat = """
hey are you free tonight
I will be there in ten minutes
can you send me the address
thank you so much for your help
I am running a bit late sorry
what time does the movie start
let me know when you get home
do you want to grab lunch tomorrow
I think we should leave at six
did you see the game last night
how was your day at work
I love you so much
sorry I missed your call
can we talk later today
I am on my way now
see you at the station
what do you want for dinner
happy birthday hope you have a great day
I just got home
please call me when you can
that sounds like a good idea
I don't know what to do
we are going to the beach this weekend
are you coming to the party
I need to buy some milk
it was nice to meet you
have a good night
I will call you back in a minute
the meeting has been moved to friday
don't forget to bring your laptop
""".split(separator: "\n").map(String.init)

struct Case { let context: String; let target: String }

/// Every word position in each sentence (after the first word), as context + next word.
func cases(from sentences: [String], limit: Int) -> [Case] {
    var out: [Case] = []
    // "|" marks a break (a number or unknown word) in the holdout file.
    for s in sentences.flatMap({ $0.components(separatedBy: "|") }) {
        let words = s.split(separator: " ").map(String.init)
        guard words.count >= 2 else { continue }
        for i in 1..<words.count {
            out.append(Case(context: words[..<i].joined(separator: " ") + " ", target: words[i]))
            if out.count >= limit { return out }
        }
    }
    return out
}

func normalize(_ w: String) -> String { w == "I" || w.hasPrefix("I'") ? w : w.lowercased() }

@MainActor
func score(_ name: String, _ cs: [Case], engine: SuggestionSource) -> Double {
    var hits = 0
    for c in cs where NextWordPredictor.shared.predictions(after: c.context, engine: engine)
        .map(normalize).contains(normalize(c.target)) {
        hits += 1
    }
    let pct = 100 * Double(hits) / Double(max(cs.count, 1))
    print(String(format: "  %-20@ %5.1f%%  (%d/%d)", name as NSString, pct, hits, cs.count))
    return pct
}

/// Scores Apple Intelligence on its own and blended with the word tables (one model call
/// per case, shared by all variants).
@MainActor
func scoreAI(_ cs: [Case]) async {
    var alone = 0, aiFirst = 0, tableFirst = 0
    for c in cs {
        let session = LanguageModelSession(instructions: AIPredictor.instructions)
        let ai = (try? await session.respond(to: "Text so far: \(c.context)", generating: NextWordGuess.self,
                                             options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 40)))?
            .content.words.map { normalize($0.trimmingCharacters(in: .punctuationCharacters)) } ?? []
        let table = NextWordPredictor.shared.predictions(after: c.context, engine: .wikipedia).map(normalize)
        let t = normalize(c.target)
        func merged(_ a: [String], _ b: [String], _ pattern: [Int]) -> [String] {
            var out: [String] = [], ia = 0, ib = 0
            for src in pattern {
                if src == 0 { while ia < a.count, out.contains(a[ia]) { ia += 1 }; if ia < a.count { out.append(a[ia]); ia += 1 } }
                else { while ib < b.count, out.contains(b[ib]) { ib += 1 }; if ib < b.count { out.append(b[ib]); ib += 1 } }
            }
            return out
        }
        if ai.prefix(3).contains(t) { alone += 1 }
        if merged(ai, table, [0, 1, 1]).contains(t) { aiFirst += 1 }
        if merged(table, ai, [0, 1, 0]).contains(t) { tableFirst += 1 }
    }
    let n = Double(max(cs.count, 1))
    for (name, hits) in [("AI alone", alone), ("AI #1 + table #1-2", aiFirst), ("table #1-2 + AI #1", tableFirst)] {
        print(String(format: "  %-20@ %5.1f%%  (%d/%d)", name as NSString, 100 * Double(hits) / n, hits, cs.count))
    }
}

@main
struct PredictBench {
    @MainActor
    static func main() async {
        var args = Array(CommandLine.arguments.dropFirst())
        var aiCount = 0
        if let i = args.firstIndex(of: "--ai"), i + 1 < args.count {
            aiCount = Int(args[i + 1]) ?? 0
            args.removeSubrange(i...(i + 1))
        }
        NGramModel.shared.load(fileAt: URL(fileURLWithPath: "Resources/ngrams.txt"))
        NextWordPredictor.shared.reset()   // ignore anything learned on this Mac

        var sets: [(String, [Case])] = [("Everyday messages", cases(from: chat, limit: 10_000))]
        if let path = args.first, let text = try? String(contentsOfFile: path, encoding: .utf8) {
            let lines = text.split(separator: "\n").map(String.init)
            sets.append(("Held-out Wikipedia", cases(from: lines, limit: 20_000)))
        }
        if args.contains("--sweep") {
            for seed in [0.8, 1.2, 1.6, 2.2] {
                for pair in [1.0, 2.0] {
                    for word in [0.5, 0.8, 1.2] {
                        NextWordPredictor.weights = (seed, pair, word)
                        let scores = sets.map { set -> Double in
                            let hits = set.1.filter { c in
                                NextWordPredictor.shared.predictions(after: c.context, engine: .wikipedia)
                                    .map(normalize).contains(normalize(c.target))
                            }.count
                            return 100 * Double(hits) / Double(max(set.1.count, 1))
                        }
                        print(String(format: "seed %.1f pair %.1f word %.1f -> ", seed, pair, word)
                              + scores.map { String(format: "%.1f%%", $0) }.joined(separator: "  "))
                    }
                }
            }
            return
        }
        for (name, cs) in sets {
            print("\(name): top-3 next-word accuracy")
            _ = score("Basic", cs, engine: .basic)
            _ = score("Wikipedia", cs, engine: .wikipedia)
            if aiCount > 0, SystemLanguageModel.default.isAvailable {
                // Spread the sample across the whole set.
                let step = max(1, cs.count / aiCount)
                let sample = stride(from: 0, to: cs.count, by: step).prefix(aiCount).map { cs[$0] }
                await scoreAI(sample)
            }
        }
    }
}
