import Foundation
import KettuKit
import Testing

@Suite struct RoutineTimeZoneTests {
  private let shanghai = TimeZone(identifier: "Asia/Shanghai")!
  private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
  private let newYork = TimeZone(identifier: "America/New_York")!

  private func ms(_ iso: String) -> Double { ISO8601DateFormatter().date(from: iso)!.timeIntervalSince1970 * 1000 }

  private func decode(_ json: JSONValue) throws -> Schedule { try json.decode(as: Schedule.self) }

  private var zoned: [JSONValue] {
    [
      ["kind": "once", "at": "2026-11-21T10:00", "timeZone": "Asia/Shanghai"],
      ["kind": "weekly", "days": [1, 3], "time": "09:00", "timeZone": "Asia/Shanghai"],
      ["kind": "cron", "expression": "0 9 * * 1", "timeZone": "Asia/Shanghai"],
    ]
  }

  @Test func theZoneSurvivesARoundTrip() throws {
    for json in zoned {
      #expect(try JSONValue(encoding: decode(json)) == json)
    }
  }

  @Test func aScheduleWithoutAZoneIsSentBackWithoutOne() throws {
    let old: [JSONValue] = [
      ["kind": "once", "at": "2026-11-21T10:00"],
      ["kind": "weekly", "days": [1], "time": "09:00"],
      ["kind": "cron", "expression": "0 9 * * 1"],
      ["kind": "every", "minutes": 60, "from": 0],
    ]
    for json in old {
      let schedule = try decode(json)
      #expect(schedule.timeZone == nil)
      // A computer that does not say its zone gets back what it sent.
      #expect(try JSONValue(encoding: schedule.stamped(nil)) == json)
    }
  }

  @Test func savingTakesTheComputersZoneOnlyWhereNoneIsNamed() throws {
    #expect(Schedule.standard.stamped("Asia/Shanghai").timeZone == "Asia/Shanghai")
    #expect(try decode(zoned[1]).stamped("Asia/Tokyo").timeZone == "Asia/Shanghai")
    let every = Schedule.every(minutes: 60, from: 0)
    #expect(every.stamped("Asia/Shanghai") == every)
    #expect(try decode(["kind": "later"]).stamped("Asia/Shanghai") == .unknown(kind: "later"))
  }

  @Test func changingTheKindKeepsTheZone() {
    let weekly = Schedule.weekly(days: [1, 3], time: "08:30", timeZone: "America/New_York")
    for kind in ScheduleKind.allCases where kind != .every {
      #expect(weekly.converted(to: kind, host: "Asia/Shanghai").timeZone == "America/New_York")
    }
    let every = weekly.converted(to: .every, host: "Asia/Shanghai")
    #expect(every.timeZone == nil)
    let back = every.converted(to: .weekly, remembered: weekly.timeZone, host: "Asia/Shanghai")
    #expect(back.timeZone == "America/New_York")
    #expect(Schedule.standard.converted(to: .cron, host: "Asia/Shanghai").timeZone == nil)
  }

  @Test func switchingToOnceTakesTheNextHourOnTheSchedulesClock() {
    // 01:20 UTC is 09:20 in Shanghai and 06:50 in Kolkata.
    let now = Date(timeIntervalSince1970: ms("2026-12-24T01:20:00Z") / 1000)
    #expect(Schedule.standard.converted(to: .once, now: now, host: "Asia/Shanghai") == .once(at: "2026-12-24T10:00"))
    #expect(Schedule.standard.converted(to: .once, now: now, host: "Asia/Kolkata") == .once(at: "2026-12-24T07:00"))
  }

  @Test func aCopyKeepsTheZone() throws {
    let draft = RoutineDraft(schedule: try decode(zoned[1]).stamped("Asia/Tokyo"))
    #expect(try draft.json["trigger"]?["schedule"] == zoned[1])
    let change = try RoutineChange.schedule(try decode(zoned[1])).json
    #expect(change["trigger"]?["schedule"] == zoned[1])
  }

  @Test func previewsUseTheSchedulesZoneThenTheComputers() {
    let after = ms("2026-12-24T00:30:00Z")
    let plain = Schedule.weekly(days: Array(0...6), time: "09:00")
    // The computer is in Shanghai, the phone in Tokyo: 09:00 is the computer's.
    #expect(plain.zone(host: "Asia/Shanghai") == shanghai)
    #expect(plain.nextRuns(after: after, timeZone: shanghai).first?.at == ms("2026-12-24T01:00:00Z"))
    let own = plain.stamped("America/New_York")
    #expect(own.zone(host: "Asia/Shanghai") == newYork)
    #expect(own.nextRuns(after: after, timeZone: tokyo).first?.at == ms("2026-12-24T14:00:00Z"))
    // A computer that does not say: as before, this device's zone.
    #expect(plain.zone(host: nil) == .current)
  }

  @Test func aOneTimeScheduleIsCheckedOnItsOwnClock() {
    let now = ms("2026-12-24T01:00:00Z")  // 09:00 in Shanghai, 10:00 in Tokyo
    let soon = Schedule.once(at: "2026-12-24T09:30")
    #expect(soon.problem(now: now, timeZone: shanghai) == nil)
    #expect(soon.problem(now: now, timeZone: tokyo)?.reason == .past)
    #expect(soon.stamped("Asia/Shanghai").problem(now: now, timeZone: tokyo) == nil)
  }

  @Test func clockChangesFollowTheSchedulesZone() {
    // New York skips 02:00-03:00 on 2027-03-14 and repeats 01:00-02:00 on 2026-11-01.
    let gap = Schedule.weekly(days: [0], time: "02:30", timeZone: "America/New_York")
    let spring = gap.nextRuns(after: ms("2027-03-13T00:00:00Z"), count: 2, timeZone: shanghai)
    #expect(spring.map(\.at) == [ms("2027-03-14T07:00:00Z"), ms("2027-03-21T06:30:00Z")])
    #expect(spring.first?.shift == .gap)
    let twice = Schedule.once(at: "2026-11-01T01:30", timeZone: "America/New_York")
    let fall = twice.nextRuns(after: 0, timeZone: shanghai)
    #expect(fall.map(\.at) == [ms("2026-11-01T05:30:00Z")])
    #expect(fall.first?.shift == .overlap)
  }

  @Test func pickersEditTheWrittenFields() {
    // A time a clock change skips somewhere is still picked and written as it is.
    for at in ["2027-03-14T02:30", "2027-03-28T01:30", "2026-12-24T23:59"] {
      #expect(Schedule.pickerDate(once: at).map { Schedule.once(picked: $0) } == at)
    }
    #expect(Schedule.pickerDate(clock: "02:30").map { Schedule.clock(picked: $0) } == "02:30")
    #expect(
      Schedule.once(picked: Schedule.pickerDate(ms("2026-12-24T01:05:00Z"), in: shanghai)) == "2026-12-24T09:05")
  }

  @Test func theListCarriesTheComputersZone() throws {
    let new: JSONValue = ["routines": [], "problem": nil, "timeZone": "Asia/Shanghai"]
    #expect(try new.decode(as: RoutineList.self).timeZone == "Asia/Shanghai")
    let old: JSONValue = ["routines": [], "problem": nil]
    #expect(try old.decode(as: RoutineList.self).timeZone == nil)
  }
}
