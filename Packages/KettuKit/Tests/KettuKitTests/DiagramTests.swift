import Foundation
import Testing

@testable import KettuKit

struct DiagramTests {
  private func parse(_ text: String) throws -> Diagram { try Diagram.parse(Data(text.utf8)) }

  private func page(_ nodes: String, _ edges: String = "") throws -> Diagram.Page {
    try parse(#"{"pages":[{"id":"p","name":"P","nodes":[\#(nodes)],"edges":[\#(edges)]}]}"#).pages[0]
  }

  @Test func readsAFileAsTheComputerWritesIt() throws {
    let diagram = try parse(
      """
      {"title":"Refunds","pages":[{"id":"a","name":"A refund","direction":"down","nodes":[
        {"id":"lane","shape":"lane","text":"Support","x":0,"y":0,"w":600,"h":400},
        {"id":"ask","shape":"decision","text":"In time?","lane":"lane","x":40,"y":60,"w":148,"h":84},
        {"id":"pay","shape":"start-end","text":"Pay back","color":"green","x":40,"y":220,"w":124,"h":44}],
      "edges":[{"from":"ask","to":"pay","text":"yes","route":"curve","dashed":true,"arrow":"both",
        "color":"red","fromSide":"bottom","toSide":"top"}]},
      {"id":"b","name":"Second","nodes":[],"edges":[]}]}
      """)
    #expect(diagram.title == "Refunds")
    #expect(diagram.pages.map(\.name) == ["A refund", "Second"])
    let first = diagram.pages[0]
    #expect(first.direction == .down)
    #expect(first.nodes.map(\.shape) == [.lane, .decision, .startEnd])
    #expect(first.nodes[2].color == .green)
    #expect(first.nodes[1].lane == "lane")
    #expect(
      first.edges == [
        Diagram.Edge(
          from: "ask", to: "pay", text: "yes", route: .curve, dashed: true, arrow: .both, color: .red,
          fromSide: .bottom, toSide: .top)
      ])
  }

