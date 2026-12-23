import Foundation
import Testing

@testable import ElenathCore

/// What Elenath knows of the candidate sentence models: their prefixes, lengths and stamps.
@Suite("Meaning: the sentence models")
struct SentenceModelTests {
    @Test("Each candidate puts its own prefix before a question and a passage")
    func prefixes() {
        let question = "What turns a wheel?"
        let passage = "Torque turns a wheel around its axle."
        let instruction = "Represent this sentence for searching relevant passages: "
        #expect(SentenceModel.bgeSmall.text(question, as: .query) == instruction + question)
        #expect(SentenceModel.bgeSmall.text(passage, as: .passage) == passage)
        #expect(SentenceModel.arcticEmbedSmall.text(question, as: .query) == instruction + question)
        #expect(SentenceModel.arcticEmbedSmall.text(passage, as: .passage) == passage)
        #expect(SentenceModel.e5Small.text(question, as: .query) == "query: " + question)
        #expect(SentenceModel.e5Small.text(passage, as: .passage) == "passage: " + passage)
        #expect(SentenceModel.miniLM.text(question, as: .query) == question)
        #expect(SentenceModel.miniLM.text(passage, as: .passage) == passage)
    }

    @Test("The four candidates, each at a full revision, with a license that allows bundling")
    func candidates() {
        let models = SentenceModel.candidates
        #expect(
            models.map(\.name) == ["bge-small-en-v1.5", "snowflake-arctic-embed-s", "e5-small-v2", "all-MiniLM-L6-v2"])
        #expect(Set(models.map(\.name)).count == models.count)
        for model in models {
            #expect(model.source.hasSuffix("/" + model.name), "\(model.name)")
            #expect(model.revision.count == 40 && model.revision.allSatisfy(\.isHexDigit), "\(model.name)")
            #expect(["MIT", "Apache-2.0"].contains(model.license), "\(model.name)")
            #expect(model.dimension == 384, "\(model.name)")
            // A prefix is a word and a space, or nothing: a question's own words follow it.
            for prefix in [model.queryPrefix, model.passagePrefix] where !prefix.isEmpty {
                #expect(prefix.hasSuffix(" ") && !prefix.hasPrefix(" "), "\(model.name)")
            }
        }
        #expect(models.map(\.maximumTokens) == [512, 512, 512, 256])
    }

    @Test("A prefix counts towards the model's length: the end of a long text is left out, never the prefix")
    func prefixWithinLength() throws {
        let tokenizer = try WordPieceTokenizerTests.tokenizer.get()
        let model = SentenceModel.e5Small
        let long = String(repeating: "torque ", count: 2_000)
        let ids = tokenizer.ids(for: model.text(long, as: .passage), maximumLength: model.maximumTokens)
        #expect(ids.count == model.maximumTokens)
        let prefix = tokenizer.ids(for: model.passagePrefix, maximumLength: model.maximumTokens)
        // [CLS] "passage" ":" [SEP]: the prefix's pieces come first, right after [CLS].
        #expect(Array(ids.prefix(prefix.count - 1)) == Array(prefix.dropLast()))
        #expect(ids.last == tokenizer.separatorID)
    }

    @Test("Vectors are stamped with the model, its weights and its file, so any of them changing rebuilds them")
    func stamps() {
        let digest = "0123456789ABCDEF0123456789abcdef0123456789abcdef0123456789abcdef"
        let stamp = SentenceModel.bgeSmall.stamp(weights: .float16, digest: digest)
        #expect(stamp.identifier == "bge-small-en-v1.5-float16-0123456789ab")
        #expect(stamp.revision == SentenceModel.stampRevision)
        #expect(stamp.key == "bge-small-en-v1.5-float16-0123456789ab@1")

        let others = [
            SentenceModel.bgeSmall.stamp(weights: .float32, digest: digest),
            SentenceModel.bgeSmall.stamp(weights: .float16, digest: "f" + digest.dropFirst()),
            SentenceModel.e5Small.stamp(weights: .float16, digest: digest),
        ]
        #expect(Set(others.map(\.key) + [stamp.key]).count == 4)
        // Apple's models are stamped by the system's identifiers, never like these.
        #expect(!stamp.identifier.hasPrefix("hashing-") && !stamp.identifier.hasPrefix("nl-"))
    }
}
