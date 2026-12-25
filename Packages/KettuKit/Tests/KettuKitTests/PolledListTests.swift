import Testing

@testable import KettuKit

@Suite struct PolledListTests {
  @Test func failedReadKeepsWhatWasRead() {
    var list = PolledList<String, Int>()
    list.succeed([1, 2], for: "a")
    list.fail("offline", for: "a")
    #expect(list.items(for: "a") == [1, 2])
    #expect(list.error(for: "a") == "offline")
    list.succeed([3], for: "a")
    #expect(list.items(for: "a") == [3])
    #expect(list.error(for: "a") == nil)
  }

  @Test func neverReadIsAFailureRatherThanEmpty() {
    var list = PolledList<String, Int>()
    list.fail("offline", for: "a")
    #expect(list.items(for: "a") == nil)
    #expect(list.error(for: "a") == "offline")
  }

  @Test func anotherQuestionShowsNothingOld() {
    var list = PolledList<String, Int>()
    list.succeed([1], for: "a")
    #expect(list.items(for: "b") == nil)
    list.fail("offline", for: "b")
    #expect(list.items(for: "b") == nil)
    #expect(list.error(for: "a") == nil)
    #expect(list.items(for: "a") == [1])
  }
}
