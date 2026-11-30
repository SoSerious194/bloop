// Keeps the name candidates from Tools/gen_names.py whose capitalised spelling the spell
// checker accepts, and marks each one:
//   name       it rejects the lower-case spelling ("Ferrari", not "ferrari"): the same test the
//              keyboard uses to capitalise a name as it's typed (SuggestionEngine.properForm)
//   also-word  the lower-case spelling is a word too ("French", "Mars"); gen_names.py asks
//              for stronger evidence before adding these
// Words this Mac's user taught the spell checker are skipped: they aren't everyone's names.
//
//   swift Tools/check_names.swift < work/name-candidates.txt > work/names.txt
import AppKit

let checker = NSSpellChecker.shared

func accepts(_ word: String) -> Bool {
    checker.checkSpelling(of: word, startingAt: 0, language: "en_US", wrap: false,
                          inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
}

while let line = readLine() {
    guard let name = line.split(separator: "\t").first.map(String.init), !name.isEmpty else { continue }
    if checker.hasLearnedWord(name) || checker.hasLearnedWord(name.lowercased()) { continue }
    if accepts(name) { print(line + "\t" + (accepts(name.lowercased()) ? "also-word" : "name")) }
}