  @Test func fallsBackForWhatItDoesNotKnowAndLeavesOutWhatItCannotDraw() throws {
    let page = try page(
      """
      {"id":"a","shape":"hexagon","color":"teal","lane":"gone","later":1},
      {"shape":"step","text":"no id"},
      {"id":"a","text":"twice"},
      "junk",
      {"id":"b","text":"evil\\u202etxt","x":1e9,"y":0,"w":-4}
      """,
      #"{"from":"a","to":"b","route":"wavy","arrow":"big"},{"from":"a","to":"nowhere"},{"to":"b"}"#)
    #expect(page.nodes.map(\.id) == ["a", "b"])
    #expect(page.nodes[0].shape == .step)
    #expect(page.nodes[0].color == nil)
    #expect(page.nodes[0].lane == nil)
    #expect(page.nodes[0].text == "")
    #expect(page.nodes[1].text == "eviltxt")
    #expect(page.nodes[1].x == Diagram.Limits.place)
    #expect(page.nodes[1].w == Diagram.Limits.minSize)
    #expect(page.edges == [Diagram.Edge(from: "a", to: "b")])
  }

  @Test func takesPagesWithMissingFields() throws {
    let diagram = try parse(#"{"pages":[{},{"id":"page-1","nodes":[{"id":"n"}]}]}"#)
    #expect(diagram.pages.map(\.id) == ["page-1", "page-1-2"])
    #expect(diagram.pages[0].name == "")
    #expect(diagram.pages[0].nodes.isEmpty)
    #expect(diagram.pages[0].direction == .right)
    #expect(try parse(#"{"pages":[]}"#).pages.isEmpty)
  }

  @Test(arguments: ["", "{", "[]", "null", #""text""#, #"{"title":"x"}"#, #"{"pages":{}}"#, #"{"pages":[1]}"#])
  func refusesADamagedFile(_ text: String) {
    #expect(throws: Diagram.Failure.damaged) { try parse(text) }
  }

  @Test func refusesWhatIsPastTheLimits() {
    func nodes(_ count: Int) -> String { (0..<count).map { #"{"id":"n\#($0)"}"# }.joined(separator: ",") }
    func pages(_ count: Int, _ each: String) -> String {
      #"{"pages":[\#((0..<count).map { _ in #"{"nodes":[\#(each)]}"# }.joined(separator: ","))]}"#
    }
    for text in [
      pages(31, ""), pages(1, nodes(301)), pages(6, nodes(251)),
      #"{"pages":[],"title":"\#(String(repeating: "a", count: 1_000_000))"}"#,
    ] {
      #expect(throws: Diagram.Failure.tooLarge) { try parse(text) }
    }
    #expect(throws: Never.self) { try parse(pages(1, nodes(300))) }
  }

  @Test func drawsPlacedNodesWhereTheyAre() throws {
    let drawing = DiagramDrawing(
      try page(
        #"{"id":"a","x":0,"y":0,"w":100,"h":40},{"id":"b","x":300,"y":0,"w":100,"h":40}"#,
        #"{"from":"a","to":"b","text":"go"}"#))
    #expect(drawing.nodes.map(\.box.origin) == [CGPoint(x: 0, y: 0), CGPoint(x: 300, y: 0)])
    #expect(drawing.edges[0].points == [CGPoint(x: 100, y: 20), CGPoint(x: 300, y: 20)])
    #expect(drawing.edges[0].label.map { drawing.bounds.contains($0) } == true)
  }

  @Test func leadsAnEdgeAroundANodeInItsWay() throws {
    let drawing = DiagramDrawing(
      try page(
        #"{"id":"a","x":0,"y":0,"w":100,"h":40},{"id":"m","x":200,"y":0,"w":100,"h":40},{"id":"b","x":400,"y":0,"w":100,"h":40}"#,
        #"{"from":"a","to":"b"}"#))
    let blocker = drawing.nodes[1].box
    let points = drawing.edges[0].points
    for (p, q) in zip(points, points.dropFirst()) {
      let run = CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x) + 0.1, height: abs(p.y - q.y) + 0.1)
      #expect(!run.intersects(blocker))
    }
  }

  @Test func placesNodesTheFileDoesNotAndKeepsThemApart() throws {
    let drawing = DiagramDrawing(
      try page(
        #"{"id":"lane","shape":"lane","text":"L"},{"id":"a","lane":"lane"},{"id":"b","lane":"lane"},{"id":"c","lane":"lane"}"#,
        #"{"from":"a","to":"b"},{"from":"a","to":"c"},{"from":"c","to":"a"},{"from":"b","to":"b"}"#))
    let boxes = drawing.nodes.map(\.box)
    for (i, box) in boxes.enumerated() {
      for other in boxes.dropFirst(i + 1) { #expect(!box.intersects(other)) }
      #expect(drawing.lanes[0].box.contains(box))
    }
    #expect(drawing.edges.count == 4)
    #expect(DiagramDrawing(try page("")).bounds == .zero)
  }

  @Test func routesAFullPageInTime() throws {
    let nodes = (0..<300).map { #"{"id":"n\#($0)","x":\#($0 % 20 * 220),"y":\#($0 / 20 * 120),"w":148,"h":52}"# }
    let edges = (0..<600).map { #"{"from":"n\#($0 % 300)","to":"n\#(($0 * 7 + 13) % 300)","text":"t"}"# }
    let page = try page(nodes.joined(separator: ","), edges.joined(separator: ","))
    let clock = ContinuousClock()
    let time = clock.measure { _ = DiagramDrawing(page) }
    print("routed a full page in \(time)")
    #expect(time < .seconds(10))
  }

  @Test func asksTheComputerForEveryTypeItCanShow() {
    #expect(ArtifactTypeName.allCases.map(\.rawValue) == ["document", "slides", "sheet", "diagram"])
    let content = ArtifactContent(
      title: "D", version: 1, html: "", files: [], type: ArtifactTypeInfo(name: "diagram", format: 1))
    #expect(!content.isUnknown)
  }
}
