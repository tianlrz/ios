import KettuKit
import SwiftUI
import Synchronization
import UIKit

/// A diagram to look at: one page under the fingers, which pan and pinch it, a button that fits it
/// to the screen, and its pages to choose among. Changing it and commenting on a node stay on the
/// computer.
struct DiagramArtifactViewer: View {
  let diagram: Diagram
  /// What lies over the canvas at the top, the safe area included.
  let top: CGFloat
  let safe: EdgeInsets

  @State private var chosen: String?
  @State private var drawn: (page: Diagram.Page, drawing: DiagramDrawing)?
  @State private var fits = 0
  @State private var barHeight: CGFloat = 0
  @Environment(\.colorScheme) private var colorScheme

  private var page: Diagram.Page? {
    diagram.pages.first { $0.id == chosen } ?? diagram.pages.first
  }

  private func name(_ page: Diagram.Page) -> String {
    if !page.name.isEmpty { return page.name }
    let number = (diagram.pages.firstIndex { $0.id == page.id } ?? 0) + 1
    return String(localized: "Page \(number)")
  }

  var body: some View {
    ZStack {
      if let page, !page.nodes.isEmpty {
        if let drawn, drawn.page.id == page.id {
          DiagramCanvas(
            drawing: drawn.drawing, pageName: name(page), dark: colorScheme == .dark, fits: fits,
            chrome: UIEdgeInsets(
              top: top, left: safe.leading + 12, bottom: safe.bottom + barHeight + 8, right: safe.trailing + 12)
          )
          .ignoresSafeArea()
        } else {
          ProgressView()
        }
      } else {
        ContentUnavailableView {
          Label("This diagram is empty", image: .flowchart)
        } description: {
          Text("Ask an agent in a session to draw one.")
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .overlay(alignment: .bottom) {
      if let page, diagram.pages.count > 1 || !page.nodes.isEmpty {
        bar(page)
          .onGeometryChange(for: CGFloat.self) {
            $0.size.height
          } action: {
            barHeight = $0
          }
      }
    }
    // A full page takes a moment to route, so it is done off the main thread.
    .task(id: page) {
      guard let page else { return }
      let drawing = await Task.detached(priority: .userInitiated) { DiagramDrawing(page) }.value
      if !Task.isCancelled { drawn = (page, drawing) }
    }
  }

  private func bar(_ page: Diagram.Page) -> some View {
    HStack(spacing: 8) {
      if diagram.pages.count > 1 {
        ScrollViewReader { scroll in
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
              ForEach(diagram.pages) { each in
                let on = each.id == page.id
                Button {
                  chosen = each.id
                } label: {
                  Text(verbatim: name(each))
                    .font(Typography.scaled(13.5, on ? .semibold : .regular, relativeTo: .footnote))
                    .foregroundStyle(on ? Palette.ink : Palette.ink2)
                    .lineLimit(1)
                    .frame(maxWidth: 200)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(on ? Palette.selected : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .id(each.id)
              }
            }
            .padding(4)
          }
          .onChange(of: page.id, initial: true) { scroll.scrollTo(page.id) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .kettuGlass(in: Capsule())
        .clipShape(Capsule())
      } else {
        Spacer(minLength: 0)
      }
      if !page.nodes.isEmpty {
        GlassButton(.fit, label: "Fit to screen") { fits += 1 }
      }
    }
    .padding(.horizontal, 12)
    .padding(.bottom, 8)
  }
}

private struct DiagramCanvas: UIViewRepresentable {
  let drawing: DiagramDrawing
  let pageName: String
  let dark: Bool
  /// Counts the taps on Fit.
  let fits: Int
  let chrome: UIEdgeInsets

  func makeUIView(context: Context) -> DiagramScrollView { DiagramScrollView() }

  func updateUIView(_ view: DiagramScrollView, context: Context) {
    view.show(drawing, name: pageName, dark: dark, chrome: chrome, fits: fits)
  }
}

/// A page of a diagram in a scroll view. Its tiles draw only what is on screen, at the zoom it is
/// seen at, off the main thread, so a full page pans and zooms as a small one does.
final class DiagramScrollView: UIScrollView, UIScrollViewDelegate {
  /// Room around the drawing, in its own points.
  private static let margin: CGFloat = 24
  private static let mostZoom: CGFloat = 4
  /// The most a small diagram is enlarged to fill the screen.
  private static let mostFit: CGFloat = 1.6

  private let content = UIView()
  private let tiles = DiagramTiles()
  private var drawing: DiagramDrawing?
  private var name = ""
  private var dark = false
  private var chrome = UIEdgeInsets.zero
  private var fits = 0
  /// Whether the user has moved it since it was last fitted.
  private var moved = false
  private var fittedSize = CGSize.zero

  init() {
    super.init(frame: .zero)
    delegate = self
    contentInsetAdjustmentBehavior = .never
    showsVerticalScrollIndicator = false
    showsHorizontalScrollIndicator = false
    alwaysBounceVertical = true
    alwaysBounceHorizontal = true
    scrollsToTop = false
    content.layer.addSublayer(tiles)
    addSubview(content)
    let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
    double.numberOfTapsRequired = 2
    addGestureRecognizer(double)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func show(_ next: DiagramDrawing, name: String, dark: Bool, chrome: UIEdgeInsets, fits: Int) {
    let changed = next != drawing
    let repaint = changed || dark != self.dark
    let refit = changed || fits != self.fits
    let animated = !changed && fits != self.fits && !UIAccessibility.isReduceMotionEnabled
    let renamed = changed || name != self.name
    let resized = chrome != self.chrome
    (drawing, self.name, self.dark, self.chrome, self.fits) = (next, name, dark, chrome, fits)
    let size = CGSize(
      width: next.bounds.width + 2 * Self.margin, height: next.bounds.height + 2 * Self.margin)
    let origin = CGPoint(x: next.bounds.minX - Self.margin, y: next.bounds.minY - Self.margin)
    if changed {
      zoomScale = 1
      content.frame = CGRect(origin: .zero, size: size)
      contentSize = size
    }
    if repaint {
      let style = DiagramStyle(dark: dark)
      backgroundColor = style.ground
      tiles.show(DiagramPainter(drawing: next, style: style), origin: origin, size: size)
    }
    if renamed { describe(next, origin: origin) }
    if refit {
      moved = false
      fit(animated: animated)
    } else if resized {
      if moved { center() } else { fit(animated: false) }
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.size != fittedSize else { return }
    if moved {
      fittedSize = bounds.size
      limitZoom()
      center()
    } else {
      fit(animated: false)
    }
  }

  private var room: CGSize {
    CGSize(
      width: max(1, bounds.width - chrome.left - chrome.right),
      height: max(1, bounds.height - chrome.top - chrome.bottom))
  }

  private var fitZoom: CGFloat {
    let size = content.bounds.size
    guard size.width > 0, size.height > 0 else { return 1 }
    return min(room.width / size.width, room.height / size.height, Self.mostFit)
  }

  private func limitZoom() {
    minimumZoomScale = min(fitZoom, 1) * 0.5
    maximumZoomScale = Self.mostZoom
  }

  private func fit(animated: Bool) {
    guard bounds.width > 0, drawing != nil else { return }
    fittedSize = bounds.size
    limitZoom()
    let apply = {
      self.zoomScale = self.fitZoom
      self.center()
      self.contentOffset = CGPoint(x: -self.contentInset.left, y: -self.contentInset.top)
    }
    if animated { UIView.animate(withDuration: 0.25, animations: apply) } else { apply() }
  }

  /// Keeps a drawing smaller than the room in the middle of it.
  private func center() {
    let shown = content.frame.size
    let across = max(0, (room.width - shown.width) / 2)
    let down = max(0, (room.height - shown.height) / 2)
    contentInset = UIEdgeInsets(
      top: chrome.top + down, left: chrome.left + across, bottom: chrome.bottom + down, right: chrome.right + across)
  }

  @objc private func doubleTapped(_ tap: UITapGestureRecognizer) {
    moved = zoomScale <= fitZoom * 1.05
    if !moved { return fit(animated: true) }
    let zoom = min(Self.mostZoom, max(1, fitZoom * 2.5))
    let at = tap.location(in: content)
    let size = CGSize(width: bounds.width / zoom, height: bounds.height / zoom)
    self.zoom(
      to: CGRect(origin: CGPoint(x: at.x - size.width / 2, y: at.y - size.height / 2), size: size),
      animated: !UIAccessibility.isReduceMotionEnabled)
  }

  func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }
  func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }
  func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { moved = true }
  func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { moved = true }

  // MARK: Accessibility

  /// The drawing is pixels, so VoiceOver is given the page's name, then each lane and node in the
  /// order the page reads, with what each leads to.
  private func describe(_ drawing: DiagramDrawing, origin: CGPoint) {
    let title = UIAccessibilityElement(accessibilityContainer: content)
    title.accessibilityLabel = name
    title.accessibilityTraits = .header
    title.accessibilityFrameInContainerSpace = CGRect(
      x: 0, y: 0, width: content.bounds.width, height: Self.margin)

    var texts: [String: String] = [:]
    for node in drawing.lanes + drawing.nodes { texts[node.id] = node.node.text }
    var leads: [String: [String]] = [:]
    for edge in drawing.edges {
      guard let text = texts[edge.edge.to] else { continue }
      leads[edge.edge.from, default: []].append(edge.edge.text.isEmpty ? text : "\(edge.edge.text): \(text)")
    }
    let across = drawing.direction.isAcross
    let ordered =
      drawing.lanes
      + drawing.nodes.sorted {
        across
          ? ($0.box.minX, $0.box.minY) < ($1.box.minX, $1.box.minY)
          : ($0.box.minY, $0.box.minX) < ($1.box.minY, $1.box.minX)
      }
    content.accessibilityElements =
      [title]
      + ordered.map { node in
        let element = DiagramElement(accessibilityContainer: content)
        element.accessibilityLabel =
          node.node.shape == .lane ? String(localized: "Lane \(node.node.text)") : node.node.text
        if let next = leads[node.id] {
          element.accessibilityValue = String(localized: "Leads to \(next.formatted(.list(type: .and)))")
        }
        element.accessibilityFrameInContainerSpace = node.box.offsetBy(dx: -origin.x, dy: -origin.y)
        element.reveal = { [weak self, content] frame in
          guard let self else { return }
          moved = true
          scrollRectToVisible(content.convert(frame, to: self), animated: false)
        }
        return element
      }
  }
}

/// A node as VoiceOver finds it, brought on screen when it is reached.
private final class DiagramElement: UIAccessibilityElement {
  var reveal: ((CGRect) -> Void)?

  override func accessibilityElementDidBecomeFocused() {
    reveal?(accessibilityFrameInContainerSpace)
  }
}

/// The tiles a page is drawn in. Core Animation draws them on threads of its own.
private nonisolated final class DiagramTiles: CATiledLayer, @unchecked Sendable {
  private let scene = Mutex<(painter: DiagramPainter, origin: CGPoint)?>(nil)

  override class func fadeDuration() -> CFTimeInterval { 0 }

  override init() {
    super.init()
    tileSize = CGSize(width: 512, height: 512)
    // From an eighth of its size to eight times it, so words stay sharp when zoomed in.
    levelsOfDetail = 7
    levelsOfDetailBias = 3
  }

  override init(layer: Any) { super.init(layer: layer) }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func show(_ painter: DiagramPainter, origin: CGPoint, size: CGSize) {
    scene.withLock { $0 = (painter, origin) }
    contentsScale = UITraitCollection.current.displayScale
    frame = CGRect(origin: .zero, size: size)
    contents = nil
    setNeedsDisplay()
  }

  override func draw(in context: CGContext) {
    guard let scene = scene.withLock({ $0 }) else { return }
    context.translateBy(x: -scene.origin.x, y: -scene.origin.y)
    scene.painter.draw(in: context, clip: context.boundingBoxOfClipPath)
  }
}
