import KettuKit
import SwiftUI

/// The conversation as a Markdown file, to look over and share.
struct SessionExportSheet: View {
  let model: SessionModel

  @State private var exportURL: URL?
  /// The pages before the thread's own, read for the file alone.
  @State private var earlier = ThreadExport.Earlier(cursor: nil)
  /// The thread's first entry when those pages began to be read, which they go before.
  @State private var anchor: String?
  /// Where the first of them ended, to say how far the reading is.
  @State private var total = 0
  @State private var reading = true
  @State private var stopped = false
  @State private var attempt = 0

  private struct Read: Hashable {
    var attempt: Int
    var live: Bool
    var stopped: Bool
  }

  /// A thread read again from its computer may no longer hold where the earlier pages end.
  private var overtaken: Bool {
    anchor.map { anchor in !model.entries.contains { $0.id == anchor } } ?? false
  }

  private var entries: [ThreadEntry] {
    ThreadExport.joined(earlier.entries, model.entries)
  }

  /// What the file says it leaves out; nil when it holds the whole conversation.
  private var missing: String? {
    if anchor != nil, earlier.cursor != nil {
      String(localized: "Earlier messages are not included.")
    } else if model.cachedAt != nil, anchor == nil {
      String(localized: "This is a saved copy; earlier messages may be missing.")
    } else {
      nil
    }
  }

  private var title: String {
    sessionTitle(summary: model.summary, session: model.session) ?? String(localized: "Conversation")
  }

  private var filename: String {
    let cleaned =
      title
      .replacingOccurrences(of: "/", with: "-")
      .replacingOccurrences(of: ":", with: "-")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let stem = cleaned.isEmpty ? "conversation" : String(cleaned.prefix(64))
    return "\(stem).md"
  }

  /// The preview draws the file's start alone: a long conversation is too much text to lay out.
  private static let previewLength = 6000

  var body: some View {
    let entries = entries
    let markdown = Self.buildMarkdown(model: model, title: title, entries: entries, note: reading ? nil : missing)
    let size = ByteCountFormatter.string(fromByteCount: Int64(markdown.utf8.count), countStyle: .file)
    VStack(alignment: .leading, spacing: 0) {
      DrawerHead(title: Text("Export conversation"))

      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 11) {
          Image(icon: .doc)
            .font(Typography.icon(19))
            .foregroundStyle(Palette.ink2)
            .frame(width: 36, height: 36)
            .background(Palette.subtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

          VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: filename)
              .font(Typography.scaled(14.5, .semibold, relativeTo: .callout))
              .foregroundStyle(Palette.ink)
              .lineLimit(1)
              .truncationMode(.middle)
            (reading
              ? Text("Reading earlier messages…")
              : Text("\(ThreadExport.messageCount(entries)) messages · \(size)"))
              .font(Typography.scaled(12.5, relativeTo: .caption))
              .foregroundStyle(Palette.ink3)
          }
          Spacer(minLength: 0)
        }
        .padding(12)

        Rectangle().fill(Palette.line).frame(height: 0.5)

        ScrollView {
          Text(verbatim: markdown.count > Self.previewLength ? "\(markdown.prefix(Self.previewLength))…" : markdown)
            .font(Typography.mono(12, relativeTo: .caption))
            .foregroundStyle(Palette.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .textSelection(.enabled)
        }
        .frame(maxHeight: 280)
      }
      .hairlineCard()
      .padding(.horizontal, 16)

      if reading {
        HStack(spacing: 12) {
          ProgressView(value: total > 0 ? Double(total - (earlier.cursor ?? 0)) / Double(total) : 0)
          Button("Cancel") {
            stopped = true
            reading = false
          }
          .buttonStyle(.secondary(.small))
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
      } else if let missing {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Text(verbatim: missing)
            .font(Typography.scaled(13, relativeTo: .footnote))
            .foregroundStyle(Palette.danger)
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          if model.cachedAt == nil {
            Button("Retry") {
              stopped = false
              reading = true
              attempt += 1
            }
            .buttonStyle(.secondary(.small))
          }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
      }

      Text("Tool output and thinking stay out.")
        .font(Typography.scaled(13, relativeTo: .footnote))
        .foregroundStyle(Palette.ink3)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 20)
        .padding(.top, 12)

      Group {
        if let exportURL, !reading {
          ShareLink(item: exportURL) {
            Label {
              Text("Share…")
            } icon: {
              Image(icon: .share)
            }
            .frame(maxWidth: .infinity)
          }
          .buttonStyle(.primary(.large, fill: true))
        } else {
          ShareLink(item: markdown) {
            Label {
              Text("Share…")
            } icon: {
              Image(icon: .share)
            }
            .frame(maxWidth: .infinity)
          }
          .buttonStyle(.primary(.large, fill: true))
          .disabled(reading)
        }
      }
      .padding(.horizontal, 16)
      .padding(.top, 16)
      .padding(.bottom, 12)
    }
    .drawerHeight(.fit)
    .task(id: Read(attempt: attempt, live: model.cachedAt == nil && model.thread != nil, stopped: stopped)) {
      await readEarlier()
    }
    .onChange(of: overtaken) { _, overtaken in
      guard overtaken else { return }
      anchor = nil
      reading = !stopped
      attempt += 1
    }
    .onChange(of: reading ? nil : markdown, initial: true) { _, markdown in
      exportURL = markdown.flatMap(writeTempMarkdownFile)
    }
  }

  private func readEarlier() async {
    guard !stopped else { return }
    // A saved copy can't say what came before it.
    guard model.cachedAt == nil, model.thread != nil else {
      reading = false
      return
    }
    reading = true
    if anchor == nil {
      earlier = ThreadExport.Earlier(cursor: model.older)
      total = model.older ?? 0
      anchor = model.entries.first?.id
    }
    let client = model.host.client
    let id = model.id
    let read = await ThreadExport.read(earlier) { before in
      try await client.page(id, before: before)
    } reached: {
      earlier = $0
    }
    guard !Task.isCancelled else { return }
    earlier = read
    reading = false
  }

  private func writeTempMarkdownFile(_ markdown: String) -> URL? {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kettu-export", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let fileURL = dir.appendingPathComponent(filename)
    do {
      try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
      return fileURL
    } catch {
      return nil
    }
  }

  /// The facts about the session, then what was said in it.
  @MainActor
  static func buildMarkdown(model: SessionModel, title: String, entries: [ThreadEntry], note: String?) -> String {
    let agentName = model.agentName
    var facts = ["Agent: \(agentName)"]
    if let session = model.session,
      let title = model.host.modelTitle(model.config, provider: model.effectiveProvider, agentId: session.agentId)
    {
      facts.append("Model: \(title.words)")
    }
    if let projectPath = model.projectPath, model.summary?.scratch != true {
      facts.append("Project: \(model.host.projectName(projectPath))")
    }
    if let createdAt = model.session?.createdAt ?? model.summary?.createdAt {
      let started = Date(timeIntervalSince1970: createdAt / 1000).formatted(date: .abbreviated, time: .shortened)
      facts.append("Started: \(started)")
    }
    facts.append("Exported: \(Date.now.formatted(date: .abbreviated, time: .shortened))")
    return ThreadExport.markdown(title: title, facts: facts, agent: agentName, entries: entries, note: note)
  }
}
