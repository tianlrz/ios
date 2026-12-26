import KettuKit
import SwiftUI

// Bot v2 全部新增会话内卡片、事件行与只读工作会话底栏：
// - BotReceiptCard（轻回执）
// - BotDeliveryCard（代码交付三态）
// - BotNoticeCard（仅主人可见外部触发通知）
// - BotEventLine（暂停/恢复事件行）
// - BotTargetAccessCard / BotTargetAccessLine（就地放行项目/文件夹/整台电脑）
// - BotSshAccessCard / BotSshAccessLine（就地放行托管 SSH 服务器）
// - BotChannelReplyCard / BotChannelReplyLine（群回帖审核 + 编辑 Sheet）
// - BotWorkRequestCard（工作会话上报到主对话的权限卡）
// - BotWorkReadOnlyBar（只读工作会话底栏：Stop / Tell <Bot> / Copy as mine）

// MARK: - Several jobs handed out

struct BotReceiptCard: View {
  let entry: BotReceiptEntry
  let model: SessionModel

  @Environment(AppModel.self) private var app
  @Environment(\.splitCanDockColumns) private var splitCanDockColumns

  var body: some View {
    BotJobsCard(title: Text("Handed out \(entry.jobs.count)")) {
      ForEach(Array(entry.jobs.enumerated()), id: \.element.requestId) { index, job in
        if index > 0 { Rectangle().fill(Palette.lineSubtle).frame(height: 1) }
        Button {
          open(job)
        } label: {
          BotJobRow(
            host: model.host, requestId: job.requestId, title: job.title.isEmpty ? job.projectName : job.title,
            agentId: job.agentId, place: place(job), written: job.status)
        }
        .buttonStyle(.plain)
      }
    }
  }

  private func place(_ job: BotReceiptJob) -> String {
    let folder =
      job.workspace == true
      ? String(localized: "\(model.host.bot(entry.botId)?.name ?? String(localized: "Bot"))’s workspace")
      : job.projectName
    return [folder, job.targetHostName].filter { !$0.isEmpty }.joined(separator: " · ")
  }

  private func open(_ job: BotReceiptJob) {
    let live = model.host.botRequests.first { $0.id == job.requestId }
    let hostId = live?.targetHostId ?? job.targetHostId
    if let session = live?.sessionId ?? job.sessionId,
      let host = hostId.flatMap({ app.host($0) }) ?? (hostId == nil ? model.host : nil)
    {
      app.open(SessionRef(hostId: host.id, sessionId: session), regular: splitCanDockColumns)
    } else {
      app.open(.botPanel(BotPanelRoute(hostId: model.host.id, botId: entry.botId, tab: .tasks)))
    }
  }
}

// MARK: - 2. 代码交付三态卡（bot_delivery）

struct BotDeliveryCard: View {
  let entry: BotDeliveryEntry
  let model: SessionModel

  @Environment(AppModel.self) private var app
  @Environment(\.splitCanDockColumns) private var splitCanDockColumns
  @State private var answer = BotDeliveryAnswer()

  private var liveDelivery: BotDelivery {
    model.host.botRequests.first { $0.id == entry.requestId }?.delivery ?? entry.delivery
  }

  /// The computer it was worked on; nil when this device has not paired it.
  private var targetHost: HostModel? {
    entry.targetHostId.flatMap { app.host($0) } ?? (entry.targetHostId == nil ? model.host : nil)
  }

  var body: some View {
    let delivery = liveDelivery
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Image(icon: .pr)
          .font(Typography.icon(15, .medium))
          .foregroundStyle(delivery.waits ? Palette.att : Palette.primaryInk)
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: entry.title.isEmpty ? entry.projectName : entry.title)
            .font(Typography.scaled(14.5, .semibold, relativeTo: .callout))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
          Text(verbatim: entry.projectName)
            .font(Typography.scaled(12, relativeTo: .caption))
            .foregroundStyle(Palette.ink3)
        }
        Spacer(minLength: 4)
        if let sid = entry.sessionId {
          Button("Session") {
            if let targetHost {
              app.open(SessionRef(hostId: targetHost.id, sessionId: sid), regular: splitCanDockColumns)
            }
          }
          .font(Typography.scaled(12, .semibold, relativeTo: .caption))
          .foregroundStyle(Palette.primaryInk)
          .buttonStyle(.plain)
        }
      }

      BotDeliveryDetailBlock(
        delivery: delivery,
        branch: entry.branch,
        busy: answer.busy,
        disabled: !model.host.state.isConnected,
        onAction: { action in
          answer.send(
            action,
            on: .init(
              requestId: entry.requestId, sessionId: entry.sessionId, branch: entry.branch,
              summary: delivery.summary.isEmpty ? entry.title : delivery.summary),
            host: model.host, target: targetHost)
        }
      )
    }
    .padding(13)
    .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .strokeBorder(delivery.waits ? Palette.attRing : Palette.line, lineWidth: 0.7)
    }
    .deliveryAnswer(answer, delivery: delivery)
  }
}

// MARK: - 3. 仅主人可见外部通知卡（bot_notice）

struct BotNoticeCard: View {
  let entry: BotNoticeEntry
  let model: SessionModel

  @Environment(AppModel.self) private var app
  @Environment(\.splitCanDockColumns) private var splitCanDockColumns

