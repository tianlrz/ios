import Foundation

// What a Bot's view carries of lists that grow without end, and how the rest is read: the newest
// entries come with the view, older ones a page at a time from a cursor. Mirrors the computer's
// `shared/bot-paging.ts`.

/// Where a list goes on, the newest first: after the entry of this time and id.
public struct BotPageCursor: Codable, Hashable, Sendable {
  public var at: Double
  public var id: String

  public init(at: Double, id: String) {
    self.at = at
    self.id = id
  }

  /// Whether the entry at this cursor comes later in the list than `other`, being older.
  func isPast(_ other: BotPageCursor) -> Bool {
    at < other.at || (at == other.at && id < other.id)
  }

  var wire: JSONValue { .object(["at": .double(at), "id": .string(id)]) }
}

/// How long a list is, and where it goes on past what was sent; nil when that was all of it.
public struct BotPageMark: Codable, Hashable, Sendable {
  public var total: Int
  public var before: BotPageCursor?

  public init(total: Int, before: BotPageCursor? = nil) {
    self.total = total
    self.before = before
  }
}

/// What a view's `chats` leaves out; absent from computers that send every chat.
public struct BotChatPage: Codable, Hashable, Sendable {
  public var open: BotPageMark
  public var archived: BotPageMark
  /// Chats that left the Bot lately, for a device that had loaded them.
  public var removed: [String]

  public init(open: BotPageMark, archived: BotPageMark, removed: [String] = []) {
    self.open = open
    self.archived = archived
    self.removed = removed
  }
}

/// Response of `bots.chats`.
public struct BotChatsResult: Codable, Hashable, Sendable {
  public var chats: [BotChat]
  public var before: BotPageCursor?

  public init(chats: [BotChat], before: BotPageCursor? = nil) {
    self.chats = chats
    self.before = before
  }
}

/// Response of `bots.requests`.
public struct BotRequestsResult: Codable, Hashable, Sendable {
  public var requests: [BotRequest]
  public var before: BotPageCursor?

  public init(requests: [BotRequest], before: BotPageCursor? = nil) {
    self.requests = requests
    self.before = before
  }
}

extension BotChat {
  var cursor: BotPageCursor { BotPageCursor(at: updatedAt, id: id) }
}

extension BotView {
  /// The archived chats a computer sends with every view, and so the most this device saves.
  static let savedArchivedChats = 20

  /// Whether a view without `chat` leaves it out for its age, rather than for being gone.
  private func leavesOut(_ chat: BotChat) -> Bool {
    guard let chatPage, !chatPage.removed.contains(chat.id) else { return false }
    let mark = chat.archived ? chatPage.archived : chatPage.open
    guard let before = mark.before else { return false }
    return chat.cursor.isPast(before)
  }

  /// Chats in the order a Bot keeps them, the oldest first after the default one.
  private static func inBotOrder(_ chats: [BotChat]) -> [BotChat] {
    guard let first = chats.first else { return [] }
    return [first] + chats.dropFirst().sorted { $0.createdAt < $1.createdAt }
  }

  /// The further of two marks, unless entries between them were never loaded.
  private static func further(_ loaded: [BotChat], _ previous: BotPageMark, _ next: BotPageMark) -> BotPageMark {
    guard let start = next.before else { return next }
    var mark = next
    // Loaded entries reaching the new mark leave no gap, so the old mark still holds.
    if loaded.contains(where: { !$0.cursor.isPast(start) }) { mark.before = previous.before }
    return mark
  }

  /// This new view with the older chats `previous` had loaded kept in it. A chat the view would
  /// have carried and does not is gone, and so is one it names as removed.
  func keepingChats(of previous: BotView?) -> BotView {
    guard let page = chatPage, let previous, let loaded = previous.chatPage, let old = previous.chats, let chats
    else { return self }
    let sent = Set(chats.map(\.id))
    let older = old.filter { !sent.contains($0.id) && leavesOut($0) }
    var merged = self
    if !older.isEmpty { merged.chats = Self.inBotOrder(chats + older) }
    merged.chatPage?.open = Self.further(old.filter { !$0.archived }, loaded.open, page.open)
    merged.chatPage?.archived = Self.further(old.filter(\.archived), loaded.archived, page.archived)
    return merged
  }

  /// This view with a page of archived chats read from `from`. The mark moves on only when the
  /// view did not start over meanwhile.
  func addingArchivedChats(_ result: BotChatsResult, from: BotPageCursor) -> BotView {
    var answered = Dictionary(result.chats.map { ($0.id, $0) }) { _, last in last }
    var next = self
    var known = (chats ?? []).map { answered.removeValue(forKey: $0.id) ?? $0 }
    if !answered.isEmpty { known = Self.inBotOrder(known + result.chats.filter { answered[$0.id] != nil }) }
    next.chats = known
    if chatPage?.archived.before == from { next.chatPage?.archived.before = result.before }
    return next
  }

  /// This view as this device saves it: the pages read since are left to be read again.
  var trimmedForSaving: BotView {
    guard chatPage != nil, let chats else { return self }
    let archived = chats.filter(\.archived).sorted { $1.cursor.isPast($0.cursor) }
    guard archived.count > Self.savedArchivedChats else { return self }
    let kept = archived.prefix(Self.savedArchivedChats)
    let ids = Set(kept.map(\.id))
    var trimmed = self
    trimmed.chats = chats.filter { !$0.archived || ids.contains($0.id) }
    trimmed.chatPage?.archived.before = kept.last?.cursor
    return trimmed
  }
}
