import ElenathCore
import Foundation

/// The rule that sets a benchmark question's level (docs/ARCHITECTURE.md, "Measuring search by meaning"): how many
/// content words the question shares with an answer, compared by their stems. Easy shares two or more, medium one,
/// hard none. Two stems count as one word when they are equal, or when the shorter has at least four letters and
/// starts the longer ("pull" and "pulled", "talk" and "talkie"). Simple on purpose: it only has to keep the
/// written levels honest, and it errs towards calling a question easier.
enum BenchmarkWords {
    static func level(of question: String, answers: [String]) -> RetrievalBenchmark.Level {
        let shared = answers.map { self.shared(question, $0).count }.max() ?? 0
        return shared >= 2 ? .easy : shared == 1 ? .medium : .hard
    }

    /// The question's stems that one of `text`'s stems matches, sorted.
    static func shared(_ question: String, _ text: String) -> [String] {
        let theirs = stems(in: text)
        return stems(in: question).filter { mine in theirs.contains { matches(mine, $0) } }.sorted()
    }

    static func matches(_ first: String, _ second: String) -> Bool {
        if first == second {
            return true
        }
        let (short, long) = first.count <= second.count ? (first, second) : (second, first)
        return short.count >= 4 && long.hasPrefix(short)
    }

    static func stems(in text: String) -> Set<String> {
        Set(words(in: text).map(stem))
    }

    /// Lowercased runs of letters and digits, at least two long and with a letter in them, that aren't
    /// `stopWords`.
    static func words(in text: String) -> [String] {
        text.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init).filter {
            $0.count >= 2 && $0.contains(where: \.isLetter) && !stopWords.contains($0)
        }
    }

    /// A word without its plural and its "-ing", "-ed", "-ly" or final "e", and with a final "y" as "i":
    /// "spinning" and "spin" are "spin", "studies" and "studied" are "studi".
    static func stem(_ word: String) -> String {
        if let irregular = irregulars[word] {
            return irregular
        }
        var word = word
        if word.hasSuffix("sses") {
            word.removeLast(2)
        } else if word.hasSuffix("ies"), word.count > 4 {
            word.removeLast(3)
            word += "y"
        } else if word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us"), !word.hasSuffix("is"),
            word.count > 3
        {
            word.removeLast()
        }
        for suffix in ["ing", "ed"] {
            let base = word.dropLast(suffix.count)
            if word.hasSuffix(suffix), base.count >= 3, base.contains(where: { "aeiouy".contains($0) }) {
                word = String(base)
                if let last = word.last, word.dropLast().last == last, !"lsz".contains(last) {
                    word.removeLast()
                }
                break
            }
        }
        if word.hasSuffix("ly"), word.count > 5 {
            word.removeLast(2)
        }
        if word.hasSuffix("e"), word.count > 3 {
            word.removeLast()
        }
        if word.hasSuffix("y"), word.count > 3 {
            word.removeLast()
            word += "i"
        }
        return word
    }

    private static let irregulars = [
        "matrices": "matrix", "vertices": "vertex", "indices": "index", "children": "child", "feet": "foot",
        "teeth": "tooth", "people": "person", "mice": "mouse", "women": "woman", "men": "man",
    ]

    /// Words that say little about what a text is about: function words, and verbs and nouns that go with anything.
    static let stopWords: Set<String> = [
        "a", "an", "the", "and", "or", "but", "nor", "of", "to", "in", "on", "at", "by", "for", "with", "from", "as",
        "into", "onto", "over", "under", "about", "above", "below", "after", "before", "between", "through", "during",
        "without", "within", "upon", "off", "out", "up", "down", "across", "along", "around",
        "is", "are", "was", "were", "be", "been", "being", "am", "do", "does", "did", "doing", "done", "have", "has",
        "had", "having", "it", "its", "this", "that", "these", "those", "there", "here",
        "i", "me", "my", "mine", "myself", "you", "your", "yours", "yourself", "he", "him", "his", "she", "her",
        "hers", "we", "us", "our", "ours", "they", "them", "their", "theirs",
        "what", "which", "who", "whom", "whose", "when", "where", "why", "how", "whether",
        "can", "could", "should", "would", "will", "shall", "may", "might", "must",
        "not", "no", "so", "if", "then", "than", "too", "very", "just", "only", "also", "even", "still", "yet", "else",
        "all", "any", "both", "each", "few", "more", "most", "other", "some", "such", "own", "same", "every",
        "again", "ever", "never", "once", "s", "t", "d", "ll", "m", "re", "ve",
        "get", "gets", "got", "getting", "make", "makes", "made", "making", "take", "takes", "took", "taken", "use",
        "uses", "used", "using", "need", "needs", "want", "wants", "know", "knows", "say", "says", "said", "see",
        "sees", "seen", "look", "looks", "thing", "things", "something", "anything", "everything", "nothing", "way",
        "ways", "much", "many", "lot", "lots", "note", "notes", "one", "ones", "two", "three", "four", "five",
    ]
}