  var body: some View {
    let live = model.host.botRequests.first { $0.id == entry.requestId }
    let status = live?.status ?? entry.job.status
    let badge = BotV2Labels.requestStatusLabel(status)
    let display = BotNoticeDisplay.resolve(
      entry: entry,
      routineFallbackLabel: String(localized: "Routine")
    )

    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        BotSourceBadge(
          kind: entry.sourceKind,
          label: display.badgeLabel,
          compact: true,
          maxWidth: display.senderLabel == nil ? 180 : 120
        )
        .layoutPriority(1)
        if let sender = display.senderLabel {
          Text(verbatim: sender)
            .font(Typography.scaled(12.5, .medium, relativeTo: .caption))
            .foregroundStyle(Palette.ink2)
            .lineLimit(1)
            .truncationMode(.tail)
        }
        Spacer(minLength: 4)
        Text("Visible only to you")
          .font(Typography.scaled(11, relativeTo: .caption2))
          .foregroundStyle(Palette.ink3)
          .lineLimit(1)
          .truncationMode(.tail)
          .layoutPriority(2)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      if let asked = display.asked {
        Text(verbatim: asked)
          .font(Typography.scaled(13.5, relativeTo: .footnote))
          .foregroundStyle(Palette.ink)
          .lineLimit(3)
          .truncationMode(.tail)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
      }

      Button {
        let sid = live?.sessionId ?? entry.job.sessionId
        if let sid {
          let targetHost =
            (live?.targetHostId ?? entry.job.targetHostId).flatMap { app.host($0) }
            ?? ((live?.targetHostId ?? entry.job.targetHostId) == nil ? model.host : nil)
          if let targetHost {
            app.open(SessionRef(hostId: targetHost.id, sessionId: sid), regular: splitCanDockColumns)
          }
        }
      } label: {
        HStack(spacing: 8) {
          if status == .running {
            DotMatrix(phase: .chase, size: 11, tint: Palette.online)
          } else {
            Image(icon: .taskDaily).font(Typography.icon(13)).foregroundStyle(Palette.ink2)
          }
          Text(verbatim: display.jobTitle)
            .font(Typography.scaled(13, .medium, relativeTo: .footnote))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
          Text(verbatim: badge.text)
            .font(Typography.scaled(10.5, .semibold, relativeTo: .caption2))
            .foregroundStyle(badge.ink)
            .lineLimit(1)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(badge.tint, in: Capsule())
            .fixedSize(horizontal: true, vertical: true)
            .layoutPriority(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.subtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
      }
      .buttonStyle(.plain)
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Palette.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Palette.line, lineWidth: 0.5)
    }
  }
}

// MARK: - 4. 暂停/恢复事件行（bot_event）

struct BotEventLine: View {
  let entry: BotEventEntry
  let clock: HostClock

  var body: some View {
    AnsweredRequestLine(
      .quiet(entry.event == .paused ? .pause : .play),
      entry.event == .paused
        ? String(localized: "\(entry.botName) was paused") : String(localized: "\(entry.botName) was resumed"),
      subject: entry.at > 0 ? BotV2Labels.relativeTime(clock.local(entry.at)) : nil)
  }
}

// MARK: - 5. 就地放行项目/文件夹/整台电脑卡片（bot_target_access）

/// What a Bot asks for in its chat: what it is and where, its reason beside a bar, and the answers
/// when no dock under the thread gives them.
private struct BotAskCard<Answers: View>: View {
  let icon: ImageResource
  let title: Text
  let place: Text
  let reason: String
  var danger = false
  @ViewBuilder let answers: Answers
  @Environment(\.answersInDock) private var answersInDock

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 10) {
        BotRowTile(raised: true) { Image(icon: icon).font(Typography.icon(17)) }
        VStack(alignment: .leading, spacing: 2) {
          title.font(Typography.scaled(16, .semibold, relativeTo: .callout)).foregroundStyle(Palette.ink)
          place.font(Typography.scaled(14, relativeTo: .footnote)).foregroundStyle(Palette.ink3)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      if !reason.isEmpty {
        Text(BotDisplay.inline(reason))
          .font(Typography.scaled(14.5, relativeTo: .subheadline))
          .foregroundStyle(Palette.ink2)
          .lineSpacing(3)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.leading, 12)
          .overlay(alignment: .leading) { Rectangle().fill(Palette.line).frame(width: 2) }
      }
      if !answersInDock {
        VStack(spacing: 6) { answers }.frame(maxWidth: .infinity)
      }
    }
    .padding(14)
    .background(Palette.card, in: shape)
    .overlay { shape.strokeBorder(danger ? Palette.danger.opacity(0.4) : Palette.attRing, lineWidth: 1) }
  }
}

struct BotTargetAccessCard: View {
  let entry: BotTargetAccessEntry
  let model: SessionModel

  @State private var chosenLevel: BotGrantLevel
  @State private var busy = false
  @State private var failure: String?

  init(entry: BotTargetAccessEntry, model: SessionModel) {
    self.entry = entry
    self.model = model
    _chosenLevel = State(initialValue: entry.requestedLevel)
  }

  private var targetLabel: String {
    if let name = entry.requestedProjectName, !name.isEmpty { return name }
    if let path = entry.requestedProjectPath, !path.isEmpty { return SessionLocationInfo.lastPathComponent(path) }
    return entry.hostName
  }

  private var reads: Bool { chosenLevel == .read }

  private var title: Text {
    if entry.registerProjectOnly { return Text("Add \(targetLabel) as a project?") }
    return entry.requestedLevel == .read
      ? Text("Let \(entry.botName) read \(targetLabel)?") : Text("Let \(entry.botName) change \(targetLabel)?")
  }

  private var place: Text {
    guard let path = entry.requestedProjectPath, !path.isEmpty else {
      return Text("\(entry.hostName) · every project on it")
    }
    return Text(verbatim: "\(entry.hostName) · \(BotDisplay.compactPath(path))")
  }

