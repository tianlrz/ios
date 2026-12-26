import Foundation
import Testing

@testable import KettuKit

@Suite struct BotRoleDraftTests {
  @Test func untouchedTextFollowsTheRole() {
    var draft = BotRoleDraft(role: "old", hash: "a")
    draft.follow(role: "new", hash: "b")
    #expect(draft == BotRoleDraft(role: "new", hash: "b"))
    #expect(!draft.isBehind("new"))
  }

  @Test func typedTextStaysWithTheHashItStartedFrom() {
    var draft = BotRoleDraft(role: "old", hash: "a")
    draft.text = "mine"
    draft.follow(role: "new", hash: "b")
    #expect(draft.text == "mine")
    #expect(draft.baseHash == "a")
    #expect(draft.isBehind("new"))
    #expect(!draft.isBehind("old"))
  }

  @Test func rebasingKeepsTheTextOverTheNewerRole() {
    var draft = BotRoleDraft(role: "old", hash: "a")
    draft.text = "mine"
    draft.rebase(role: "new", hash: "b")
    #expect(draft.text == "mine")
    #expect(draft.baseHash == "b")
    #expect(!draft.isBehind("new"))
  }

  @Test func textThatAlreadySaysTheRoleIsNotBehind() {
    var draft = BotRoleDraft(role: "old", hash: "a")
    draft.text = "new"
    #expect(!draft.isBehind("new"))
    draft.follow(role: "new", hash: "b")
    #expect(!draft.edited)
    #expect(draft.baseHash == "b")
  }

  @Test func theHashIsReadAndSentBack() throws {
    let bot = try JSONDecoder().decode(
      BotView.self,
      from: Data(#"{"id":"b","name":"B","handle":"b","roleMarkdown":"old","roleHash":"abc"}"#.utf8))
    #expect(bot.roleHash == "abc")
    let sent = try JSONValue(encoding: BotChanges(roleMarkdown: "mine", expectedRoleHash: bot.roleHash))
    #expect(sent["expectedRoleHash"]?.stringValue == "abc")
    // A host without the hash gets no key, which it would refuse.
    #expect(try JSONValue(encoding: BotChanges(roleMarkdown: "mine"))["expectedRoleHash"] == nil)
  }
}
