import Testing

@testable import KettuKit

@Suite struct ThreadExportTests {
  private struct Lost: Error {}

  private func json(_ id: String, _ text: String, kind: String = "user") -> JSONObject {
    kind == "user"
      ? ["kind": "user", "id": .string(id), "content": [["type": "text", "text": .string(text)]]]
      : ["kind": "agent", "id": .string(id), "markdown": .string(text), "attachments": [], "streaming": false]
  }

  private func entries(_ ids: [String]) -> [ThreadEntry] {
    ids.map { ThreadEntry(json: json($0, $0)) }
  }

  /// The pages of a thread by the position each ends before.
  private func pages(_ before: Int) throws -> OlderPage {
    switch before {
    case 6: OlderPage(entries: [json("c", "c"), json("d", "d")], older: 3)
    case 3: OlderPage(entries: [json("a", "a"), json("b", "b")], older: nil)
    default: throw Lost()
    }
  }

  @Test func readsEveryEarlierPageInThreadOrder() async {
    var cursors: [Int?] = []
    let read = await ThreadExport.read(.init(cursor: 6), page: pages) { cursors.append($0.cursor) }
    #expect(read.entries.map(\.id) == ["a", "b", "c", "d"])
    #expect(read.cursor == nil)
    #expect(cursors == [3, nil])
  }

  @Test func keepsWhatItHasAndWhereItStoppedWhenAPageFails() async {
    let failed = await ThreadExport.read(.init(cursor: 6)) { before in
      if before == 3 { throw Lost() }
      return try pages(before)
    } reached: { _ in
    }
    #expect(failed.entries.map(\.id) == ["c", "d"])
    #expect(failed.cursor == 3)
    // Trying again goes on from there.
    let again = await ThreadExport.read(failed, page: pages) { _ in }
    #expect(again.entries.map(\.id) == ["a", "b", "c", "d"])
    #expect(again.cursor == nil)
  }

  @Test(.timeLimit(.minutes(1))) func stopsAtACursorThatGoesNoFurtherBack() async {
    let read = await ThreadExport.read(.init(cursor: 6)) { _ in
      OlderPage(entries: [], older: 6)
    } reached: { _ in
    }
    #expect(read.cursor == 6)
  }

  @Test func anEntryReadTwiceAppearsOnceAsLaterRead() {
    let earlier = entries(["a", "b", "c"])
    let later = [ThreadEntry(json: json("c", "edited")), ThreadEntry(json: json("d", "d"))]
    let joined = ThreadExport.joined(earlier, later)
    #expect(joined.map(\.id) == ["a", "b", "c", "d"])
    let file = ThreadExport.markdown(title: "T", facts: [], agent: "Claude", entries: joined)
    #expect(file.contains("edited"))
    #expect(ThreadExport.messageCount(joined) == 4)
  }

  @Test func writesTheFactsTheNoteAndEachMessageUnderItsSpeaker() {
    let file = ThreadExport.markdown(
      title: "T", facts: ["Agent: Claude"], agent: "Claude",
      entries: [ThreadEntry(json: json("u", "ask")), ThreadEntry(json: json("r", "answer", kind: "agent"))],
      note: "Not all of it.")
    #expect(file == "# T\n\n- Agent: Claude\n\n---\n\n> Not all of it.\n\n## You\n\nask\n\n## Claude\n\nanswer")
  }

  @Test func namesAttachmentsAndKeepsAMessageThatHoldsOnlyAnImage() {
    let image: JSONValue = ["type": "ref", "ref": ["kind": "image", "mimeType": "image/png", "blob": "x"]]
    let link: JSONValue = ["type": "ref", "ref": ["kind": "link", "uri": "file:///n.md", "name": "n.md"]]
    let only = ThreadEntry(json: ["kind": "user", "id": "u", "content": [image, link, link]])
    let file = ThreadExport.markdown(title: "T", facts: [], agent: "Claude", entries: [only])
    #expect(file.hasSuffix("## You\n\nAttachments: `Image 1`, `n.md`, `n.md (2)`"))
    #expect(ThreadExport.messageCount([only]) == 1)
  }
}