  var body: some View {
    BotAskCard(
      icon: entry.registerProjectOnly ? .folderAdd : entry.requestedProjectPath == nil ? .computer : .folder,
      title: title, place: place, reason: entry.reason
    ) {
      // A lower level than the one asked for can be given, never a higher one.
      let levels = entry.registerProjectOnly ? [] : BotGrantLevel.upTo(entry.requestedLevel)
      if levels.count > 1 {
        PopButton {
          levels.map { level in
            .row(BotV2Labels.grantLevelTitle(level), on: chosenLevel == level) { chosenLevel = level }
          }
        } label: {
          HStack(spacing: 5) {
            Text(verbatim: BotV2Labels.grantLevelTitle(chosenLevel))
            Image(icon: .chevronDown).font(Typography.icon(11))
          }
          .font(Typography.scaled(14, relativeTo: .footnote))
          .foregroundStyle(Palette.ink2)
          .frame(minHeight: 32)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      HStack(spacing: 8) {
        Button("Deny", image: .close) { answer(.decline) }.buttonStyle(BotAnswerStyle(role: .decline, large: true))
        if entry.registerProjectOnly {
          Button("Add", image: .check) { answer(.allowPermanent, registerProject: true) }
            .buttonStyle(BotAnswerStyle(role: .main, large: true))
        } else {
          Button("Allow once", image: .check) { answer(.allowOnce) }
            .buttonStyle(BotAnswerStyle(role: .main, large: true))
        }
      }
      if !entry.registerProjectOnly {
        Button {
          answer(.allowPermanent)
        } label: {
          Label {
            reads
              ? Text("Always let \(VisibleText.marked(entry.botName)) read \(VisibleText.marked(targetLabel))")
              : Text("Always let \(VisibleText.marked(entry.botName)) change \(VisibleText.marked(targetLabel))")
          } icon: {
            Image(icon: .checkDouble)
          }
        }
        .buttonStyle(.ghost(.small))
      }
      if entry.canPromoteLocalFolderToProject {
        Button("Add as a project and always allow", image: .folderAdd) {
          answer(.allowPermanent, registerProject: true)
        }
        .buttonStyle(.ghost(.small))
      }
    }
    .disabled(busy || !model.host.state.isConnected)
    .failureAlert($failure)
  }

  private func answer(_ decision: BotTargetAccessDecision, registerProject: Bool? = nil) {
    busy = true
    let mode: BotHostProjectMode? = entry.requestedProjectPath == nil ? .allProjects : .selectedProjects
    let paths: [String]? = entry.requestedProjectPath.map { [$0] }
    Task {
      defer { busy = false }
      do {
        try await model.host.answerBotTargetAccess(
          model.id, entryId: entry.id, decision: decision,
          projectMode: decision == .decline ? nil : mode,
          projectPaths: decision == .decline ? nil : paths,
          level: decision == .decline ? nil : chosenLevel,
          registerProject: decision == .allowPermanent ? registerProject : nil
        )
      } catch {
        failure = model.host.words(for: error)
      }
    }
  }
}

struct BotTargetAccessLine: View {
  let entry: BotTargetAccessEntry

  var body: some View {
    let place =
      entry.requestedProjectName ?? entry.requestedProjectPath.map(SessionLocationInfo.lastPathComponent)
      ?? entry.hostName
    let name = entry.botName.isEmpty ? String(localized: "the Bot") : entry.botName
    switch entry.outcome {
    case .allowed(let permanent, _, _, let level, _):
      let reads = (level ?? entry.requestedLevel) == .read
      AnsweredRequestLine(
        .ok,
        permanent
          ? (reads
            ? String(localized: "You always let \(name) read \(place)")
            : String(localized: "You always let \(name) change \(place)"))
          : (reads
            ? String(localized: "You let \(name) read \(place)")
            : String(localized: "You let \(name) change \(place)")))
    case .declined: AnsweredRequestLine(.no, String(localized: "You kept \(name) out of \(place)"))
    case .expired:
      AnsweredRequestLine(.quiet(.clock), String(localized: "Nobody answered in time"), subject: place)
    case .ended, nil: AnsweredRequestLine(.quiet(.shield), String(localized: "No longer asked"), subject: place)
    }
  }
}

// MARK: - 6. 就地放行托管 SSH 卡片（bot_ssh_access）

struct BotSshAccessCard: View {
  let entry: BotSshAccessEntry
  let model: SessionModel

  @State private var chosenLevel: BotSshGrantLevel
  @State private var busy = false
  @State private var failure: String?

  init(entry: BotSshAccessEntry, model: SessionModel) {
    self.entry = entry
    self.model = model
    _chosenLevel = State(initialValue: entry.level)
  }

  var body: some View {
    let server = entry.alias.isEmpty ? entry.endpoint : entry.alias
    BotAskCard(
      icon: .server, title: Text("Let it use SSH on \(server)?"),
      place: entry.production ? Text("\(entry.endpoint) · production") : Text(verbatim: entry.endpoint),
      reason: entry.reason, danger: entry.production
    ) {
      if entry.level == .exec && entry.current == .none {
        Segmented(selection: $chosenLevel, options: [.read, .exec]) { Text(verbatim: BotV2Labels.sshLevelTitle($0)) }
      }
      HStack(spacing: 8) {
        Button("Deny", image: .close) { answer(.decline) }.buttonStyle(BotAnswerStyle(role: .decline, large: true))
        Button("Allow once", image: .check) { answer(.allowOnce) }
          .buttonStyle(BotAnswerStyle(role: .main, large: true))
      }
      Button("Always allow SSH to \(VisibleText.marked(server))", image: .checkDouble) { answer(.allowPermanent) }
        .buttonStyle(.ghost(.small))
    }
    .disabled(busy || !model.host.state.isConnected)
    .failureAlert($failure)
  }

  private func answer(_ decision: BotSshAccessDecision) {
    busy = true
    Task {
      defer { busy = false }
      do {
        try await model.host.client.answerBotSshAccess(
          model.id, entryId: entry.id, decision: decision,
          level: decision == .decline ? nil : chosenLevel
        )
      } catch {
        failure = model.host.words(for: error)
      }
    }
  }
}

struct BotSshAccessLine: View {
  let entry: BotSshAccessEntry

  var body: some View {
    let server = entry.alias.isEmpty ? entry.endpoint : entry.alias
    switch entry.outcome {
    case .allowed(let permanent, let level):
      AnsweredRequestLine(
        .ok,
        permanent
          ? String(localized: "SSH to \(server) is allowed from now on")
          : String(localized: "You let it use SSH on \(server) once"),
        subject: BotV2Labels.sshLevelTitle(level))
    case .declined: AnsweredRequestLine(.no, String(localized: "You did not allow SSH to \(server)"))
    case .expired:
      AnsweredRequestLine(.quiet(.clock), String(localized: "Nobody answered in time"), subject: server)
    case .ended, nil: AnsweredRequestLine(.quiet(.server), String(localized: "No longer asked"), subject: server)
    }
  }
}

// MARK: - 7. 群聊回帖审核卡片（bot_channel_reply）

struct BotChannelReplyCard: View {
  let entry: BotChannelReplyEntry
  let model: SessionModel

  @State private var editing = false
  @State private var busy = false
  @State private var failure: String?
  @State private var discarding = false

  private var draft: ChannelReplyDraft? { model.replyDrafts[entry.replyId] }
  private var unavailable: Bool { busy || draft?.sending == true || !model.host.state.isConnected }
  /// The changed text not sent yet: the card shows it, and its Send sends it.
  private var changes: String? { draft?.changes(from: entry.body) }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 7) {
        Image(icon: .reply).font(Typography.icon(15)).foregroundStyle(Palette.att)
        Text(
          entry.chatTitle.map { String(localized: "Reply to \($0)") }
            ?? String(localized: "Reply to \(entry.channelTitle)")
        )
        .font(Typography.scaled(14, .semibold, relativeTo: .callout))
        .foregroundStyle(Palette.ink)
        .lineLimit(1)
        Spacer()
        BotMiniTag(verbatim: entry.channelTitle)
      }

      if let ask = entry.ask, !ask.text.isEmpty {
        HStack(spacing: 6) {
          Rectangle().fill(Palette.line).frame(width: 2)
          Text(verbatim: (ask.senderLabel.map { "\($0): " } ?? "") + ask.text)
            .font(Typography.scaled(12.5, relativeTo: .caption))
            .foregroundStyle(Palette.ink3)
            .lineLimit(2)
        }
      }

      Text(verbatim: changes ?? entry.body)
        .font(Typography.scaled(14, relativeTo: .callout))
        .foregroundStyle(Palette.ink)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.subtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

      if let sendAs = entry.sendAs, !sendAs.isEmpty {
        Text("Will send as \(sendAs)")
          .font(Typography.scaled(11.5, relativeTo: .caption2))
          .foregroundStyle(Palette.ink3)
      }

      if let error = entry.error, !error.isEmpty {
        ReplyProblem(Text(verbatim: error))
      }

      if let draft, changes != nil {
        if draft.tooLong {
          ReplyProblem(Text("Too long to send: \(draft.length) of at most \(ChannelReplyDraft.limit) characters."))
        }
        Text("Edited, not sent yet")
          .font(Typography.scaled(11.5, relativeTo: .caption2))
          .foregroundStyle(Palette.ink3)
      }

      HStack(spacing: 8) {
        Button("Send") {
          if changes == nil {
            submit(send: true)
          } else {
            Task { _ = await sendDraft() }
          }
        }
        .buttonStyle(.secondary(.regular, fill: true))
        .disabled(unavailable || (changes != nil && draft?.canSend(connected: true) != true))

        Button("Edit") {
          if draft == nil { model.replyDrafts[entry.replyId] = ChannelReplyDraft(entry.body) }
          editing = true
        }
        .buttonStyle(.secondary(.regular, fill: true))
        .disabled(busy || (draft == nil && !model.host.state.isConnected))

        Button("Keep in Kettu") {
          // What is kept is the reply as written, so changes are let go only when asked.
          if changes == nil {
            submit(send: false)
          } else {
            discarding = true
          }
        }
        .buttonStyle(.quiet(.regular, fill: true))
        .disabled(unavailable)
      }
      .alert("Discard your changes?", isPresented: $discarding) {
        Button("Discard changes", role: .destructive) { submit(send: false) }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("Keep in Kettu keeps the reply as it was written.")
      }
    }
    .padding(13)
    .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.attRing, lineWidth: 0.8)
    }
    .drawer(isPresented: $editing) {
      BotReplyEditor(model: model, replyId: entry.replyId, text: draft?.text ?? entry.body, send: sendDraft)
    }
    .failureAlert($failure)
  }

  private func submit(send: Bool) {
    busy = true
    Task {
      defer { busy = false }
      do {
        _ = try await model.host.answerBotChannelReply(
          botId: entry.botId, replyId: entry.replyId, sendToChannel: send, text: nil)
        model.replyDrafts[entry.replyId] = nil
      } catch {
        failure = model.host.words(for: error)
      }
    }
  }

  /// Sends the changed reply, and says whether it went. When it did not, the draft stays with why;
  /// with the editor already put away, an alert says it.
  private func sendDraft() async -> Bool {
    let id = entry.replyId
    guard var draft, draft.canSend(connected: model.host.state.isConnected) else { return false }
    draft.send()
    model.replyDrafts[id] = draft
    do {
      _ = try await model.host.answerBotChannelReply(
        botId: entry.botId, replyId: id, sendToChannel: true, text: draft.text)
      model.replyDrafts[id] = nil
      return true
    } catch {
      let reason = model.host.words(for: error)
      model.replyDrafts[id]?.failed(reason)
      if !editing { failure = reason }
      return false
    }
  }
}

