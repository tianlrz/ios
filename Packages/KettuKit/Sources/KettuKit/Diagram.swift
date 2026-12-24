import Foundation

/// A diagram, `diagram.json`: pages of nodes and the edges between them, as the desktop's
/// `shared/diagram/format.ts` describes it. The phone only shows it, so what it can still draw it
/// draws: a shape or a color it does not know falls back, a node without an id or an edge without
/// its ends is left out, and fields it does not know are passed over.
public struct Diagram: Hashable, Sendable {
  public enum Shape: String, Hashable, Sendable {
    case step, decision, data, text, note, lane
    case startEnd = "start-end"
  }

  public enum Color: String, Hashable, Sendable, CaseIterable {
    case gray, blue, green, amber, red, violet
  }

  public enum Direction: String, Hashable, Sendable {
    case right, down, left, up

    /// Whether the page reads across, so its lanes are bands one over the other.
    public var isAcross: Bool { self == .right || self == .left }
  }

  public enum Route: String, Hashable, Sendable { case elbow, curve, line }

  public enum Arrow: String, Hashable, Sendable { case end, both, none }

  public enum Side: String, Hashable, Sendable, CaseIterable { case top, right, bottom, left }

  public struct Node: Hashable, Sendable, Identifiable {
    public var id: String
    public var shape: Shape
    public var text: String
    public var color: Color?
    public var lane: String?
    public var x: Double?
    public var y: Double?
    public var w: Double?
    public var h: Double?

    public init(
      id: String, shape: Shape = .step, text: String = "", color: Color? = nil, lane: String? = nil, x: Double? = nil,
      y: Double? = nil, w: Double? = nil, h: Double? = nil
    ) {
      self.id = id
      self.shape = shape
      self.text = text
      self.color = color
      self.lane = lane
      self.x = x
      self.y = y
      self.w = w
      self.h = h
    }
  }

  public struct Edge: Hashable, Sendable {
    public var from: String
    public var to: String
    public var text: String
    public var route: Route
    public var dashed: Bool
    public var arrow: Arrow
    public var color: Color?
    public var fromSide: Side?
    public var toSide: Side?

    public init(
      from: String, to: String, text: String = "", route: Route = .elbow, dashed: Bool = false, arrow: Arrow = .end,
      color: Color? = nil, fromSide: Side? = nil, toSide: Side? = nil
    ) {
      self.from = from
      self.to = to
      self.text = text
      self.route = route
      self.dashed = dashed
      self.arrow = arrow
      self.color = color
      self.fromSide = fromSide
      self.toSide = toSide
    }
  }

  public struct Page: Hashable, Sendable, Identifiable {
    public var id: String
    /// Empty when the file names none.
    public var name: String
    public var direction: Direction
    public var nodes: [Node]
    public var edges: [Edge]

    public init(id: String, name: String = "", direction: Direction = .right, nodes: [Node], edges: [Edge] = []) {
      self.id = id
      self.name = name
      self.direction = direction
      self.nodes = nodes
      self.edges = edges
    }
  }

  public var title: String?
  public var pages: [Page]

  public init(title: String? = nil, pages: [Page]) {
    self.title = title
    self.pages = pages
  }

  /// The desktop's limits, which keep what a phone lays out and draws bounded.
  public enum Limits {
    /// Of the file, in UTF-16 units.
    public static let file = 1_000_000
    public static let pages = 30
    public static let nodes = 300
    public static let edges = 600
    public static let allNodes = 1500
    public static let allEdges = 3000
    /// How far from the origin a node may stand, and how small or large it may be.
    public static let place = 200_000.0
    public static let minSize = 16.0
    public static let size = 100_000.0
    /// The longest text kept of a node: a note's.
    public static let text = 2000
    public static let label = 120
    public static let name = 120
  }

  public enum Failure: Error, Equatable {
    /// Not JSON, or not an object with a list of pages.
    case damaged
    /// Past one of the desktop's limits.
    case tooLarge
  }

