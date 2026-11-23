import Foundation
import Testing
@testable import TenazCore

/// Cloze cards rotate their sentence through `cloze` and the optional `examples`; the answer never changes.
struct ClozeContextTests {
    private func entry(examples: [String]?) -> VocabEntry {
        VocabEntry(
            id: "t-leverage", headword: "leverage", pos: "verb", cefr: "B2", es: "aprovechar", definition: "use",
            example: "We can leverage our data.", exampleEs: "", cloze: "We can ____ our data.", answer: "leverage",
            distractors: ["leave", "level", "lecture"], collocations: [], note: "", tags: ["core"], examples: examples
        )
    }

    private func card(reps: Int) -> CardRecord {
        var c = QueueFixture.reviewCard("t-leverage", .cloze)
        c.reps = reps
        return c
    }

    @Test func withoutExamplesTheClozeIsUnchanged() {
        let e = entry(examples: nil)
        for reps in 0..<5 {
            let p = CardPrompt.make(entry: e, type: .cloze, glossPool: [], contextSeed: CardPrompt.contextSeed(for: card(reps: reps)))
            #expect(p.text == e.cloze)
            #expect(p.expected == "leverage")
        }
    }

    @Test func examplesRotateDeterministicallyWithTheSameAnswer() {
        let e = entry(examples: ["They leverage their network to find clients.", "Try to leverage what you know.", "No answer here."])
        #expect(CardPrompt.clozeContexts(e) == ["We can ____ our data.", "They ____ their network to find clients.", "Try to ____ what you know."])
        let texts = (0..<12).map { CardPrompt.make(entry: e, type: .cloze, glossPool: [], contextSeed: CardPrompt.contextSeed(for: card(reps: $0))).text }
        #expect(Set(texts).count > 1, "rotates across reviews")
        let again = (0..<12).map { CardPrompt.make(entry: e, type: .cloze, glossPool: [], contextSeed: CardPrompt.contextSeed(for: card(reps: $0))).text }
        #expect(texts == again, "same card and reps give the same sentence")
        for reps in 0..<12 {
            let p = CardPrompt.make(entry: e, type: .cloze, glossPool: [], contextSeed: CardPrompt.contextSeed(for: card(reps: reps)))
            #expect(p.expected == "leverage" && p.accepted.isEmpty)
        }
    }

    @Test func promptBookUsesTheCardSeed() {
        let e = entry(examples: ["They leverage their network to find clients.", "Try to leverage what you know."])
        let book = PromptBook(vocab: [e])
        let note = QueueFixture.note("t-leverage")
        let texts = Set((0..<12).compactMap { book.prompt(for: card(reps: $0), note: note)?.text })
        #expect(texts.count > 1)
    }

    @Test func validatorRejectsExamplesWithoutTheAnswer() {
        #expect(ContentValidator.problems(in: entry(examples: ["They leverage it."])).isEmpty)
        #expect(!ContentValidator.problems(in: entry(examples: ["They leveraged it."])).isEmpty)
    }

    @Test func examplesFieldIsOptionalInJSON() throws {
        let json = #"{"id":"x","headword":"h","pos":"noun","cefr":"B2","es":"e","definition":"d","example":"a h b","exampleEs":"","cloze":"a ____ b","answer":"h","distractors":["p","q","r"],"collocations":[],"note":"","tags":[]}"#
        let e = try JSONDecoder().decode(VocabEntry.self, from: Data(json.utf8))
        #expect(e.examples == nil)
    }
}
