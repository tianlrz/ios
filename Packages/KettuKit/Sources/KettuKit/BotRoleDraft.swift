import Foundation

/// ROLE.md as it is being written, and the role it was written over. The computer's role can change
/// meanwhile, edited there or by the Bot itself.
public struct BotRoleDraft: Equatable, Sendable {
  public var text: String
  /// The role `text` started from.
  public private(set) var base: String
  /// Names `base`, for `BotChanges.expectedRoleHash`.
  public private(set) var baseHash: String?

  public init(role: String, hash: String?) {
    text = role
    base = role
    baseHash = hash
  }

  public var edited: Bool { text != base }

  /// The role is now `role`: untouched text, or text that already says it, moves over to it.
  public mutating func follow(role: String, hash: String?) {
    guard !edited || text == role else { return }
    self = BotRoleDraft(role: role, hash: hash)
  }

  /// Saving `text` would undo a change made to the role since it was started.
  public func isBehind(_ role: String) -> Bool { role != base && role != text }

  /// Keeps `text`, to be saved over `role`.
  public mutating func rebase(role: String, hash: String?) {
    base = role
    baseHash = hash
  }
}

extension HostRequestError {
  /// `bots.update` found ROLE.md changed since the text being saved was started.
  public var isRoleConflict: Bool { reason == "role_conflict" }
}
