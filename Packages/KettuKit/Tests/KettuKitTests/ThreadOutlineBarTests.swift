import Testing

@testable import KettuKit

struct ThreadOutlineBarTests {
  @Test(arguments: [(1, false), (2, false), (100, false), (200, true), (5000, true)])
  func ticksCrowdOnlyInALongThread(count: Int, crowded: Bool) {
    #expect(ThreadOutlineBarLayout(height: 700, count: count).isCrowded == crowded)
  }

  @Test func aShortScreenCrowdsSooner() {
    #expect(ThreadOutlineBarLayout(height: 300, count: 100).isCrowded)
  }
}