/// Why a reply did not go, or cannot.
private struct ReplyProblem: View {
  let text: Text
  init(_ text: Text) { self.text = text }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Image(icon: .alert).font(Typography.icon(13))
      text.fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .font(Typography.scaled(12.5, relativeTo: .caption))
    .foregroundStyle(Palette.danger)
  }
}

/// A reply changed before it goes to the group. It stays open until the computer takes the reply;
/// closing it keeps what was typed.
private struct BotReplyEditor: View {
  let model: SessionModel
  let replyId: String
  @State var text: String
  let send: () async -> Bool
  @Environment(\.putAway) private var putAway

  var body: some View {
    let draft = model.replyDrafts[replyId]
    let connected = model.host.state.isConnected
    VStack(spacing: 0) {
      DrawerBar(title: Text("Edit reply")) {
        Button("Send") {
          Task {
            if await send() { putAway() }
          }
        }
        .fontWeight(.semibold)
        .disabled(draft?.canSend(connected: connected) != true)
        .opacity(draft?.canSend(connected: connected) == true ? 1 : 0.35)
      }
      Group {
        if let draft, draft.tooLong {
          ReplyProblem(Text("Too long to send: \(draft.length) of at most \(ChannelReplyDraft.limit) characters."))
        } else if !connected {
          ReplyProblem(Text("\(model.host.displayName) is offline."))
        } else if let failure = draft?.failure {
          ReplyProblem(Text(verbatim: failure))
        }
      }
      .padding(.horizontal, 18)
      .padding(.bottom, 8)
      TextEditor(text: $text)
        .disabled(draft?.sending == true)
        .onChange(of: text) { model.replyDrafts[replyId]?.text = text }
        .font(Typography.scaled(16, relativeTo: .body))
        .scrollContentBackground(.hidden)
        .padding(10)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }
    .drawerHeight(.half(380, tall: 620))
  }
}

