import Testing

@testable import KettuKit

@Suite struct SideChatDraftTests {
  @Test func aQuestionThatDidNotGoComesBackWithItsPassage() {
    var draft = SideChatDraft()
    draft.putBack(SideChatDraft(text: "why?", quote: "the passage"))
    #expect(draft == SideChatDraft(text: "why?", quote: "the passage"))
  }

  @Test func whatWasWrittenSinceStaysAfterIt() {
    var draft = SideChatDraft(text: "and this", quote: "newer")
    draft.putBack(SideChatDraft(text: "why?", quote: "older"))
    #expect(draft == SideChatDraft(text: "why?\nand this", quote: "older\n\nnewer"))
  }

  @Test func aQuestionWithoutAPassageLeavesTheNewerOne() {
    var draft = SideChatDraft(quote: "newer")
    draft.putBack(SideChatDraft(text: "why?"))
    #expect(draft == SideChatDraft(text: "why?", quote: "newer"))
  }
}
