import PDFKit
// Writes each page's text, separated by form feeds, from the PDF at argv[1] to argv[2].
let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
let pages = (0..<doc.pageCount).map { doc.page(at: $0)?.string ?? "" }
try! pages.joined(separator: "\u{0C}").write(toFile: CommandLine.arguments[2], atomically: true, encoding: .utf8)
print("\(doc.pageCount) pages")
