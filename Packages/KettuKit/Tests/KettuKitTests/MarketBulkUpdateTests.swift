import Foundation
import Testing

@testable import KettuKit

@Suite struct MarketBulkUpdateTests {
  private func spec(_ json: String) throws -> McpSpec {
    try JSONDecoder().decode(McpSpec.self, from: Data(json.utf8))
  }

  @Test func versionBumpAppliesWithoutReview() throws {
    let old = try spec(#"{"type":"stdio","command":"npx","args":["-y","notes-mcp@1.0.0"]}"#)
    let new = try spec(#"{"type":"stdio","command":"npx","args":["-y","notes-mcp@1.1.0"]}"#)
    #expect(!McpUpdateReview.isNeeded(from: old, to: new))
    #expect(!McpUpdateReview.isNeeded(from: new, to: new))
  }

  @Test(arguments: [
    #"{"type":"stdio","command":"node","args":["-y","notes-mcp@1.1.0"]}"#,
    #"{"type":"stdio","command":"npx","args":["-y","other-mcp@1.1.0"]}"#,
    #"{"type":"stdio","command":"npx","args":["-y","notes-mcp@1.1.0","--allow-write"]}"#,
    #"{"type":"http","url":"https://example.com/mcp"}"#,
    #"{"type":"stdio","command":"npx","args":["-y","notes-mcp@1.1.0"],"env":[{"name":"TOKEN","input":true}]}"#,
  ])
  func anotherLaunchOrNewKeyNeedsReview(next: String) throws {
    let old = try spec(#"{"type":"stdio","command":"npx","args":["-y","notes-mcp@1.0.0"]}"#)
    #expect(McpUpdateReview.isNeeded(from: old, to: try spec(next)))
  }

  @Test func anotherAddressNeedsReview() throws {
    let old = try spec(#"{"type":"stdio","command":"run","args":["ssh@10.0.0.1"]}"#)
    let new = try spec(#"{"type":"stdio","command":"run","args":["ssh@10.0.0.2"]}"#)
    #expect(McpUpdateReview.isNeeded(from: old, to: new))
  }

  @Test func keysAskedForNeedReviewEvenWhenUnchanged() throws {
    let same = try spec(
      #"{"type":"http","url":"https://a.example/mcp","headers":[{"name":"Authorization","input":true}]}"#)
    #expect(McpUpdateReview.isNeeded(from: same, to: same))
  }

  @Test func failuresAndReviewsAreNotCountedAsUpdated() {
    var report = MarketUpdateReport()
    report.add(.updated, name: "A")
    report.add(.failed("offline"), name: "B")
    report.add(.needsReview, name: "C")
    report.add(.skipped, name: "D")
    #expect(report.updated == 1)
    #expect(report.failed == [.init(name: "B", reason: "offline")])
    #expect(report.needsReview == ["C"])
    #expect(report.needsAttention)
  }
}
