import Foundation

/// A group reply the owner is changing before it goes. It is kept until the computer takes it, so a
/// send that fails loses nothing.
public struct ChannelReplyDraft: Equatable, Sendable {
  /// The most the computer takes, counted as it counts: UTF-16 units (`BOT_CHANNEL_REPLY_CHARS`).
  public static let limit = 20_000

  public var text: String
  public private(set) var sending = false
  /// Why the last send did not go.
  public private(set) var failure: String?

  public init(_ text: String) {
    self.text = text
  }

  /// The changed text the card shows and its Send sends; nil while it is still the reply as written.
  /// Emptied counts as changed, so the original never goes in its place.
  public func changes(from body: String) -> String? {
    text == body ? nil : text
  }

  public var length: Int { text.utf16.count }
  public var tooLong: Bool { length > Self.limit }

  public func canSend(connected: Bool) -> Bool {
    connected && !sending && !tooLong && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  public mutating func send() {
    sending = true
    failure = nil
  }

  public mutating func failed(_ reason: String?) {
    sending = false
    failure = reason
  }
}
