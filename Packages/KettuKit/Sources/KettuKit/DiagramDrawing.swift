import Foundation

/// A page of a diagram with every place worked out: the nodes' boxes, the ways its edges take and
/// where their words stand. The computer stores places, so a page is normally only routed here.
public struct DiagramDrawing: Hashable, Sendable {
  public struct Node: Hashable, Sendable, Identifiable {
    public var node: Diagram.Node
    public var box: CGRect
    public var id: String { node.id }
  }

  public struct Edge: Hashable, Sendable {
    public var edge: Diagram.Edge
    /// The corners, both ends included; a curve's four control points when `curved`.
    public var points: [CGPoint]
    public var curved: Bool
    /// The box its words stand in; nil without words.
    public var label: CGRect?
  }

  public var direction: Diagram.Direction
  /// The lanes, which lie under everything else.
  public var lanes: [Node]
  public var nodes: [Node]
  public var edges: [Edge]
  /// Everything drawn lies inside it.
  public var bounds: CGRect

  /// The strip of a lane that holds its name.
  public static let laneTitle: CGFloat = 36

  public init(_ page: Diagram.Page) {
    let placed = Self.place(page)
    direction = page.direction
    lanes = placed.filter { $0.node.shape == .lane }
    nodes = placed.filter { $0.node.shape != .lane }
    edges = DiagramRouter(nodes: nodes, byId: Dictionary(uniqueKeysWithValues: placed.map { ($0.id, $0) }))
      .route(page.edges)
    var bounds = CGRect.null
    for node in placed { bounds = bounds.union(node.box) }
    for edge in edges {
      for point in edge.points { bounds = bounds.union(CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)) }
      if let label = edge.label { bounds = bounds.union(label) }
    }
    self.bounds = bounds.isNull ? .zero : bounds
  }

  /// A lane's name stands on the side the page reads from.
  public func strip(of lane: Node) -> CGRect {
    let box = lane.box
    let title = Self.laneTitle
    return switch direction {
    case .right: CGRect(x: box.minX, y: box.minY, width: title, height: box.height)
    case .left: CGRect(x: box.maxX - title, y: box.minY, width: title, height: box.height)
    case .down: CGRect(x: box.minX, y: box.minY, width: box.width, height: title)
    case .up: CGRect(x: box.minX, y: box.maxY - title, width: box.width, height: title)
    }
  }

  // MARK: Places

  /// A node's size when the file gives none, by about how many lines its words take.
  private static func size(of node: Diagram.Node) -> CGSize {
    let (width, height): (CGFloat, CGFloat) =
      switch node.shape {
      case .step: (160, 52)
      case .decision: (176, 84)
      case .startEnd: (140, 44)
      case .data: (148, 68)
      case .text: (160, 26)
      case .note: (200, 60)
      case .lane: (480, 140)
      }
    let w = node.w.map { CGFloat($0) } ?? width
    if let h = node.h { return CGSize(width: w, height: h) }
    if node.shape == .lane { return CGSize(width: w, height: height) }
    let lines = node.text.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { total, line in
      total + max(1, Int((textWidth(line, size: 13) / max(40, w - 24)).rounded(.up)))
    }
    return CGSize(width: w, height: max(height, CGFloat(min(lines, 40)) * 18 + 16))
  }

  /// About how wide `text` is, which needs no font: wide scripts take an em, others a little over
  /// half of one.
  static func textWidth(_ text: some StringProtocol, size: CGFloat) -> CGFloat {
    text.unicodeScalars.reduce(0) { $0 + ($1.value >= 0x2E80 ? 1 : 0.58) * size }
  }

  /// Every node's box. Those the file places stay there; the others are set out in columns along
  /// the way the page reads, a step after what leads to it, clear of the placed ones.
  private static func place(_ page: Diagram.Page) -> [Node] {
    var boxes: [String: CGRect] = [:]
    for node in page.nodes {
      if let x = node.x, let y = node.y { boxes[node.id] = CGRect(origin: CGPoint(x: x, y: y), size: size(of: node)) }
    }
    let loose = page.nodes.filter { boxes[$0.id] == nil && $0.shape != .lane }
    if !loose.isEmpty {
      let across = page.direction.isAcross
      let sign: CGFloat = page.direction == .left || page.direction == .up ? -1 : 1
      let ranks = ranks(loose.map(\.id), page.edges)
      let below = boxes.values.reduce(0) { max($0, across ? $1.maxY + 48 : $1.maxX + 48) }
      let lanes = page.nodes.filter { $0.shape == .lane }.map(\.id)
      var filled: [String: Int] = [:]
      for node in loose {
        let rank = ranks[node.id] ?? 0
        let band = node.lane.flatMap(lanes.firstIndex) ?? 0
        let cell = "\(band)/\(rank)"
        let at = filled[cell, default: 0]
        filled[cell] = at + 1
        let size = size(of: node)
        let along = sign * CGFloat(rank) * (across ? 232 : 140) + (across ? laneTitle + 24 : 0)
        let beside = below + CGFloat(band) * (across ? 200 : 260) + CGFloat(at) * (across ? 104 : 200) + 24
        boxes[node.id] = CGRect(
          origin: across ? CGPoint(x: along, y: beside) : CGPoint(x: beside, y: along + laneTitle + 24), size: size)
      }
    }
    for lane in page.nodes where lane.shape == .lane && boxes[lane.id] == nil {
      let members = page.nodes.filter { $0.lane == lane.id }.compactMap { boxes[$0.id] }
      var box = members.reduce(CGRect.null) { $0.union($1) }
      if box.isNull {
        let last = boxes.values.reduce(0) { max($0, $1.maxY) }
        box = CGRect(origin: CGPoint(x: 0, y: last + 16), size: size(of: lane))
      } else {
        box = box.insetBy(dx: -24, dy: -24)
        if page.direction.isAcross { box.origin.x -= laneTitle } else { box.origin.y -= laneTitle }
        if page.direction.isAcross { box.size.width += laneTitle } else { box.size.height += laneTitle }
      }
      boxes[lane.id] = box
    }
    return page.nodes.compactMap { node in boxes[node.id].map { Node(node: node, box: $0) } }
  }

  /// How many steps each node is from a start, going round no loop twice.
  private static func ranks(_ ids: [String], _ edges: [Diagram.Edge]) -> [String: Int] {
    let among = Set(ids)
    var next: [String: [String]] = [:]
    var incoming: [String: Int] = [:]
    for edge in edges where edge.from != edge.to && among.contains(edge.from) && among.contains(edge.to) {
      next[edge.from, default: []].append(edge.to)
      incoming[edge.to, default: 0] += 1
    }
    var ranks: [String: Int] = [:]
    var seen = Set<String>()
    // Starts first, then whatever only a loop reaches.
    for start in ids.filter({ incoming[$0] == nil }) + ids where !seen.contains(start) {
      var queue = [start]
      seen.insert(start)
      var head = 0
      while head < queue.count {
        let id = queue[head]
        head += 1
        for to in next[id] ?? [] where !seen.contains(to) {
          seen.insert(to)
          ranks[to] = (ranks[id] ?? 0) + 1
          queue.append(to)
        }
      }
    }
    return ranks
  }
}
