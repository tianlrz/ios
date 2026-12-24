import Foundation

/// The ways edges take between nodes: of the elbows a person would draw from each side to each
/// side, the one that runs through the fewest nodes, then the shortest with the fewest bends. The
/// desktop also searches a way around what blocks every elbow, which this does not.
struct DiagramRouter {
  private let nodes: [DiagramDrawing.Node]
  private let byId: [String: DiagramDrawing.Node]

  /// How far a line runs straight out of a node before it turns.
  private static let stub: CGFloat = 14
  private static let bend: CGFloat = 26
  private static let blocked: CGFloat = 1000
  /// Between the ends of edges that share a side.
  private static let spread: CGFloat = 14

  init(nodes: [DiagramDrawing.Node], byId: [String: DiagramDrawing.Node]) {
    self.nodes = nodes
    self.byId = byId
  }

  private struct Way {
    var from: Diagram.Side
    var to: Diagram.Side
  }

  func route(_ edges: [Diagram.Edge]) -> [DiagramDrawing.Edge] {
    // First the sides each edge takes alone, then the ends that share a side are set apart.
    var used: [String: Int] = [:]
    let ways: [Way?] = edges.map { edge in
      guard edge.from != edge.to, let from = byId[edge.from], let to = byId[edge.to] else { return nil }
      var candidates: [Candidate] = []
      for out in edge.fromSide.map({ [$0] }) ?? Diagram.Side.allCases {
        for into in edge.toSide.map({ [$0] }) ?? Diagram.Side.allCases {
          // A side others use costs a little, so that the ways out of a node part.
          let crowd =
            CGFloat(used["\(edge.from) \(out) out", default: 0] + used["\(edge.to) \(into) in", default: 0]) * 12
            + CGFloat(used["\(edge.from) \(out) in", default: 0] + used["\(edge.to) \(into) out", default: 0]) * 70
          candidates += elbows(from, out, 0, to, into, 0, extra: crowd)
        }
      }
      guard let way = best(candidates, from, to)?.way else { return nil }
      used["\(edge.from) \(way.from) out", default: 0] += 1
      used["\(edge.to) \(way.to) in", default: 0] += 1
      return way
    }

    var shared: [String: [(edge: Int, out: Bool, toward: CGFloat)]] = [:]
    for (index, edge) in edges.enumerated() {
      guard let way = ways[index], let from = byId[edge.from], let to = byId[edge.to] else { continue }
      let upright = way.from == .left || way.from == .right
      shared["\(edge.from) \(way.from)", default: []].append((index, true, upright ? to.box.midY : to.box.midX))
      let level = way.to == .left || way.to == .right
      shared["\(edge.to) \(way.to)", default: []].append((index, false, level ? from.box.midY : from.box.midX))
    }
    var offsets = Array(repeating: (out: CGFloat(0), into: CGFloat(0)), count: edges.count)
    for ends in shared.values where ends.count > 1 {
      let first = ends[0]
      guard let way = ways[first.edge] else { continue }
      let side = first.out ? way.from : way.to
      let id = first.out ? edges[first.edge].from : edges[first.edge].to
      guard let node = byId[id], node.node.shape != .decision else { continue }
      let length = side == .left || side == .right ? node.box.height : node.box.width
      let step = min(Self.spread, length * 0.7 / CGFloat(ends.count - 1))
      let sorted = ends.sorted { ($0.toward, $0.edge) < ($1.toward, $1.edge) }
      for (position, end) in sorted.enumerated() {
        let offset = (CGFloat(position) - CGFloat(ends.count - 1) / 2) * step
        if end.out { offsets[end.edge].out = offset } else { offsets[end.edge].into = offset }
      }
    }

    var loops: [String: Int] = [:]
    var drawn: [DiagramDrawing.Edge] = edges.enumerated().compactMap { index, edge in
      guard let from = byId[edge.from], let to = byId[edge.to] else { return nil }
      guard let way = ways[index] else {
        let n = loops[edge.from, default: 0]
        loops[edge.from] = n + 1
        return DiagramDrawing.Edge(edge: edge, points: loop(from, n), curved: false)
      }
      let offset = offsets[index]
      let start = port(from, way.from, offset.out)
      let end = port(to, way.to, offset.into)
      switch edge.route {
      case .line:
        if crossings([start, end], from, to) == 0 {
          return DiagramDrawing.Edge(edge: edge, points: [start, end], curved: false)
        }
      case .curve:
        let pull = max(30, hypot(end.x - start.x, end.y - start.y) * 0.4)
        let points = [start, step(start, way.from, pull), step(end, way.to, pull), end]
        if crossings(Self.sampled(points), from, to) == 0 {
          return DiagramDrawing.Edge(edge: edge, points: points, curved: true)
        }
      case .elbow: break
      }
      let candidates = elbows(from, way.from, offset.out, to, way.to, offset.into)
      return DiagramDrawing.Edge(edge: edge, points: best(candidates, from, to)?.points ?? [start, end], curved: false)
    }

    var taken: [CGRect] = []
    for index in drawn.indices where !drawn[index].edge.text.isEmpty {
      let line = drawn[index].curved ? Self.sampled(drawn[index].points) : drawn[index].points
      let label = place(drawn[index].edge.text, on: line, clearOf: taken)
      drawn[index].label = label
      taken.append(label)
    }
    return drawn
  }

