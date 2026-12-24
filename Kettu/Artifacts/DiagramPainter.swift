import KettuKit
import SwiftUI
import UIKit

// A diagram's page drawn with Core Graphics, in the desktop's diagram colors: by the viewer's
// tiles, off the main thread, and by a card's thumbnail.

/// The colors of one appearance, resolved so that any thread can draw with them.
nonisolated struct DiagramStyle: Sendable {
  var ground: UIColor
  var text: UIColor
  var muted: UIColor
  /// A node without a color.
  var fill: UIColor
  var line: UIColor
  var edge: UIColor
  var lane: UIColor
  var laneLine: UIColor
  var colors: [Diagram.Color: (fill: UIColor, line: UIColor)]

  @MainActor init(dark: Bool) {
    let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
    func theme(_ color: Color) -> UIColor { UIColor(color).resolvedColor(with: traits) }
    func pick(_ light: UInt32, _ night: UInt32) -> UIColor { UIColor(hex: dark ? night : light) }
    ground = theme(Palette.paper)
    text = theme(Palette.ink)
    muted = theme(Palette.ink2)
    fill = pick(0xFFFFFF, 0x202026)
    line = pick(0xD5DAE3, 0x34363F)
    edge = pick(0x9CA5B4, 0x626977)
    lane = pick(0xF7F8FA, 0x1A1B20)
    laneLine = pick(0xE0E1E4, 0x343539)
    colors = [
      .gray: (pick(0xF1F2F4, 0x2B2C30), pick(0xA4A8B0, 0x6C6F77)),
      .blue: (pick(0xE8EFFB, 0x1D2A40), pick(0x7FA5E6, 0x4F78BD)),
      .green: (pick(0xE6F2EB, 0x1B3126), pick(0x74B494, 0x458A67)),
      .amber: (pick(0xFAF1DD, 0x352B17), pick(0xD3A94C, 0x957431)),
      .red: (pick(0xF9E9E6, 0x3A2320), pick(0xD98C80, 0xA85D52)),
      .violet: (pick(0xF0EBFA, 0x2B2440), pick(0xA78FDD, 0x7A62B5)),
    ]
  }
}

