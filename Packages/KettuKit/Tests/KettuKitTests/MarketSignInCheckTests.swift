import KettuKit
import Testing

struct MarketSignInCheckTests {
  private func check(_ connection: MarketConnection?, wasConnected: Bool = false) -> MarketSignInCheck {
    MarketSignInCheck("linear", in: connection.map { ["linear": $0] } ?? [:], wasConnected: wasConnected)
  }

  @Test func aServerNowConnectedFinishesTheSignIn() {
    #expect(check(.connected(account: "sam")) == .connected(account: "sam"))
  }

  @Test func aConnectionFromBeforeTheSignInDoesNotFinishIt() {
    #expect(check(.connected(account: "sam"), wasConnected: true) == .unfinished)
  }

  @Test func anyOtherStateLeavesItUnfinished() {
    for state: MarketConnection? in [
      nil, .disconnected, .needsReconnect(reason: "expired"), .error(message: "denied"),
    ] {
      #expect(check(state) == .unfinished)
    }
  }

  @Test func unreadConnectionsSayNothing() {
    #expect(MarketSignInCheck("linear", in: nil, wasConnected: false) == .unread)
  }
}