struct BotChannelReplyLine: View {
  let entry: BotChannelReplyEntry

  var body: some View {
    let whereName = entry.chatTitle ?? entry.channelTitle
    let text: String =
      switch entry.state {
      case .sent:
        entry.edited == true
          ? String(localized: "Edited & sent reply to \(whereName)")
          : String(localized: "Sent reply to \(whereName)")
      case .kept:
        String(localized: "Kept reply for \(whereName) in Kettu")
      case .failed:
        String(localized: "Failed to send reply to \(whereName): \(entry.error ?? "")")
      case .waiting:
        String(localized: "Waiting to send reply to \(whereName)")
      }
    HStack(spacing: 6) {
      Image(icon: entry.state == .failed ? .alert : .reply)
        .font(Typography.icon(13))
        .foregroundStyle(entry.state == .failed ? Palette.danger : Palette.ink3)
      Text(verbatim: text)
        .font(Typography.scaled(12.5, relativeTo: .caption))
        .foregroundStyle(entry.state == .failed ? Palette.danger : Palette.ink3)
      Spacer()
    }
    .padding(.vertical, 3)
  }
}

// MARK: - 8. 工作会话上报权限卡（bot_work_request）

struct BotWorkRequestCard: View {
  let entry: BotWorkRequestEntry
  let model: SessionModel

  @Environment(AppModel.self) private var app
  @Environment(\.splitCanDockColumns) private var splitCanDockColumns
  @Environment(\.answersInDock) private var answersInDock
  @State private var answered = 0
  @State private var confirming: RequestAnswer?

  private var targetHost: HostModel {
    entry.workHostId.flatMap { app.host($0) } ?? model.host
  }

  /// 来源副标题：工作会话标题 + 所在主机名。
  private var sourceSubtitle: String {
    [entry.workSessionTitle, entry.workHostName]
      .compactMap { $0 }
      .filter { !$0.isEmpty }
      .joined(separator: " · ")
  }

  /// 请求的内容：命令原文、文件或输入；电脑没有发来时明确说明，不拿标题代替。
  private var subject: AskedSubject { AskedSubject(entry.syntheticToolEntry) }

  private func openWorkSession() {
    app.open(
      SessionRef(hostId: targetHost.id, sessionId: entry.workSessionId),
      regular: splitCanDockColumns
    )
  }

  var body: some View {
    if entry.waits, let perm = entry.permission, usesNativeCompoundCard(perm) {
      let tool = entry.syntheticToolEntry
      VStack(alignment: .leading, spacing: 6) {
        escalatedSourceHeader
        if case .form(let server, let message, let fields) = perm.elicitation, ElicitationFormCard.draws(fields) {
          ElicitationFormCard(tool: tool, server: server, message: message, fields: fields, model: model)
        } else if case .url(let server, let message, let url) = perm.elicitation {
          ElicitationLinkCard(tool: tool, server: server, message: message, url: url, model: model)
        } else if perm.questions?.isEmpty == false {
          QuestionCard(tool: tool, model: model)
        } else if perm.plan != nil {
          PlanApprovalCard(tool: tool, model: model)
        }
      }
    } else if case .answered(_, _, let details) = entry.permissionResult, details?.questions?.isEmpty == false {
      // What was asked and answered stays readable in the record.
      VStack(alignment: .leading, spacing: 6) {
        escalatedSourceHeader
        AnsweredLine(tool: entry.syntheticToolEntry, thisDevice: model.host.deviceName)
      }
    } else {
      permissionSummaryCard
    }
  }

  /// 提问、计划与 MCP 表单/链接审批统一复用原生复合卡片，经由当前 Bot 对话的 `model.id` 提交。
  private func usesNativeCompoundCard(_ permission: PendingPermission) -> Bool {
    if case .form(_, _, let fields) = permission.elicitation, ElicitationFormCard.draws(fields) { return true }
    if case .url = permission.elicitation { return true }
    if permission.questions?.isEmpty == false { return true }
    if permission.plan != nil { return true }
    return false
  }

  private var escalatedSourceHeader: some View {
    HStack(spacing: 6) {
      AgentMark(entry.workAgentId, size: 14)
      Text(verbatim: sourceSubtitle.isEmpty ? entry.workSessionTitle : sourceSubtitle)
        .font(Typography.scaled(12, .medium, relativeTo: .caption))
        .foregroundStyle(Palette.ink3)
        .lineLimit(1)
      Spacer(minLength: 4)
      Button("Open", action: openWorkSession)
        .font(Typography.scaled(12, .semibold, relativeTo: .caption))
        .foregroundStyle(Palette.primaryInk)
        .buttonStyle(.plain)
    }
    .padding(.horizontal, 4)
  }

