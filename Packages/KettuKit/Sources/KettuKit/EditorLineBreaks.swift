/// The line breaks of a file under edit (the desktop's `editor-text.ts`). The editor holds LF text;
/// what is written gets each line's own break back, and new lines the file's usual one.
public struct EditorLineBreaks: Sendable {
  private let lines: [Substring.UnicodeScalarView]
  /// The break after each line but the last.
  private let breaks: [String]
  /// The break the file uses most, the earliest of equals; LF when it has none.
  public let usual: String
  private let mixed: Bool

  /// The file's text as the editor shows it.
  public let text: String

  public init(_ file: String) {
    (lines, breaks) = Self.split(file)
    var counts: [String: Int] = [:]
    var order: [String] = []
    for found in breaks {
      if counts[found] == nil { order.append(found) }
      counts[found, default: 0] += 1
    }
    var usual = order.first ?? "\n"
    for found in order where counts[found, default: 0] > counts[usual, default: 0] { usual = found }
    self.usual = usual
    mixed = order.count > 1
    text = Self.join(lines, Array(repeating: "\n", count: breaks.count))
  }

  /// `draft`, the edited `text`, as it goes to disk.
  public func restoring(_ draft: String) -> String {
    let new = Self.split(draft).lines
    var out = Array(repeating: usual, count: max(0, new.count - 1))
    if mixed {
      for (old, at) in Self.pairs(lines, new) where old < breaks.count && at < out.count {
        out[at] = breaks[old]
      }
      // A CR and an LF with nothing between would read as one break.
      for at in out.indices.dropLast() where out[at] == "\r" && new[at + 1].isEmpty && out[at + 1] == "\n" {
        out[at] = "\r\n"
      }
    }
    return Self.join(new, out)
  }

  /// Which old line each new one carries on: the unchanged ones, and in each changed stretch the
  /// lines matched from its end, as the end of a split or joined line keeps the break.
  private static func pairs(
    _ old: [Substring.UnicodeScalarView], _ new: [Substring.UnicodeScalarView]
  ) -> [(Int, Int)] {
    let a = old.map { String($0) }
    let b = new.map { String($0) }
    var head = 0
    while head < min(a.count, b.count), a[head] == b[head] { head += 1 }
    var tail = 0
    while tail < min(a.count, b.count) - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
    var pairs = (0..<head).map { ($0, $0) }
    pairs += (0..<tail).map { (a.count - tail + $0, b.count - tail + $0) }

    let left = Array(a[head..<a.count - tail])
    let right = Array(b[head..<b.count - tail])
    var removed: Set<Int> = []
    var inserted: Set<Int> = []
    // A diff of thousands of changed lines costs too much; those are matched by their place.
    if min(left.count, right.count) <= 4000 {
      for change in right.difference(from: left) {
        switch change {
        case .remove(let at, _, _): removed.insert(at)
        case .insert(let at, _, _): inserted.insert(at)
        }
      }
    } else {
      removed = Set(left.indices)
      inserted = Set(right.indices)
    }
    var i = 0
    var j = 0
    while i < left.count || j < right.count {
      let (gapOld, gapNew) = (i, j)
      while removed.contains(i) { i += 1 }
      while inserted.contains(j) { j += 1 }
      for back in 0..<min(i - gapOld, j - gapNew) { pairs.append((head + i - 1 - back, head + j - 1 - back)) }
      if i < left.count, j < right.count {
        pairs.append((head + i, head + j))
        i += 1
        j += 1
      } else if i == gapOld, j == gapNew {
        break
      }
    }
    return pairs
  }

  private static func split(_ text: String) -> (lines: [Substring.UnicodeScalarView], breaks: [String]) {
    let scalars = text[...].unicodeScalars
    var lines: [Substring.UnicodeScalarView] = []
    var breaks: [String] = []
    var start = scalars.startIndex
    var i = start
    while i < scalars.endIndex {
      let scalar = scalars[i]
      var next = scalars.index(after: i)
      if scalar == "\n" || scalar == "\r" {
        lines.append(scalars[start..<i])
        if scalar == "\r", next < scalars.endIndex, scalars[next] == "\n" {
          next = scalars.index(after: next)
          breaks.append("\r\n")
        } else {
          breaks.append(scalar == "\r" ? "\r" : "\n")
        }
        start = next
      }
      i = next
    }
    lines.append(scalars[start...])
    return (lines, breaks)
  }

  private static func join(_ lines: [Substring.UnicodeScalarView], _ breaks: [String]) -> String {
    var out = String.UnicodeScalarView()
    for (at, line) in lines.enumerated() {
      out.append(contentsOf: line)
      if at < breaks.count { out.append(contentsOf: breaks[at].unicodeScalars) }
    }
    return String(out)
  }
}
