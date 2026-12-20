#if canImport(PDFKit) && canImport(Vision) && canImport(CoreText) && canImport(ImageIO)
    import CoreGraphics
    import Foundation
    import ImageIO
    import Testing
    import Vision

    @testable import ElenathCore

    /// The real extractor on the Mac that runs the tests: PDFKit for PDFs, Vision for pictures and scans. The
    /// files are made here, so nothing depends on fixtures from elsewhere.
    @Suite("Reading PDFs and pictures with PDFKit and Vision")
    struct SystemTextExtractorTests {
        private let extractor = SystemTextExtractor()

        @Test("A PDF's text comes back page by page")
        func pdfPages() async throws {
            let folder = try TempFolder()
            defer { folder.remove() }
            let url = folder.child("Torque.pdf")
            try DemoFiles.pdf(pages: [["Levers and pulleys"], ["The moment of inertia of a hoop"]]).write(to: url)
            let text = try #require(try await extractor.text(of: url, kind: .pdf))
            #expect(text.isPaged)
            #expect(text.pages.count == 2)
            #expect(text.pages[0].contains("pulleys"))
            #expect(text.pages[1].contains("inertia of a hoop"))
        }

        @Test("A file that isn't a PDF gives nothing, and isn't read as a picture either")
        func notAPDF() async throws {
            let folder = try TempFolder()
            defer { folder.remove() }
            let url = folder.child("Broken.pdf")
            try Data("not a pdf at all".utf8).write(to: url)
            #expect(try await extractor.text(of: url, kind: .pdf) == nil)
            #expect(try await extractor.text(of: url, kind: .picture) == nil)
            #expect(try await extractor.text(of: url, kind: .plainText) == nil)
        }

        @Test("Text in a picture is recognized")
        func picture() async throws {
            let folder = try TempFolder()
            defer { folder.remove() }
            let url = folder.child("Whiteboard.png")
            try #require(DemoFiles.picture(lines: ["Free body diagram", "of a ladder"])).write(to: url)
            // Vision's own error, if it has one, is what the test reports.
            _ = try await SystemTextExtractor.pictureText(url)
            let text = try #require(try await extractor.text(of: url, kind: .picture))
            #expect(!text.isPaged)
            let words = text.pages.joined(separator: " ").lowercased()
            #expect(words.contains("ladder"), "recognized: \(words)")
            #expect(words.contains("diagram"), "recognized: \(words)")
        }

        @Test("A picture over the pixel limit is refused from its header, before it is decoded")
        func pixelLimit() throws {
            let folder = try TempFolder()
            defer { folder.remove() }
            let url = folder.child("Whiteboard.png")
            try #require(DemoFiles.picture(lines: ["Free body diagram"])).write(to: url)
            // The picture is 1,600 × 400: within a limit of a megapixel, over one of half that.
            #expect(SystemTextExtractor.decodedPicture(url, maximumPixels: 1_000_000) != nil)
            #expect(SystemTextExtractor.decodedPicture(url, maximumPixels: 500_000) == nil)
        }

        @Test("A page without text, as a scan is, is recognized")
        func scannedPage() async throws {
            let folder = try TempFolder()
            defer { folder.remove() }
            let png = try #require(DemoFiles.picture(lines: ["Scanned handout", "angular momentum"]))
            let url = folder.child("Scan.pdf")
            try Self.pdf(showing: png).write(to: url)
            let text = try #require(try await extractor.text(of: url, kind: .pdf))
            #expect(text.pages.count == 1)
            let words = text.pages[0].lowercased()
            #expect(words.contains("angular"), "recognized: \(words)")
        }

        // A probe, not a test: it records what each way of reading the scanned page gives on the Mac that runs
        // it, and fails on purpose so the CI summary shows that. It goes once the scanned page is read again.
        @Test("Probe: what reads a scanned page on this Mac")
        func scannedPageProbe() async throws {
            let folder = try TempFolder()
            defer { folder.remove() }
            let png = try #require(DemoFiles.picture(lines: ["Scanned handout", "angular momentum"]))
            let url = folder.child("Scan.pdf")
            try Self.pdf(showing: png).write(to: url)
            let page = try #require(SystemTextExtractor.renderedPage(1, of: url)).image
            let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
            let picture = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            var lines: [String] = []
            let clock = ContinuousClock()

            func text(_ name: String, _ image: CGImage, _ configure: (inout RecognizeTextRequest) -> Void) async {
                var request = RecognizeTextRequest()
                configure(&request)
                let started = clock.now
                do {
                    let found = try await request.perform(on: image, orientation: nil)
                    let words = found.map(\.transcript).joined(separator: " / ")
                    lines.append("\(name) [\(image.width)x\(image.height)] in \(clock.now - started): \"\(words)\"")
                } catch {
                    lines.append("\(name) [\(image.width)x\(image.height)] in \(clock.now - started): \(error)")
                }
            }
            func detecting(_ request: inout RecognizeTextRequest) {
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.automaticallyDetectsLanguage = true
            }
            func english(_ request: inout RecognizeTextRequest) {
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.automaticallyDetectsLanguage = false
                request.recognitionLanguages = [Locale.Language(identifier: "en-US")]
            }
            func fast(_ request: inout RecognizeTextRequest) {
                request.recognitionLevel = .fast
                request.usesLanguageCorrection = false
                request.minimumTextHeightFraction = 0.005
            }

            await text("accurate, detecting, the picture", picture, detecting)
            await text("fast, the picture", picture) { $0.recognitionLevel = .fast }
            await text("accurate, detecting, page", page, detecting)
            await text("accurate, detecting, no correction, page", page) {
                detecting(&$0)
                $0.usesLanguageCorrection = false
            }
            await text("accurate, en-US, page", page, english)
            for side in [2_000, 1_600, 1_000] {
                let smaller = try #require(Self.scaled(page, longestSide: side))
                await text("accurate, detecting, page at \(side)", smaller, detecting)
            }
            let smaller = try #require(Self.scaled(page, longestSide: 1_600))
            await text("accurate, en-US, page at 1600", smaller, english)
            await text("fast, min 0.005, page", page, fast)
            await text("fast, min 0.005, page at 1600", smaller, fast)
            let band = try #require(page.cropping(to: CGRect(x: 0, y: 0, width: page.width, height: 1_000)))
            await text("accurate, detecting, top band", band, detecting)

            let started = clock.now
            do {
                let found = try await RecognizeDocumentsRequest().perform(on: smaller, orientation: nil)
                let words = found.map(\.document.text.transcript).joined(separator: " / ")
                lines.append("documents, page at 1600 in \(clock.now - started): \"\(words)\"")
            } catch {
                lines.append("documents, page at 1600 in \(clock.now - started): \(error)")
            }
            Issue.record(Comment(rawValue: "PROBE\n" + lines.joined(separator: "\n")))
        }

        /// The image drawn in gray with its longer side `longestSide` pixels.
        private static func scaled(_ image: CGImage, longestSide: Int) -> CGImage? {
            let factor = Double(longestSide) / Double(max(image.width, image.height))
            let width = max(1, Int((Double(image.width) * factor).rounded()))
            let height = max(1, Int((Double(image.height) * factor).rounded()))
            guard
                let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return nil }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return context.makeImage()
        }

        /// A one-page PDF whose page is a picture and nothing else.
        private static func pdf(showing png: Data) throws -> Data {
            let data = NSMutableData()
            var box = CGRect(x: 0, y: 0, width: 612, height: 792)
            let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
            let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
            let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            context.beginPDFPage(nil)
            let width = 540.0
            let height = width * Double(image.height) / Double(image.width)
            context.draw(image, in: CGRect(x: 36, y: 792 - 72 - height, width: width, height: height))
            context.endPDFPage()
            context.closePDF()
            return data as Data
        }
    }
#endif