/// Draws a page in its own coordinates into the current context, leaving out what lies outside
/// `clip`.
nonisolated struct DiagramPainter {
  let drawing: DiagramDrawing
  let style: DiagramStyle

  private static let fontSize: CGFloat = 13
  private static let lineHeight: CGFloat = 18

  func draw(in context: CGContext, clip: CGRect) {
    UIGraphicsPushContext(context)
    defer { UIGraphicsPopContext() }
    // A stroke reaches a little past its box.
    let clip = clip.insetBy(dx: -12, dy: -12)
    for lane in drawing.lanes where lane.box.intersects(clip) { draw(lane: lane) }
    for edge in drawing.edges where Self.reach(edge.points).intersects(clip) { draw(edge: edge, in: context) }
    for node in drawing.nodes where node.box.intersects(clip) { draw(node: node) }
    for edge in drawing.edges {
      guard let label = edge.label, label.intersects(clip) else { continue }
      style.ground.setFill()
      UIBezierPath(roundedRect: label, cornerRadius: 5).fill()
      write(edge.edge.text, in: label.insetBy(dx: 4, dy: 0), size: 12, color: style.muted, lines: 1)
    }
  }

  private static func reach(_ points: [CGPoint]) -> CGRect {
    points.reduce(CGRect.null) { $0.union(CGRect(x: $1.x - 8, y: $1.y - 8, width: 16, height: 16)) }
  }

  // MARK: Lanes

  private func draw(lane: DiagramDrawing.Node) {
    let paint = lane.node.color.flatMap { style.colors[$0] }
    let strip = drawing.strip(of: lane)
    for (box, fill) in [(lane.box, style.lane), (strip, paint?.fill ?? style.lane)] {
      let path = UIBezierPath(roundedRect: box, cornerRadius: 10)
      fill.setFill()
      path.fill()
      (paint?.line ?? style.laneLine).setStroke()
      path.lineWidth = 1
      path.stroke()
    }
    let name = lane.node.text
    let across = drawing.direction.isAcross
    guard across, let context = UIGraphicsGetCurrentContext() else {
      write(name, in: strip.insetBy(dx: 8, dy: 0), size: Self.fontSize, weight: .semibold, color: style.text, lines: 1)
      return
    }
    if name.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) {
      // Wide characters read down the strip one over the other.
      var letters = name.filter { !$0.isWhitespace }.map(String.init)
      let room = max(1, Int((strip.height - 16) / 16))
      if letters.count > room { letters = Array(letters.prefix(room - 1)) + ["\u{22EE}"] }
      var y = strip.midY - CGFloat(letters.count) * 8
      for letter in letters {
        write(
          letter, in: CGRect(x: strip.minX, y: y - 1, width: strip.width, height: 18), size: Self.fontSize,
          weight: .semibold, color: style.text, lines: 1)
        y += 16
      }
    } else {
      context.saveGState()
      context.translateBy(x: strip.midX, y: strip.midY)
      context.rotate(by: -.pi / 2)
      let room = max(0, strip.height - 16)
      write(
        name, in: CGRect(x: -room / 2, y: -Self.lineHeight / 2, width: room, height: Self.lineHeight),
        size: Self.fontSize, weight: .semibold, color: style.text, lines: 1)
      context.restoreGState()
    }
  }

  // MARK: Edges

  private func draw(edge: DiagramDrawing.Edge, in context: CGContext) {
    let points = edge.points
    guard points.count > 1 else { return }
    let color = edge.edge.color.flatMap { style.colors[$0]?.line } ?? style.edge
    let path = UIBezierPath()
    path.move(to: points[0])
    if edge.curved, points.count == 4 {
      path.addCurve(to: points[3], controlPoint1: points[1], controlPoint2: points[2])
    } else {
      // The corners are rounded.
      let cg = CGMutablePath()
      cg.move(to: points[0])
      let radius: CGFloat = edge.edge.route == .curve ? 28 : 8
      for i in 1..<(points.count - 1) {
        let (before, corner, after) = (points[i - 1], points[i], points[i + 1])
        let room = min(hypot(corner.x - before.x, corner.y - before.y), hypot(after.x - corner.x, after.y - corner.y))
        cg.addArc(tangent1End: corner, tangent2End: after, radius: min(radius, room / 2))
      }
      cg.addLine(to: points[points.count - 1])
      path.cgPath = cg
    }
    path.lineWidth = 1.5
    if edge.edge.dashed { path.setLineDash([5, 4], count: 2, phase: 0) }
    color.setStroke()
    path.stroke()
    color.setFill()
    if edge.edge.arrow != .none { head(at: points[points.count - 1], from: points[points.count - 2]) }
    if edge.edge.arrow == .both { head(at: points[0], from: points[1]) }
  }

  private func head(at tip: CGPoint, from: CGPoint) {
    let length = max(0.001, hypot(tip.x - from.x, tip.y - from.y))
    let (ux, uy) = ((tip.x - from.x) / length, (tip.y - from.y) / length)
    let back = CGPoint(x: tip.x - ux * 9, y: tip.y - uy * 9)
    let path = UIBezierPath()
    path.move(to: tip)
    path.addLine(to: CGPoint(x: back.x - uy * 4.5, y: back.y + ux * 4.5))
    path.addLine(to: CGPoint(x: back.x + uy * 4.5, y: back.y - ux * 4.5))
    path.close()
    path.fill()
  }

  // MARK: Nodes

  private func draw(node placed: DiagramDrawing.Node) {
    let node = placed.node
    let box = placed.box
    let paint = node.color.flatMap { style.colors[$0] }
    let line = paint?.line ?? style.line
    let (outline, detail) = Self.outline(node.shape, box)
    if let outline {
      (paint?.fill ?? style.fill).setFill()
      outline.fill()
      line.setStroke()
      outline.lineWidth = 1.25
      outline.stroke()
    }
    if let detail {
      line.setStroke()
      detail.lineWidth = 1.25
      detail.stroke()
    }
    let room: CGRect =
      switch node.shape {
      case .decision: box.insetBy(dx: box.width * 0.2, dy: box.height * 0.24)
      case .data: box.insetBy(dx: 12, dy: 14).offsetBy(dx: 0, dy: 4.5)
      case .startEnd: box.insetBy(dx: 16, dy: 4)
      case .text: box
      case .note, .step, .lane: box.insetBy(dx: 12, dy: 7)
      }
    let ink = node.shape == .text ? paint?.line ?? style.muted : style.text
    write(
      node.text, in: room, size: Self.fontSize, color: ink,
      lines: max(1, Int((room.height + 2) / Self.lineHeight)),
      alignment: node.shape == .note || node.shape == .text ? .natural : .center)
  }

  private static func outline(_ shape: Diagram.Shape, _ box: CGRect) -> (UIBezierPath?, UIBezierPath?) {
    switch shape {
    case .text:
      return (nil, nil)
    case .startEnd:
      return (UIBezierPath(roundedRect: box, cornerRadius: box.height / 2), nil)
    case .decision:
      let path = UIBezierPath()
      path.move(to: CGPoint(x: box.midX, y: box.minY))
      path.addLine(to: CGPoint(x: box.maxX, y: box.midY))
      path.addLine(to: CGPoint(x: box.midX, y: box.maxY))
      path.addLine(to: CGPoint(x: box.minX, y: box.midY))
      path.close()
      return (path, nil)
    case .data:
      // A drum: its sides, the lower half of the ellipse below, and the whole one on top.
      let rim = min(9, box.height / 4)
      let k: CGFloat = 0.5523
      let half = box.width / 2
      func arc(_ path: UIBezierPath, y: CGFloat, from: CGFloat, to: CGFloat, bulge: CGFloat) {
        path.addCurve(
          to: CGPoint(x: box.midX, y: y + bulge), controlPoint1: CGPoint(x: from, y: y + bulge * k),
          controlPoint2: CGPoint(x: box.midX + (from - box.midX) * k, y: y + bulge))
        path.addCurve(
          to: CGPoint(x: to, y: y), controlPoint1: CGPoint(x: box.midX + (to - box.midX) * k, y: y + bulge),
          controlPoint2: CGPoint(x: to, y: y + bulge * k))
      }
      let (top, bottom) = (box.minY + rim, box.maxY - rim)
      let path = UIBezierPath()
      path.move(to: CGPoint(x: box.midX - half, y: top))
      arc(path, y: top, from: box.minX, to: box.maxX, bulge: -rim)
      path.addLine(to: CGPoint(x: box.maxX, y: bottom))
      arc(path, y: bottom, from: box.maxX, to: box.minX, bulge: rim)
      path.close()
      let front = UIBezierPath()
      front.move(to: CGPoint(x: box.minX, y: top))
      arc(front, y: top, from: box.minX, to: box.maxX, bulge: rim)
      return (path, front)
    case .note:
      let fold = min(14, box.width / 3, box.height / 3)
      let path = UIBezierPath()
      path.move(to: box.origin)
      path.addLine(to: CGPoint(x: box.maxX - fold, y: box.minY))
      path.addLine(to: CGPoint(x: box.maxX, y: box.minY + fold))
      path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
      path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
      path.close()
      let corner = UIBezierPath()
      corner.move(to: CGPoint(x: box.maxX - fold, y: box.minY))
      corner.addLine(to: CGPoint(x: box.maxX - fold, y: box.minY + fold))
      corner.addLine(to: CGPoint(x: box.maxX, y: box.minY + fold))
      return (path, corner)
    case .step, .lane:
      return (UIBezierPath(roundedRect: box, cornerRadius: 8), nil)
    }
  }

  // MARK: Words

  /// Writes `text` in the middle of `box`'s height, on at most `lines` lines, the last one cut with
  /// an ellipsis when there are more.
  private func write(
    _ text: String, in box: CGRect, size: CGFloat, weight: UIFont.Weight = .regular, color: UIColor, lines: Int,
    alignment: NSTextAlignment = .center
  ) {
    guard !text.isEmpty, box.width > 0 else { return }
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    paragraph.minimumLineHeight = Self.lineHeight
    paragraph.maximumLineHeight = Self.lineHeight
    paragraph.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
    let string = NSAttributedString(
      string: lines == 1 ? text.replacingOccurrences(of: "\n", with: " ") : text,
      attributes: [
        .font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: paragraph,
      ])
    let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
    let most = CGFloat(lines) * Self.lineHeight
    let needed = string.boundingRect(
      with: CGSize(width: box.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, context: nil
    ).height
    let height = lines == 1 ? Self.lineHeight : min(most, needed.rounded(.up))
    string.draw(
      with: CGRect(x: box.minX, y: box.midY - height / 2, width: box.width, height: height), options: options,
      context: nil)
  }
}