  /// 命令和文件用 Kettu 自己的话作标题，其他请求用工具名。
  private var cardTitle: Text {
    switch entry.toolKind {
    case .execute: Text("Run a command")
    case .read, .edit, .delete, .move, .fetch: PermissionWords.of(entry.syntheticToolEntry, folder: nil).title
    default: Text(verbatim: entry.toolTitle.isEmpty ? entry.workSessionTitle : entry.toolTitle)
    }
  }

  private var permissionSummaryCard: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 7) {
        Image(icon: entry.waits ? .alert : .checkCircle)
          .font(Typography.icon(15))
          .foregroundStyle(entry.waits ? Palette.att : Palette.ink3)
        VStack(alignment: .leading, spacing: 1) {
          cardTitle
            .font(Typography.scaled(14.5, .semibold, relativeTo: .callout))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
          if !sourceSubtitle.isEmpty {
            Text(verbatim: sourceSubtitle)
              .font(Typography.scaled(12, relativeTo: .caption))
              .foregroundStyle(Palette.ink3)
              .lineLimit(1)
          }
        }
        Spacer()
        Button("Open", action: openWorkSession)
          .font(Typography.scaled(12.5, .semibold, relativeTo: .caption))
          .foregroundStyle(Palette.primaryInk)
          .buttonStyle(.plain)
      }

      if let text = subject.text {
        AskCode(text: text, lines: 3, size: 12, indent: 0)
          .padding(.horizontal, 9)
          .padding(.top, 2)
          .padding(.bottom, 9)
          .background(Palette.codeBlock, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
      } else if subject.isMissing {
        AskFact(icon: .alertCircle, text: Text(verbatim: subject.missingWords))
      }

      // An answered request keeps its reason, though not its permission.
      if let reason = subject.reason ?? entry.reason, !reason.isEmpty {
        AskFact(icon: .shield, text: Text("Why it asks: \(reason)"))
      }
      AgentWords(words: subject.agentWords)

      if let perm = entry.permission, entry.permissionResult == nil {
        if !answersInDock {
          let botMcpOption = perm.options.first { $0.id == kettuAllowBotMcpOptionId }
          let standardOptions = perm.options.filter { $0.id != kettuAllowBotMcpOptionId }
          VStack(spacing: 8) {
            if !standardOptions.isEmpty {
              HStack(spacing: 8) {
                ForEach(standardOptions.prefix(3)) { option in
                  Button {
                    answer(perm, option, subject)
                  } label: {
                    Text(verbatim: workOptionLabel(option))
                  }
                  .buttonStyle(.secondary(.regular, fill: true))
                  .disabled(!model.host.state.isConnected)
                }
              }
            }
            if let botMcpOption {
              Button {
                answer(perm, botMcpOption, subject)
              } label: {
                Label("Always allow for this Bot", image: .bot)
                  .frame(maxWidth: .infinity)
              }
              .buttonStyle(.secondary(.regular, fill: true))
              .disabled(!model.host.state.isConnected)
            }
          }
        }
      } else if let res = entry.permissionResult {
        let label: String =
          switch res {
          case .answered(let optionId, let kind, let details):
            if details?.questions?.isEmpty == false {
              String(localized: "Answered")
            } else if optionId == kettuAllowBotMcpOptionId {
              String(localized: "Always allowed for this Bot")
            } else if optionId == kettuAllowSessionOptionId {
              String(localized: "Always allowed in this session")
            } else {
              kind.allows ? String(localized: "Allowed") : String(localized: "Declined")
            }
          case .cancelled: String(localized: "Cancelled")
          case .withdrawn: String(localized: "Withdrawn")
          }
        Text(verbatim: label)
          .font(Typography.scaled(12, relativeTo: .caption))
          .foregroundStyle(Palette.ink3)
      }
    }
    .padding(13)
    .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .strokeBorder(entry.waits ? Palette.attRing : Palette.line, lineWidth: 0.7)
    }
    .sensoryFeedback(.success, trigger: answered)
    .confirmsMissing($confirming)
  }

  private func answer(_ permission: PendingPermission, _ option: PendingPermission.Option, _ subject: AskedSubject) {
    let send = {
      answered += 1
      model.answerer.permission(permission.requestId, option)
    }
    guard subject.isMissing, option.kind.allows else { return send() }
    confirming = RequestAnswer(
      id: option.id, title: Text(verbatim: workOptionLabel(option)), icon: .check, role: .main, missing: subject,
      action: send)
  }

  private func workOptionLabel(_ option: PendingPermission.Option) -> String {
    if option.id == kettuAllowBotMcpOptionId { return String(localized: "Always allow for this Bot") }
    if option.id == kettuAllowSessionOptionId { return String(localized: "Always allow in this session") }
    return VisibleText.marked(option.name)
  }
}

// MARK: - 8b. Direct In-Place Bot Work Approval & Legacy Restricted Fallback

/// Resolves the live `BotWorkApprovalRoute` and fallback-capable `RequestAnswerer` for a `bot_work` session.
struct BotWorkApprovalContext {
  let route: BotWorkApprovalRoute
  let answerer: RequestAnswerer
  let workRequest: BotRequest?
  let homeHost: HostModel
  let bot: BotView?
  let botName: String

