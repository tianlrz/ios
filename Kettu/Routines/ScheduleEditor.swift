import KettuKit
import SwiftUI

/// A schedule as one card's content (`.sched`): its kind as a segmented control, the fields that
/// kind needs, and the runs it would make. A change that is not valid is said under the card by
/// `ScheduleNote`, not saved.
struct ScheduleEditor: View {
  @Binding var schedule: Schedule
  /// The zone of the computer the routine runs on, when it says.
  let hostZone: String?
  /// The schedule's zone from before it became an Every schedule, which has none.
  @State private var civilZone: String?
  @State private var cronText = ""
  @FocusState private var cronFocused: Bool

  static let everyChoices = [5, 10, 15, 30, 60, 120, 180, 240, 360, 480, 720]

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Segmented(selection: kindBinding, options: ScheduleKind.allCases) { Text(Self.name($0)) }
        .accessibilityLabel("Kind")
      fields
      TimelineView(.periodic(from: .now, by: 60)) { context in
        let now = context.date.timeIntervalSince1970 * 1000
        let zone = schedule.zone(host: hostZone)
        let runs =
          schedule.problem(now: now, timeZone: zone) == nil
          ? schedule.nextRuns(after: now, count: 3, timeZone: zone) : []
        if runs.isEmpty {
          Color.clear.frame(height: 12)
        } else {
          NextRunsRow(
            title: isOnce ? Text("Runs once") : Text("Next three runs"), icon: .calendar,
            runs: runs.map(\.at), now: context.date
          )
          .padding(.horizontal, 2)
          .overlay(alignment: .top) { SchedHairline() }
        }
      }
    }
    .onChange(of: schedule.timeZone, initial: true) { _, zone in
      if let zone { civilZone = zone }
    }
  }

  private static func name(_ kind: ScheduleKind) -> LocalizedStringKey {
    switch kind {
    case .once: "Once"
    case .daily: "Daily"
    case .weekly: "Weekly"
    case .every: "Every…"
    case .cron: "Cron"
    }
  }

  private var isOnce: Bool {
    if case .once = schedule { true } else { false }
  }

  @ViewBuilder private var fields: some View {
    switch schedule {
    case .once(let at, let zone):
      SchedRow(icon: .calendar, title: Text("Date and time")) {
        let now = Schedule.pickerDate(Date.now.timeIntervalSince1970 * 1000, in: schedule.zone(host: hostZone))
        DatePicker(
          "Date and time",
          selection: Binding(
            get: { Schedule.pickerDate(once: at) ?? now },
            set: { schedule = .once(at: Schedule.once(picked: $0), timeZone: zone) }),
          in: now...
        )
        .labelsHidden()
        .wallClock()
      }
      .padding(.top, 4)
    case .every(let minutes, let from):
      SchedRow(icon: .repeat, title: Text("Every")) {
        PopButton {
          Self.choices(minutes).map { choice in
            .row(RoutineFormat.minutes(choice), on: choice == minutes) {
              schedule = .every(minutes: choice, from: from)
            }
          }
        } label: {
          MenuValue(text: Text(RoutineFormat.minutes(minutes)))
            .font(Typography.scaled(15, relativeTo: .subheadline))
        }
      }
      .padding(.top, 4)
      SchedRow(icon: .clock, title: Text("Counted from")) {
        DatePicker(
          "Counted from",
          selection: Binding(
            get: { RoutineFormat.date(from) },
            set: { schedule = .every(minutes: minutes, from: ($0.timeIntervalSince1970 * 1000).rounded()) }),
          displayedComponents: .hourAndMinute
        )
        .labelsHidden()
      }
      .overlay(alignment: .top) { SchedHairline() }
    case .weekly(let days, let time, let zone):
      if !isDaily {
        weekdays(days, time, zone).padding(.top, 12)
      }
      SchedRow(icon: .clock, title: Text("Time")) {
        DatePicker(
          "Time",
          selection: Binding(
            get: { Schedule.pickerDate(clock: time) ?? .now },
            set: { schedule = .weekly(days: days, time: Schedule.clock(picked: $0), timeZone: zone) }),
          displayedComponents: .hourAndMinute
        )
        .labelsHidden()
        .wallClock()
      }
      .padding(.top, 4)
    case .cron:
      VStack(alignment: .leading, spacing: 6) {
        TextField("0 9 * * 1-5", text: $cronText)
          .font(Typography.mono(15, relativeTo: .body))
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .focused($cronFocused)
          .submitLabel(.done)
          .onSubmit { setCron(cronText) }
          .padding(.horizontal, 11)
          .frame(minHeight: 40)
          .background(Palette.subtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          .accessibilityLabel("Cron expression")
        Text("minute hour day month weekday · * any · a-b range · a,b list · */n every n")
          .font(Typography.scaled(12.5, relativeTo: .caption))
          .foregroundStyle(Palette.ink3)
          .padding(.horizontal, 2)
      }
      .padding(.top, 12)
      .padding(.bottom, 2)
      .onAppear { if case .cron(let expression, _) = schedule { cronText = expression } }
      .onChange(of: cronText) { _, next in setCron(next) }
      .onChange(of: cronFocused) { if !cronFocused { setCron(cronText) } }
    case .unknown:
      Text("This schedule's kind is newer than the app.")
        .font(Typography.scaled(14, relativeTo: .subheadline))
        .foregroundStyle(Palette.ink3)
        .padding(.vertical, 12)
    }
  }

  private func setCron(_ expression: String) {
    schedule = .cron(expression: expression, timeZone: schedule.timeZone)
  }

  private var isDaily: Bool {
    if case .weekly(let days, _, _) = schedule { Set(days).count == 7 } else { false }
  }

  private var kindBinding: Binding<ScheduleKind> {
    Binding(
      get: {
        switch schedule {
        case .once: .once
        case .every: .every
        case .weekly: isDaily ? .daily : .weekly
        case .cron, .unknown: .cron
        }
      },
      set: { schedule = schedule.converted(to: $0, remembered: civilZone, host: hostZone) })
  }

  /// The routine's own length too, when it is not one of the usual ones.
  private static func choices(_ current: Int) -> [Int] {
    everyChoices.contains(current) ? everyChoices : (everyChoices + [current]).sorted()
  }

  /// A key per weekday (`.wday`), in the locale's order: tinted with a blue ring when chosen.
  private func weekdays(_ days: [Int], _ time: String, _ zone: String?) -> some View {
    let calendar = Calendar.current
    let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 }
    return HStack(spacing: 0) {
      ForEach(Array(order.enumerated()), id: \.element) { index, day in
        if index > 0 { Spacer(minLength: 4) }
        let on = days.contains(day)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button {
          var next = Set(days)
          if on { next.remove(day) } else { next.insert(day) }
          schedule = .weekly(days: next.sorted(), time: time, timeZone: zone)
          UISelectionFeedbackGenerator().selectionChanged()
        } label: {
          Text(calendar.shortStandaloneWeekdaySymbols[day])
            .font(Typography.scaled(14, .medium, relativeTo: .subheadline))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(on ? Palette.primaryInk : Palette.ink3)
            .frame(width: 42, height: 38)
            .background(on ? Palette.controlTint : Palette.subtle, in: shape)
            .overlay { if on { shape.strokeBorder(Palette.control, lineWidth: 1.5) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(calendar.standaloneWeekdaySymbols[day]))
        .accessibilityAddTraits(on ? .isSelected : [])
      }
    }
  }
}

extension View {
  /// A picker that edits a wall clock: see `Schedule.pickerDate`.
  fileprivate func wallClock() -> some View {
    var calendar = Calendar.current
    calendar.timeZone = .gmt
    return environment(\.calendar, calendar).environment(\.timeZone, .gmt)
  }
}

/// A row inside the schedule's card (`.sched .frow`): an icon, a title and its control at the end.
private struct SchedRow<Control: View>: View {
  let icon: ImageResource
  let title: Text
  @ViewBuilder var control: Control

  var body: some View {
    HStack(spacing: 12) {
      Image(icon: icon)
        .font(Typography.icon(19))
        .foregroundStyle(Palette.iconInk)
        .frame(width: Typography.iconSpace(20), height: Typography.iconSpace(20))
        .padding(.horizontal, 1)
      title.font(Typography.scaled(16, relativeTo: .callout)).foregroundStyle(Palette.ink).lineLimit(1)
      Spacer(minLength: 8)
      control
    }
    .frame(minHeight: 50)
    .padding(.horizontal, 2)
  }
}

/// The hairline between the rows of the schedule's card, across its width.
private struct SchedHairline: View {
  var body: some View {
    Rectangle().fill(Palette.line).frame(height: 0.5).padding(.horizontal, 2)
  }
}

/// The runs a schedule makes next (`.nruns`): its icon and title, and the runs at the right, one
/// a line.
struct NextRunsRow: View {
  let title: Text
  let icon: ImageResource
  let runs: [Double]
  let now: Date

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(icon: icon)
        .font(Typography.icon(19))
        .foregroundStyle(Palette.iconInk)
        .frame(width: Typography.iconSpace(20), height: Typography.iconSpace(20))
        .padding(.horizontal, 1)
        .padding(.top, 1)
      title
        .font(Typography.scaled(16, relativeTo: .callout))
        .foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
      VStack(alignment: .trailing, spacing: 6) {
        ForEach(runs, id: \.self) { at in
          Text(verbatim: RoutineFormat.preview(at, now: now))
        }
      }
      .font(Typography.scaled(15, relativeTo: .subheadline))
      .foregroundStyle(Palette.ink2)
      .monospacedDigit()
      .lineLimit(1)
      .fixedSize()
    }
    .padding(.top, 11)
    .padding(.bottom, 12)
    .accessibilityElement(children: .combine)
  }
}

