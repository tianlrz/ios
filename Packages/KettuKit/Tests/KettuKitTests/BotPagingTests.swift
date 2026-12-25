import Foundation
import Testing

@testable import KettuKit

struct BotPagingTests {
  /// A view carrying the archived chats of `ids`, out of `total`, the older a chat the lower its number.
  private func view(_ ids: [Int], total: Int, before: Int?, removed: [String] = []) -> BotView {
    var bot = BotView(id: "b", name: "Bot", handle: "bot", chats: ids.map(chat))
    bot.chatPage = BotChatPage(
      open: BotPageMark(total: 0),
      archived: BotPageMark(total: total, before: before.map(cursor)), removed: removed)
    return bot
  }

  private func chat(_ n: Int) -> BotChat {
    BotChat(
      id: "c\(n)", kind: .user, sessionId: nil, title: "", archived: true, createdAt: Double(n),
      updatedAt: Double(n))
  }

  private func cursor(_ n: Int) -> BotPageCursor { BotPageCursor(at: Double(n), id: "c\(n)") }

  private func ids(_ cache: HostCache) -> Set<String> {
    Set((cache.bots["b"]?.chats ?? []).map(\.id))
  }

  private func paged() -> HostCache {
    var cache = HostCache()
    cache.load(bots: BotList(bots: [view([5, 6], total: 4, before: 5)], requests: []))
    cache.addArchivedChats(BotChatsResult(chats: [chat(3), chat(4)], before: cursor(3)), to: "b", from: cursor(5))
    return cache
  }

  @Test func readsTheMarks() throws {
    let list = try JSONDecoder().decode(
      BotList.self,
      from: Data(
        #"""
        {"bots":[{"id":"b","name":"Bot","chatPage":{"open":{"total":1,"before":null},
        "archived":{"total":30,"before":{"at":7,"id":"c7"}},"removed":["x"]}}],
        "olderRequests":{"b":{"at":9,"id":"r9"}}}
        """#.utf8))
    #expect(list.bots[0].chatPage?.archived == BotPageMark(total: 30, before: BotPageCursor(at: 7, id: "c7")))
    #expect(list.bots[0].chatPage?.removed == ["x"])
    #expect(list.olderRequests?["b"] == BotPageCursor(at: 9, id: "r9"))
  }

  @Test func keepsLoadedChatsThroughAnUpdate() {
    var cache = paged()
    // A newer chat is put away, so the view now leaves out the fifth too.
    cache.applyBotSnapshot(view([6, 7], total: 5, before: 6))
    #expect(ids(cache) == ["c3", "c4", "c5", "c6", "c7"])
    #expect(cache.bots["b"]?.chatPage?.archived == BotPageMark(total: 5, before: cursor(3)))
  }

  @Test func keepsLoadedChatsWhenAViewArrivesWhileTheListIsRead() {
    var cache = paged()
    cache.listAsked(.bots)
    cache.apply(.botChanged(view([6, 7], total: 5, before: 6)))
    cache.load(bots: BotList(bots: [view([5, 6], total: 4, before: 5)], requests: []))
    #expect(ids(cache) == ["c3", "c4", "c5", "c6", "c7"])
    #expect(cache.bots["b"]?.chatPage?.archived == BotPageMark(total: 5, before: cursor(3)))
  }

  @Test func forgetsTheMarksOfABotRemovedWhileTheListIsRead() {
    var cache = HostCache()
    let list = BotList(bots: [view([5], total: 1, before: nil)], requests: [], olderRequests: ["b": cursor(9)])
    cache.load(bots: list)
    cache.listAsked(.bots)
    cache.apply(.botRemoved(botId: "b"))
    cache.load(bots: list)
    #expect(cache.bots["b"] == nil)
    #expect(cache.olderBotRequests["b"] == nil)
    #expect(cache.cached().olderBotRequests?["b"] == nil)
  }

  @Test func dropsChatsThatLeft() {
    var cache = paged()
    cache.applyBotSnapshot(view([5, 6], total: 3, before: 5, removed: ["c3"]))
    #expect(ids(cache) == ["c4", "c5", "c6"])
  }

  @Test func savesOnlyWhatTheViewsCarry() {
    var cache = HostCache()
    cache.load(bots: BotList(bots: [view(Array(11...30), total: 25, before: 11)], requests: []))
    cache.addArchivedChats(BotChatsResult(chats: [chat(9), chat(10)], before: cursor(9)), to: "b", from: cursor(11))
    let saved = cache.cached().bots?.first
    #expect(saved?.chats?.count == 20)
    #expect(saved?.chatPage?.archived.before == cursor(11))
  }

  @Test func readsOlderRequestsOnceAndDoesNotSaveThem() {
    let request = { (n: Int) in
      BotRequest(
        id: "r\(n)", botId: "b", title: "", source: BotRequestSource(kind: .main), projectPath: "",
        agentId: "claude-code", status: .delivered, createdAt: Double(n), updatedAt: Double(n))
    }
    var cache = HostCache()
    cache.load(bots: BotList(bots: [], requests: [request(9)], olderRequests: ["b": cursor(9)]))
    cache.addRequests(
      BotRequestsResult(requests: [request(8), request(9)], before: cursor(8)), to: "b", from: cursor(9))
    #expect(Set(cache.botRequests.keys) == ["r8", "r9"])
    #expect(cache.olderBotRequests["b"] == cursor(8))
    #expect(cache.cached().botRequests?.map(\.id) == ["r9"])
    #expect(cache.cached().olderBotRequests?["b"] == cursor(9))
    // A late answer for a place the list has left is dropped.
    cache.addRequests(BotRequestsResult(requests: [request(7)], before: nil), to: "b", from: cursor(9))
    #expect(Set(cache.botRequests.keys) == ["r8", "r9"])
  }
}