  @MainActor
  static func resolve(model: SessionModel, app: AppModel) -> BotWorkApprovalContext {
    let botRef = model.summary?.bot ?? model.host.summary(model.id)?.bot
    let homeHost = botRef?.homeHostId.flatMap { app.host($0) } ?? model.host
    let bot = botRef.flatMap { homeHost.bot($0.botId) }
    let botName = bot?.name ?? botRef?.botName ?? String(localized: "Bot")
    let workRequest = BotWorkApprovalRouting.findWorkRequest(
      in: homeHost.botRequests, workSessionId: model.id, requestId: botRef?.requestId)
    let target = bot.map { BotWorkApprovalTarget.resolve(bot: $0, request: workRequest) }
    let botMainSessionId = target?.chatSessionId ?? bot?.mainSessionId ?? bot?.defaultChat?.sessionId

    let route = BotWorkApprovalRouting.resolveRoute(
      workHostId: model.host.id,
      workSessionId: model.id,
      workRequest: workRequest,
      botHomeHostId: homeHost.id,
      botHomeHostOnline: homeHost.state.isConnected,
      botMainSessionId: botMainSessionId,
      botsLoaded: true,
      directRestrictedByHost: model.botWorkDirectRestricted
    )

    let answerer: RequestAnswerer
    if case .direct(let targetHostId, let targetSessionId, let fallbackHostId, let fallbackSessionId) = route {
      let targetHost = app.host(targetHostId) ?? model.host
      let fallbackHost = fallbackHostId.flatMap { app.host($0) }
      answerer = RequestAnswerer(
        host: targetHost,
        sessionId: targetSessionId,
        fallbackHost: fallbackHost,
        fallbackSessionId: fallbackSessionId,
        failed: { [weak model] in model?.fail($0) },
        onRestricted: { [weak model] in model?.botWorkDirectRestricted = true }
      )
    } else {
      answerer = model.answerer
    }

    return BotWorkApprovalContext(
      route: route, answerer: answerer, workRequest: workRequest,
      homeHost: homeHost, bot: bot, botName: botName)
  }
}

/// Renders pending permissions, questions, plan approvals, and MCP elicitations directly in place
/// inside `bot_work` sessions, falling back cleanly when the Bot is still handling internally or
/// when an older host rejects direct approval with `restricted`.
struct BotWorkPermissionEntryView: View {
  let tool: ToolEntry
  let model: SessionModel

  @Environment(AppModel.self) private var app

  var body: some View {
    let context = BotWorkApprovalContext.resolve(model: model, app: app)
    switch context.route {
    case .direct:
      Group {
        if case .form(let server, let message, let fields) = tool.permission?.elicitation,
          ElicitationFormCard.draws(fields)
        {
          ElicitationFormCard(tool: tool, server: server, message: message, fields: fields, model: model)
        } else if case .url(let server, let message, let url) = tool.permission?.elicitation {
          ElicitationLinkCard(tool: tool, server: server, message: message, url: url, model: model)
        } else if tool.permission?.questions?.isEmpty == false {
          QuestionCard(tool: tool, model: model)
        } else if tool.permission?.plan != nil {
          PlanApprovalCard(tool: tool, model: model)
        } else {
          PermissionCard(tool: tool, model: model)
        }
      }
      .environment(\.requestAnswerer, context.answerer)

    case .fallbackBanner:
      BotWorkReadOnlyPermissionCard(tool: tool, model: model, forceFallbackBanner: true)

    case .botHandling:
      BotWorkReadOnlyPermissionCard(tool: tool, model: model, forceFallbackBanner: false)
    }
  }
}

/// Status or fallback card shown inside `bot_work` when the Bot is still handling a request
/// internally or when an older host requires answering inside the Bot chat.
struct BotWorkReadOnlyPermissionCard: View {
  let tool: ToolEntry
  let model: SessionModel
  var forceFallbackBanner: Bool = false

  @Environment(AppModel.self) private var app

  private var botRef: BotSessionRef? {
    model.host.summary(model.id)?.bot
  }

  private var homeHost: HostModel {
    botRef?.homeHostId.flatMap { app.host($0) } ?? model.host
  }

  private var bot: BotView? {
    botRef.flatMap { homeHost.bot($0.botId) }
  }

  private var botName: String {
    bot?.name ?? botRef?.botName ?? String(localized: "Bot")
  }

  private var workRequest: BotRequest? {
    BotWorkApprovalRouting.findWorkRequest(
      in: homeHost.botRequests, workSessionId: model.id, requestId: botRef?.requestId)
  }

  private var escalated: Bool {
    forceFallbackBanner || workRequest?.status == .waitingUser || workRequest?.status == .approvalTimeout
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 8) {
        if escalated {
          Image(icon: .alert)
            .font(Typography.icon(15))
            .foregroundStyle(Palette.att)
        } else {
          DotMatrix(phase: .chase, size: 12, tint: Palette.att)
        }

        VStack(alignment: .leading, spacing: 2) {
          if forceFallbackBanner {
            Text("Answer in Bot chat")
              .font(Typography.scaled(13.5, .semibold, relativeTo: .footnote))
              .foregroundStyle(Palette.ink)
          } else if escalated {
            Text("Waiting for your approval")
              .font(Typography.scaled(13.5, .semibold, relativeTo: .footnote))
              .foregroundStyle(Palette.ink)
          } else {
            Text("Waiting for \(botName)")
              .font(Typography.scaled(13.5, .semibold, relativeTo: .footnote))
              .foregroundStyle(Palette.ink)
          }
          let asked =
            tool.permission == nil
            ? tool.title : tool.toolKind == .execute ? AskedSubject(tool).line : tool.askedLine(folder: nil)
          if !asked.isEmpty {
            Text(verbatim: asked)
              .font(Typography.scaled(12, relativeTo: .caption))
              .foregroundStyle(Palette.ink3)
              .lineLimit(2)
          }
        }
        Spacer(minLength: 0)
      }

