/// A list read again and again, such as a server's calls. A failed read keeps what was read before
/// and says so; what was read for another question (another server or filter) is never shown.
public struct PolledList<Key: Hashable & Sendable, Item: Sendable>: Sendable {
  private var itemsKey: Key?
  private var read: [Item]?
  private var errorKey: Key?
  private var message: String?

  public init() {}

  public mutating func succeed(_ items: [Item], for key: Key) {
    (itemsKey, read) = (key, items)
    (errorKey, message) = (nil, nil)
  }

  public mutating func fail(_ error: String, for key: Key) {
    (errorKey, message) = (key, error)
  }

  /// What the last successful read of `key` gave; nil when none has succeeded.
  public func items(for key: Key) -> [Item]? {
    itemsKey == key ? read : nil
  }

  /// Why the latest read of `key` failed; stays until a read succeeds.
  public func error(for key: Key) -> String? {
    errorKey == key ? message : nil
  }
}
