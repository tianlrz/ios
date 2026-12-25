import Foundation

/// A session's conversation as the Markdown file it is exported as, with the pages the thread has
/// not loaded read for the file alone.
public enum ThreadExport {
  /// The pages read before a position, in thread order.
  public struct Earlier: Sendable {
    public var entries: [ThreadEntry] = []
    /// Where reading stopped short of the start of the thread; nil once it got there.
    public var cursor: Int?

    public init(cursor: Int?) {
      self.cursor = cursor
    }
  }

  /// Reads the pages before `from.cursor` until none is older, keeping what it has when one cannot
  /// be read or the task is cancelled. `reached` is told of each page.
  public static nonisolated(nonsending) func read(
    _ from: Earlier, page: (Int) async throws -> OlderPage, reached: (Earlier) -> Void
  ) async -> Earlier {
    var read = from
    while let before = read.cursor, !Task.isCancelled {
      guard let next = try? await page(before), !Task.isCancelled else { break }
      // A cursor that goes no further back would be read forever.
      if let older = next.older, older >= before { break }
      read.entries = joined(next.entries.map(ThreadEntry.init(json:)), read.entries)
      read.cursor = next.older
      reached(read)
    }
    return read
  }

  /// `earlier` before `later`, each entry once: the later one is the newer reading of it.
  public static func joined(_ earlier: [ThreadEntry], _ later: [ThreadEntry]) -> [ThreadEntry] {
    let known = Set(later.map(\.id))
    return earlier.filter { !known.contains($0.id) } + later
  }

  /// A message as written, then its attachments by name on a line of their own, as the desktop
  /// writes them.
  public static func body(_ text: String, attachments: [ContentRef]) -> String {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    var images = 0
    var seen: [String: Int] = [:]
    let names = attachments.map { ref in
      let name =
        switch ref {
        case .image:
          {
            images += 1
            return t("Image \(images)")
          }()
        case .audio(_, _, _, let name): name ?? t("Audio")
        case .video(_, _, _, let name): name ?? t("Video")
        case .link(let uri, let name): name.isEmpty ? uri : name
        case .attachment(let attachment): attachment.name
        case .terminal(_, let name), .page(_, let name), .device(_, let name): name
        case .plugin(let mention): mention.name
        case .unsupported(let label): label
        }
      let count = seen[name, default: 0] + 1
      seen[name] = count
      return codeSpan(count == 1 ? name : "\(name) (\(count))")
    }
    let listed = names.isEmpty ? "" : t("Attachments: \(names.joined(separator: ", "))")
    return [text, listed].filter { !$0.isEmpty }.joined(separator: "\n\n")
  }

  /// A name as inline code, whatever backticks and line breaks it holds.
  private static func codeSpan(_ text: String) -> String {
    let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
    let runs = Set(line.split { $0 != "`" }.map(\.count))
    var ticks = 1
    while runs.contains(ticks) { ticks += 1 }
    let fence = String(repeating: "`", count: ticks)
    let pad = line.hasPrefix("`") || line.hasSuffix("`") ? " " : ""
    return fence + pad + line + pad + fence
  }

  /// How many messages the file holds: the user's and the agent's.
  public static func messageCount(_ entries: [ThreadEntry]) -> Int {
    entries.count { message($0, agent: "") != nil }
  }

  /// The file: the title, the facts about the session, `note` where something is left out, then
  /// the conversation. Thinking blocks, tool output and Kettu's records stay out.
  public static func markdown(
    title: String, facts: [String], agent: String, entries: [ThreadEntry], note: String? = nil
  ) -> String {
    var lines = ["# \(title)", ""] + facts.map { "- \($0)" } + ["", "---"]
    if let note { lines += ["", "> \(note)"] }
    for entry in entries {
      if let message = message(entry, agent: agent) {
        lines += ["", "## \(message.heading)", "", message.body]
        continue
      }
      switch entry {
      case .tool(let tool):
        let title = tool.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { continue }
        lines += ["", "> Tool: `\(title)`"]
      case .decision(let decision):
        if let answer = decision.answer, answer.kind == .pick,
          let option = decision.options.first(where: { $0.id == answer.optionId })
        {
          lines += ["", "> Decision: \(decision.title) — Picked \(option.label)"]
        } else {
          lines += ["", "> Decision: \(decision.title)"]
        }
      default:
        continue
      }
    }
    return lines.joined(separator: "\n")
  }

  private static func message(_ entry: ThreadEntry, agent: String) -> (heading: String, body: String)? {
    let message: (heading: String, body: String)
    switch entry {
    case .user(let user):
      if user.approval == true || user.kettu == true || user.kettuEvent?.isKettuDivider == true { return nil }
      let refs = user.content.compactMap { if case .ref(let ref) = $0 { ref } else { nil } }
      message = ("You", body(SessionMentions.visibleText(user.content.plainText), attachments: refs))
    case .agent(let reply):
      message = (agent, body(reply.markdown, attachments: reply.attachments))
    default:
      return nil
    }
    return message.body.isEmpty ? nil : message
  }
}