  public static func parse(_ data: Data) throws -> Diagram {
    // A UTF-16 unit takes at most three bytes of UTF-8, so a longer file need not be read.
    guard data.count <= Limits.file * 3 else { throw Failure.tooLarge }
    guard String(decoding: data, as: UTF8.self).utf16.count <= Limits.file else { throw Failure.tooLarge }
    guard let json = try? JSONValue(parsing: data), let list = items(json["pages"]) else {
      throw Failure.damaged
    }
    guard list.count <= Limits.pages else { throw Failure.tooLarge }
    var allNodes = 0
    var allEdges = 0
    var pageIds = Set<String>()
    var pages: [Page] = []
    for (index, value) in list.enumerated() {
      guard value.objectValue != nil else { throw Failure.damaged }
      let nodes = items(value["nodes"]) ?? []
      let edges = items(value["edges"]) ?? []
      allNodes += nodes.count
      allEdges += edges.count
      guard nodes.count <= Limits.nodes, edges.count <= Limits.edges, allNodes <= Limits.allNodes,
        allEdges <= Limits.allEdges
      else { throw Failure.tooLarge }
      var id = value["id"]?.stringValue ?? "page-\(index + 1)"
      while !pageIds.insert(id).inserted { id += "-\(index + 1)" }
      pages.append(page(value, id: id, nodes: nodes, edges: edges))
    }
    return Diagram(title: json["title"]?.stringValue, pages: pages)
  }

  private static func items(_ json: JSONValue?) -> [JSONValue]? {
    if case .array(let list)? = json { list } else { nil }
  }

  private static func page(_ json: JSONValue, id: String, nodes: [JSONValue], edges: [JSONValue]) -> Page {
    var ids = Set<String>()
    let kept = nodes.compactMap { node($0) }.filter { ids.insert($0.id).inserted }
    let lanes = Set(kept.filter { $0.shape == .lane }.map(\.id))
    return Page(
      id: id, name: short(json["name"], Limits.name),
      direction: json["direction"]?.stringValue.flatMap(Direction.init) ?? .right,
      nodes: kept.map { node in
        var node = node
        // A lane stands in no other, and a lane named must be one.
        if node.shape == .lane || node.lane.map(lanes.contains) == false { node.lane = nil }
        return node
      },
      edges: edges.compactMap { edge($0, among: ids) })
  }

  private static func node(_ json: JSONValue) -> Node? {
    guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
    func number(_ key: String, _ range: ClosedRange<Double>) -> Double? {
      guard let value = json[key]?.numberValue, value.isFinite else { return nil }
      return min(range.upperBound, max(range.lowerBound, value))
    }
    let place = -Limits.place...Limits.place
    let size = Limits.minSize...Limits.size
    return Node(
      id: id, shape: json["shape"]?.stringValue.flatMap(Shape.init) ?? .step,
      text: short(json["text"], Limits.text), color: json["color"]?.stringValue.flatMap(Color.init),
      lane: json["lane"]?.stringValue, x: number("x", place), y: number("y", place), w: number("w", size),
      h: number("h", size))
  }

  private static func edge(_ json: JSONValue, among ids: Set<String>) -> Edge? {
    guard let from = json["from"]?.stringValue, let to = json["to"]?.stringValue, ids.contains(from),
      ids.contains(to)
    else { return nil }
    return Edge(
      from: from, to: to, text: short(json["text"], Limits.label),
      route: json["route"]?.stringValue.flatMap(Route.init) ?? .elbow, dashed: json["dashed"]?.boolValue == true,
      arrow: json["arrow"]?.stringValue.flatMap(Arrow.init) ?? .end,
      color: json["color"]?.stringValue.flatMap(Color.init),
      fromSide: json["fromSide"]?.stringValue.flatMap(Side.init),
      toSide: json["toSide"]?.stringValue.flatMap(Side.init))
  }

  /// Text of at most `limit` characters, without the ones that reorder what is around it.
  private static func short(_ json: JSONValue?, _ limit: Int) -> String {
    guard let text = json?.stringValue else { return "" }
    let clean = String.UnicodeScalarView(
      text.unicodeScalars.lazy.filter { scalar in
        !(0x202A...0x202E).contains(scalar.value) && !(0x2066...0x2069).contains(scalar.value)
          && (scalar.value >= 0x20 || scalar == "\n")
      }.prefix(limit))
    return String(clean)
  }
}
