/// What was last read for each path, and which of it a newer file list has put out of date. An old
/// answer can stay to be shown while the new one is read.
public struct PathReads<Value: Sendable>: Sendable {
  public private(set) var values: [String: Value] = [:]
  private var outdated: Set<String> = []
  /// The newest read started for a path; only its answer is taken.
  private var latest: [String: Int] = [:]
  private var started = 0

  public init() {}

  /// A newer list arrived: paths that left it are forgotten, and the rest are to be read again.
  public mutating func refresh(keeping paths: Set<String>) {
    values = values.filter { paths.contains($0.key) }
    latest = latest.filter { paths.contains($0.key) }
    outdated = Set(values.keys)
  }

  public func isDue(_ path: String) -> Bool {
    values[path] == nil || outdated.contains(path)
  }

  /// Starts a read. The answer there is stays when `keeps` says so, else `placeholder` takes its place.
  public mutating func begin(_ path: String, placeholder: Value, keeps: (Value) -> Bool) -> Int {
    started += 1
    latest[path] = started
    outdated.remove(path)
    if values[path].map(keeps) != true { values[path] = placeholder }
    return started
  }

  /// Takes a read's answer, nil for one given up. False when a later read or list overtook it.
  @discardableResult
  public mutating func finish(_ path: String, _ read: Int, with value: Value?) -> Bool {
    guard latest[path] == read else { return false }
    values[path] = value
    return true
  }
}
