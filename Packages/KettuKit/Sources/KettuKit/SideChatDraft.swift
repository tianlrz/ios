/// What is written for a side chat and not asked yet, kept per session while its panel is closed.
public struct SideChatDraft: Hashable, Sendable {
  public var text = ""
  /// A passage of a reply the question is about.
  public var quote: String?

  public init(text: String = "", quote: String? = nil) {
    self.text = text
    self.quote = quote
  }

  /// Puts a question that did not go back, ahead of what was written and quoted since.
  public mutating func putBack(_ unsent: SideChatDraft) {
    text = SessionDraft.text(unsent.text, aheadOf: text)
    let quotes = [unsent.quote, quote].compactMap(\.self)
    quote = quotes.isEmpty ? nil : quotes.joined(separator: "\n\n")
  }
}
