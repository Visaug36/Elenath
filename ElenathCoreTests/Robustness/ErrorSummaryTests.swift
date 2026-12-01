import ElenathCore
import Foundation
import Testing

@Suite("Errors in the diagnostics report")
struct ErrorSummaryTests {
    private enum Failure: Error {
        case unreadable(path: String)
        case stopped
    }

    @Test("An error is named by its type, case and code, never by a path it carries")
    func noPaths() {
        let path = "/Users/someone/Library/Containers/io.github.visaug36.Elenath/Data/tmp/Elenath-benchmark/Lecture.md"
        let cocoa = NSError(
            domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError,
            userInfo: [
                NSFilePathErrorKey: path, NSLocalizedDescriptionKey: "The file “Lecture.md” couldn’t be opened.",
            ])
        let posix = CocoaError(.fileWriteOutOfSpace, userInfo: [NSFilePathErrorKey: path])
        for error: any Error in [cocoa, posix, Failure.unreadable(path: path), Failure.stopped] {
            let text = ErrorSummary.describe(error)
            #expect(!text.contains("someone"), "\(text)")
            #expect(!text.contains("Lecture"), "\(text)")
            #expect(!text.contains("/"), "\(text)")
        }
        #expect(ErrorSummary.describe(Failure.unreadable(path: path)).contains("unreadable"))
        #expect(ErrorSummary.describe(Failure.stopped).contains("stopped"))
        #expect(ErrorSummary.describe(cocoa).contains("\(NSFileReadNoSuchFileError)"))
    }
}
