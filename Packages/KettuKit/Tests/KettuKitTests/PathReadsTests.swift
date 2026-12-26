import Testing

@testable import KettuKit

struct PathReadsTests {
  private func keeps(_ value: String) -> Bool { value != "loading" }

  @Test func anOldAnswerStaysUntilTheNewOneArrives() {
    var reads = PathReads<String>()
    let first = reads.begin("a", placeholder: "loading", keeps: keeps)
    #expect(reads.values["a"] == "loading")
    reads.finish("a", first, with: "old")
    #expect(!reads.isDue("a"))

    reads.refresh(keeping: ["a"])
    #expect(reads.isDue("a"))
    let second = reads.begin("a", placeholder: "loading", keeps: keeps)
    #expect(reads.values["a"] == "old" && !reads.isDue("a"))
    reads.finish("a", second, with: "failed")
    #expect(reads.values["a"] == "failed")
  }

  @Test func aPathThatLeftTheListIsForgottenAndItsLateAnswerDropped() {
    var reads = PathReads<String>()
    let read = reads.begin("a", placeholder: "loading", keeps: keeps)
    reads.refresh(keeping: ["b"])
    let taken = reads.finish("a", read, with: "late")
    #expect(!taken)
    #expect(reads.values.isEmpty && reads.isDue("a"))
  }

  @Test func onlyTheNewestReadIsTaken() {
    var reads = PathReads<String>()
    let older = reads.begin("a", placeholder: "loading", keeps: keeps)
    reads.refresh(keeping: ["a"])
    let newer = reads.begin("a", placeholder: "loading", keeps: keeps)
    reads.finish("a", newer, with: "new")
    let taken = reads.finish("a", older, with: "old")
    #expect(!taken)
    #expect(reads.values["a"] == "new")
  }

  @Test func anAnswerFromBeforeTheListChangedIsStillDue() {
    var reads = PathReads<String>()
    let read = reads.begin("a", placeholder: "loading", keeps: keeps)
    reads.refresh(keeping: ["a"])
    let taken = reads.finish("a", read, with: "old")
    #expect(taken)
    #expect(reads.isDue("a"))
  }
}
