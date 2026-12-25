import Testing

@testable import KettuKit

@Suite struct EditedFilesTests {
  private func tool(
    _ kind: String = "edit", diffs: [String] = [], locations: [String] = []
  ) throws -> ToolEntry {
    let entry = ThreadEntry(json: [
      "kind": "tool",
      "id": "t:1",
      "toolKind": .string(kind),
      "status": "completed",
      "title": "Edit",
      "content": .array(diffs.map { ["type": "diff", "path": .string($0), "newText": "x"] }),
      "locations": .array(locations.map { ["path": .string($0)] }),
    ])
    guard case .tool(let tool) = entry else { throw Missing() }
    return tool
  }

  private struct Missing: Error {}

  @Test func countsEachFileOfTheDiffsOnce() throws {
    let edit = try tool(diffs: ["/p/a.swift", "/p/b.swift", "/p/a.swift", "/p/c.swift"])
    #expect(edit.editedFiles == ["/p/a.swift", "/p/b.swift", "/p/c.swift"])
  }

  @Test func oneFileChangedInSeveralPlacesIsOneFile() throws {
    let edit = try tool(diffs: ["/p/a.swift", "/p/a.swift"], locations: ["/p/a.swift"])
    #expect(edit.editedFiles == ["/p/a.swift"])
  }

  @Test func locationsCountWhenThereIsNoDiff() throws {
    let edit = try tool(locations: ["/p/a.swift", "/p/b.swift"])
    #expect(edit.editedFiles == ["/p/a.swift", "/p/b.swift"])
  }

  /// A long diff arrives as a digest of itself, which still names its file.
  @Test func digestsOfDiffsCountByTheirPath() throws {
    var edit = try tool(diffs: ["/p/a.swift"])
    edit.content.append(.digest(ContentDigest(of: .diff, size: 1, path: "/p/b.swift")))
    #expect(edit.editedFiles == ["/p/a.swift", "/p/b.swift"])
  }

  @Test func onlyEditsAreCounted() throws {
    #expect(try tool("read", locations: ["/p/a.swift", "/p/b.swift"]).editedFiles.isEmpty)
  }
}
