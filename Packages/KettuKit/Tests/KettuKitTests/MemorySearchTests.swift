import Testing

@testable import KettuKit

@Suite struct MemorySearchTests {
  @Test func theComputerSearchesWhenNotAllIsLoaded() {
    #expect(MemorySearch.asksComputer(external: false, hasMore: true, loaded: 30, total: 80))
    #expect(MemorySearch.asksComputer(external: false, hasMore: false, loaded: 30, total: 31))
    #expect(MemorySearch.asksComputer(external: true, hasMore: false, loaded: 3, total: 3))
    #expect(!MemorySearch.asksComputer(external: false, hasMore: false, loaded: 3, total: 3))
    #expect(!MemorySearch.asksComputer(external: false, hasMore: false, loaded: 3, total: nil))
  }
}