  // MARK: Ways

  private func step(_ point: CGPoint, _ side: Diagram.Side, _ by: CGFloat) -> CGPoint {
    switch side {
    case .top: CGPoint(x: point.x, y: point.y - by)
    case .bottom: CGPoint(x: point.x, y: point.y + by)
    case .left: CGPoint(x: point.x - by, y: point.y)
    case .right: CGPoint(x: point.x + by, y: point.y)
    }
  }

  /// The point `offset` along a side from its middle; a decision is left and reached at its corners.
  private func port(_ node: DiagramDrawing.Node, _ side: Diagram.Side, _ offset: CGFloat) -> CGPoint {
    let box = node.box
    let upright = side == .left || side == .right
    let half = (upright ? box.height : box.width) / 2
    var off = node.node.shape == .decision ? 0 : max(-half * 0.8, min(half * 0.8, offset))
    var inset: CGFloat = 0
    if node.node.shape == .startEnd && upright {
      let r = min(box.height, box.width) / 2
      off = max(-r, min(r, off))
      inset = r - (r * r - off * off).squareRoot()
    }
    let middle = CGPoint(x: box.midX + (upright ? 0 : off), y: box.midY + (upright ? off : 0))
    return step(middle, side, (upright ? box.width : box.height) / 2 - inset)
  }

  private struct Candidate {
    var way: Way
    var points: [CGPoint]
    /// Its cost before the nodes it runs through are counted.
    var cost: CGFloat
  }

  private func elbows(
    _ from: DiagramDrawing.Node, _ out: Diagram.Side, _ outAt: CGFloat, _ to: DiagramDrawing.Node,
    _ into: Diagram.Side, _ intoAt: CGFloat, extra: CGFloat = 0
  ) -> [Candidate] {
    let start = port(from, out, outAt)
    let end = port(to, into, intoAt)
    let a = step(start, out, Self.stub)
    let b = step(end, into, Self.stub)
    let both = from.box.union(to.box)
    var middles: [[CGPoint]] = [[CGPoint(x: b.x, y: a.y)], [CGPoint(x: a.x, y: b.y)]]
    for x in [(a.x + b.x) / 2, both.minX - Self.stub - 8, both.maxX + Self.stub + 8] {
      middles.append([CGPoint(x: x, y: a.y), CGPoint(x: x, y: b.y)])
    }
    for y in [(a.y + b.y) / 2, both.minY - Self.stub - 8, both.maxY + Self.stub + 8] {
      middles.append([CGPoint(x: a.x, y: y), CGPoint(x: b.x, y: y)])
    }
    return middles.map { middle in
      let points = Self.tidy([start, a] + middle + [b, end])
      var cost = extra + CGFloat(points.count - 2) * Self.bend
      for (p, q) in zip(points, points.dropFirst()) { cost += abs(p.x - q.x) + abs(p.y - q.y) }
      // The first line leaves the way its side faces, and the last one arrives from outside.
      if points.count > 1,
        !faces(points[0], points[1], out) || !faces(points[points.count - 1], points[points.count - 2], into)
      {
        cost += Self.blocked * 2
      }
      return Candidate(way: Way(from: out, to: into), points: points, cost: cost)
    }
  }

  /// The cheapest once the nodes in the way are counted: the shortest are looked at first, until
  /// the rest are longer than the best one costs.
  private func best(_ candidates: [Candidate], _ from: DiagramDrawing.Node, _ to: DiagramDrawing.Node) -> Candidate? {
    var best: Candidate?
    for var candidate in candidates.sorted(by: { $0.cost < $1.cost }) {
      if let best, candidate.cost >= best.cost { break }
      candidate.cost += CGFloat(crossings(candidate.points, from, to)) * Self.blocked
      if best == nil || candidate.cost < best!.cost { best = candidate }
    }
    return best
  }

  private func faces(_ point: CGPoint, _ next: CGPoint, _ side: Diagram.Side) -> Bool {
    switch side {
    case .top: next.y < point.y
    case .bottom: next.y > point.y
    case .left: next.x < point.x
    case .right: next.x > point.x
    }
  }

