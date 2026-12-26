import Testing

@testable import KettuKit

struct ChannelReplyDraftTests {
  @Test func countsAsTheComputerDoes() {
    // One "👍" is one character and two UTF-16 units, which is what the computer counts.
    var draft = ChannelReplyDraft(String(repeating: "👍", count: 10_000))
    #expect(!draft.tooLong)
    #expect(draft.canSend(connected: true))
    draft.text += "a"
    #expect(draft.tooLong)
    #expect(!draft.canSend(connected: true))
  }

  @Test func theCardSendsTheChangedTextItShows() {
    var draft = ChannelReplyDraft("On my way.")
    #expect(draft.changes(from: "On my way.") == nil)
    draft.text = "On my way, five minutes."
    #expect(draft.changes(from: "On my way.") == "On my way, five minutes.")
    draft.text = ""
    #expect(draft.changes(from: "On my way.") == "")
  }

  @Test func doesNotSendOfflineOrTwice() {
    var draft = ChannelReplyDraft("On my way.")
    #expect(!draft.canSend(connected: false))
    draft.send()
    #expect(!draft.canSend(connected: true))
  }

  @Test func keepsTheTextAndSaysWhyWhenASendFails() {
    var draft = ChannelReplyDraft("On my way.")
    draft.send()
    draft.failed("Not sent.")
    #expect(draft.text == "On my way.")
    #expect(draft.failure == "Not sent.")
    #expect(draft.canSend(connected: true))
  }
}