      if escalated, let botId = botRef?.botId {
        Button {
          let targetChatId = bot.map { BotWorkApprovalTarget.resolve(bot: $0, request: workRequest).chatId } ?? "main"
          app.open(.botChat(BotChatRoute(hostId: homeHost.id, botId: botId, chatId: targetChatId)))
        } label: {
          Label(
            forceFallbackBanner
              ? String(localized: "Answer in Bot chat")
              : String(localized: "Open \(botName)"),
            image: .external
          )
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.secondary(.regular, fill: true))
      }
    }
    .padding(12)
    .background(Palette.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 15, style: .continuous)
        .strokeBorder(escalated ? Palette.attRing : Palette.line, lineWidth: 0.7)
    }
  }
}

// MARK: - 9. Bot Watch-Only Work Session Bar (Stop / Tell <Bot> / Copy as mine)

struct BotWorkReadOnlyBar: View {
  let model: SessionModel
  let session: SessionView

  @Environment(AppModel.self) private var app
  @Environment(\.splitCanDockColumns) private var splitCanDockColumns
  @State private var confirmCopy = false
  @State private var copying = false
  @State private var failure: String?

  private var botRef: BotSessionRef? {
    model.host.summary(model.id)?.bot
  }

  private var homeHost: HostModel {
    botRef?.homeHostId.flatMap { app.host($0) } ?? model.host
  }

  private var bot: BotView? {
    botRef.flatMap { homeHost.bot($0.botId) }
  }

  private var botName: String {
    bot?.name ?? botRef?.botName ?? String(localized: "Bot")
  }

  private var workRequest: BotRequest? {
    BotWorkApprovalRouting.findWorkRequest(
      in: homeHost.botRequests, workSessionId: model.id, requestId: botRef?.requestId)
  }

  private var executionLevel: BotGrantLevel? {
    BotWorkApprovalRouting.executionLevel(
      agentId: session.agentId, request: workRequest, config: model.config)
  }

  private var isRunning: Bool {
    session.status == .running || session.status == .starting || session.status == .awaitingPermission
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 8) {
        if let bot {
          BotAvatarView(
            avatar: bot.avatar, size: 22, status: bot.status, host: homeHost, botId: bot.id,
            fallbackName: bot.name, ground: Palette.card
          )
          .padding(.top, 1)
        } else {
          Image(icon: .bot).font(Typography.icon(16)).foregroundStyle(Palette.ink2)
            .padding(.top, 1)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(
            isRunning
              ? String(localized: "\(botName) is running this session · Watch-only")
              : String(localized: "\(botName) ran this session · Watch-only")
          )
          .font(Typography.scaled(13, .semibold, relativeTo: .footnote))
          .foregroundStyle(Palette.ink)
          .lineLimit(1)
          Text("You can only watch here. Guide the Bot in chat or copy this session to take over.")
            .font(Typography.scaled(11.5, relativeTo: .caption2))
            .foregroundStyle(Palette.ink3)
            .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        HStack(spacing: 6) {
          if let executionLevel {
            let isFull = executionLevel == .full
            Text(
              isRunning
                ? String(localized: "Runs at \(BotV2Labels.grantLevelShort(executionLevel))")
                : String(localized: "Ran at \(BotV2Labels.grantLevelShort(executionLevel))")
            )
            .font(Typography.scaled(10.5, .semibold, relativeTo: .caption2))
            .foregroundStyle(isFull ? Palette.dangerStrong : Palette.ink2)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(isFull ? Palette.dangerTint : Palette.subtle, in: Capsule())
            .fixedSize()
          }
          if isRunning {
            DotMatrix(phase: .chase, size: 11, tint: Palette.online)
          }
        }
        .padding(.top, 1)
      }

      HStack(spacing: 8) {
        if isRunning {
          Button {
            model.stop()
          } label: {
            Label("Stop", image: .stop)
          }
          .buttonStyle(.secondary(.regular))
          .disabled(!model.host.state.isConnected)
        }

        if let botId = botRef?.botId {
          Button {
            let quote = "Regarding \"\(session.title ?? model.id)\": "
            let chatId = resolveSourceChatId(botId: botId)
            app.open(.botChat(BotChatRoute(hostId: homeHost.id, botId: botId, chatId: chatId, draftQuote: quote)))
          } label: {
            Label("Tell \(botName)", image: .chat)
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.secondary(.regular, fill: true))
        }

        Button {
          confirmCopy = true
        } label: {
          if copying {
            DotMatrix(phase: .chase, size: 14, tint: Palette.ink2)
          } else {
            Label("Copy as mine", image: .copy)
          }
        }
        .buttonStyle(.quiet(.regular))
        .disabled(copying || !model.host.state.isConnected)
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 12)
    .kettuGlass(in: shape, fallback: .tray)
    .overlay(shape.strokeBorder(Palette.line, lineWidth: 0.5))
    .padding(.horizontal, 12)
    .padding(.bottom, 8)
    .alert("Copy as your own session?", isPresented: $confirmCopy) {
      Button("Copy as mine") { copyAsMine() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        isRunning
          ? "This stops \(botName)’s run here and copies the full conversation into a new session you control."
          : "This copies the full conversation into a new session you control in this project."
      )
    }
    .failureAlert($failure)
  }

  private func resolveSourceChatId(botId: String) -> String {
    guard let bot = homeHost.bot(botId) else { return "main" }
    if let reqId = botRef?.requestId,
      let req = homeHost.botRequests.first(where: { $0.id == reqId }),
      let sid = req.source.sessionId,
      let matched = bot.chat(forSessionId: sid), !matched.archived
    {
      return matched.id
    }
    return bot.defaultChat?.id ?? "main"
  }

  private func copyAsMine() {
    copying = true
    Task {
      defer { copying = false }
      do {
        let result = try await model.host.copyBotWorkAsMySession(model.id)
        let destHostId = result.hostId ?? model.host.id
        app.open(SessionRef(hostId: destHostId, sessionId: result.session.id), regular: splitCanDockColumns)
      } catch {
        failure = model.host.words(for: error)
      }
    }
  }
}