/// Under a schedule's card: whose clock it runs by, or what is wrong with it.
struct ScheduleNote: View {
  let schedule: Schedule
  /// The host the routine runs on, whose time zone the sentence names.
  var hostName: String?
  /// That host's zone, when it says.
  var hostZone: String?
  /// What follows the time zone, such as what happens to a run missed while the computer sleeps.
  var more: String?

  var body: some View {
    TimelineView(.periodic(from: .now, by: 60)) { context in
      let zone = schedule.zone(host: hostZone)
      // Whether the schedule's clock is not this device's, so the sentence has to tell them apart.
      // Half a year on too, for zones whose clocks only agree until one of them changes.
      let elsewhere = [0, 182].contains { days in
        let at = context.date.addingTimeInterval(Double(days) * 86_400)
        return zone.secondsFromGMT(for: at) != TimeZone.current.secondsFromGMT(for: at)
      }
      if let problem = schedule.problem(now: context.date.timeIntervalSince1970 * 1000, timeZone: zone) {
        Text(RoutineFormat.problem(problem)).foregroundStyle(Palette.danger)
        if elsewhere, let whose = whose(zone, elsewhere) { Text(verbatim: whose) }
      } else {
        let here = elsewhere ? String(localized: "Run times are in this device’s time.") : nil
        Text(verbatim: [whose(zone, elsewhere), here, more].compactMap(\.self).joined(separator: " "))
      }
    }
  }

  /// Whose clock the schedule's fields are read on; an Every schedule has no fields that are.
  private func whose(_ zone: TimeZone, _ elsewhere: Bool) -> String? {
    if case .every = schedule {
      if elsewhere { return nil }
    } else if let own = schedule.timeZone, own != hostZone {
      // A zone of the schedule's own, which the computer has since left.
      return String(localized: "In \(zone.localizedName(for: .generic, locale: .current) ?? own).")
    }
    return hostName.map { String(localized: "In \($0)’s time zone.") } ?? String(localized: "In local time.")
  }
}
