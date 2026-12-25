import Testing

@testable import KettuKit

/// What saving an edited file writes. The editor's text has LF only; a test's `edit` stands for what
/// was typed into it.
struct EditorLineBreaksTests {
  private func saved(_ file: String, _ draft: String) -> [UInt8] {
    Array(EditorLineBreaks(file).restoring(draft).utf8)
  }

  @Test(arguments: [
    "a\r\nb\r\n", "a\nb", "a\rb\r", "a\r\nb\nc\rd", "", "one line", "\r\n\r\n", "a\r\r\nb", "é\r\n中\r\n",
  ])
  func untouchedTextIsWrittenAsItWas(file: String) {
    #expect(saved(file, EditorLineBreaks(file).text) == Array(file.utf8))
  }

  @Test(arguments: [
    // Return at a line's end, in its middle, and at the file's end.
    ("a\r\nb\r\n", "a\nnew\nb\n", "a\r\nnew\r\nb\r\n"),
    ("ab\r\nc", "a\nb\nc", "a\r\nb\r\nc"),
    ("a\r\nb", "a\nb\n", "a\r\nb\r\n"),
    // Pasted text with other breaks, and lines taken out.
    ("a\r\nb\r\n", "a\nx\r\ny\rz\nb\n", "a\r\nx\r\ny\r\nz\r\nb\r\n"),
    ("a\r\nb\r\nc\r\n", "a\nc\n", "a\r\nc\r\n"),
    ("a\nb\n", "a\nx\r\ny\nb\n", "a\nx\ny\nb\n"),
  ])
  func newLinesTakeTheFilesBreak(file: String, draft: String, written: String) {
    #expect(saved(file, draft) == Array(written.utf8))
  }

  /// A file of mixed breaks keeps each untouched line's own, however many places were edited.
  @Test(arguments: [
    ("a\r\nb\nc\r\nd\ne", "a\nb\nC\nd\ne", "a\r\nb\nC\r\nd\ne"),
    ("a\r\nb\nc\r\nd\r\ne", "a\nnew\nb\nc\nd\nmore\ne", "a\r\nnew\r\nb\nc\r\nd\r\nmore\r\ne"),
    ("a\nb\r\nc\nd\r\n", "b\nc\nd\nlast\n", "b\r\nc\nd\r\nlast\n"),
    // Return inside a line: its end keeps the break.
    ("ab\nc\r\nd\r\n", "a\nb\nc\nd\n", "a\r\nb\nc\r\nd\r\n"),
  ])
  func mixedBreaksStayWithTheirLines(file: String, draft: String, written: String) {
    #expect(saved(file, draft) == Array(written.utf8))
  }

  @Test(.timeLimit(.minutes(1))) func aLargeMixedFileIsSavedQuickly() {
    let file = String(repeating: "one\r\ntwo\n", count: 30_000)
    let draft = EditorLineBreaks(file).text.replacingOccurrences(of: "one", with: "1")
    #expect(saved(file, draft) == Array(file.replacingOccurrences(of: "one", with: "1").utf8))
  }
}