  /// How many times a way runs through a node, its own ends included once it has left them.
  private func crossings(_ points: [CGPoint], _ from: DiagramDrawing.Node, _ to: DiagramDrawing.Node) -> Int {
    var count = 0
    var reach = CGRect.null
    for point in points { reach = reach.union(CGRect(origin: point, size: .zero)) }
    reach = reach.insetBy(dx: -8, dy: -8)
    let near = nodes.filter { $0.box.intersects(reach) }
    for (p, q) in zip(points, points.dropFirst()) {
      let run = CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y))
      for node in near {
        let end = node.id == from.id || node.id == to.id
        // A little inside its own ends, so leaving them is no crossing.
        let box = node.box.insetBy(dx: end ? 2 : -4, dy: end ? 2 : -4)
        if run.maxX > box.minX, run.minX < box.maxX, run.maxY > box.minY, run.minY < box.maxY,
          Self.cuts(p, q, box)
        {
          count += 1
        }
      }
    }
    return count
  }

  /// Whether a line meets the inside of a box, by the part of it left inside each pair of sides.
  private static func cuts(_ a: CGPoint, _ b: CGPoint, _ box: CGRect) -> Bool {
    var from: CGFloat = 0
    var to: CGFloat = 1
    for (p, d, low, high) in [(a.x, b.x - a.x, box.minX, box.maxX), (a.y, b.y - a.y, box.minY, box.maxY)] {
      if d == 0 {
        if p <= low || p >= high { return false }
        continue
      }
      let t0 = (low - p) / d
      let t1 = (high - p) / d
      from = max(from, min(t0, t1))
      to = min(to, max(t0, t1))
    }
    return from < to
  }

  /// Without points that repeat or lie on the way between their neighbours.
  private static func tidy(_ points: [CGPoint]) -> [CGPoint] {
    var out: [CGPoint] = []
    for point in points {
      if let last = out.last, abs(last.x - point.x) < 0.01, abs(last.y - point.y) < 0.01 { continue }
      if out.count > 1 {
        let last = out[out.count - 1]
        let before = out[out.count - 2]
        let upright = abs(before.x - last.x) < 0.01 && abs(last.x - point.x) < 0.01
        let level = abs(before.y - last.y) < 0.01 && abs(last.y - point.y) < 0.01
        if (upright && (last.y - before.y) * (point.y - last.y) > 0)
          || (level && (last.x - before.x) * (point.x - last.x) > 0)
        {
          out[out.count - 1] = point
          continue
        }
      }
      out.append(point)
    }
    return out
  }

  private func loop(_ node: DiagramDrawing.Node, _ n: Int) -> [CGPoint] {
    let start = port(node, .right, 0)
    let end = port(node, .top, 0)
    let x = node.box.maxX + Self.stub + CGFloat(n) * 10
    let y = node.box.minY - Self.stub - CGFloat(n) * 10
    return [start, CGPoint(x: x, y: start.y), CGPoint(x: x, y: y), CGPoint(x: end.x, y: y), end]
  }

  /// A curve as short straight lines, to test and to label it.
  static func sampled(_ p: [CGPoint]) -> [CGPoint] {
    (0...16).map { i in
      let t = CGFloat(i) / 16
      let u = 1 - t
      let weights = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t]
      return zip(p, weights).reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.0.x * $1.1, y: $0.y + $1.0.y * $1.1) }
    }
  }

  // MARK: Words

  /// Where an edge's words stand: on its longest clear stretch, off nodes and other words.
  private func place(_ text: String, on points: [CGPoint], clearOf taken: [CGRect]) -> CGRect {
    let width = min(180, DiagramDrawing.textWidth(text, size: 12).rounded(.up)) + 12
    let height: CGFloat = 20
    var best = (box: CGRect(x: points[0].x, y: points[0].y, width: width, height: height), cost: CGFloat.infinity)
    for (a, b) in zip(points, points.dropFirst()) {
      let length = hypot(a.x - b.x, a.y - b.y)
      let short = max(0, (abs(a.x - b.x) >= abs(a.y - b.y) ? width + 16 : height + 12) - length)
      for t: CGFloat in [0.5, 0.3, 0.7, 0.15, 0.85] {
        let box = CGRect(
          x: a.x + (b.x - a.x) * t - width / 2, y: a.y + (b.y - a.y) * t - height / 2, width: width, height: height)
        var cost = abs(t - 0.5) * 40 - min(length, 200) * 0.3 + short * 1.5
        if nodes.contains(where: { $0.box.intersects(box) }) { cost += 500 }
        if taken.contains(where: { $0.intersects(box) }) { cost += 400 }
        if cost < best.cost { best = (box, cost) }
      }
    }
    return best.box
  }
}
