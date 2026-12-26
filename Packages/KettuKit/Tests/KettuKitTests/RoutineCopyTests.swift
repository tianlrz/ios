import Synchronization
import Testing

@testable import KettuKit

struct RoutineCopyTests {
  private static func routine(enabled: Bool, _ extra: JSONObject = [:]) -> JSONValue {
    var object: JSONObject = [
      "id": "r-1", "name": "Triage", "prompt": "Go through new issues.", "agentId": "codex", "projectPath": .null,
      "options": [], "trigger": ["kind": "schedule", "schedule": ["kind": "every", "minutes": 60, "from": 0]],
      "scope": ["level": "read", "web": false], "timeLimitMinutes": 60, "enabled": .bool(enabled),
      "createdAt": 0, "updatedAt": 0, "checkedThrough": 0, "state": .string(enabled ? "on" : "off"),
      "nextRunAt": .null, "pause": .null, "activeRun": .null, "lastRun": .null,
      "unseen": ["failed": 0, "ended": 0], "sessions": 0,
    ]
    object.merge(extra) { _, new in new }
    return .object(object)
  }

  @Test func aCopyTakesTheSettingsTheNewRoutinePageHasNoFieldFor() throws {
    let extra: JSONObject = [
      "botId": "b-1", "readRoots": ["/notes"], "inheritBotAgent": true, "permissionMode": "accept-edits",
      "allowSubsessions": true, "reportPolicy": "on_error", "keptRunSessions": 200, "keepAllRunSessions": true,
    ]
    let original = try Self.routine(enabled: true, extra).decode(as: Routine.self)
    var draft = RoutineDraft(name: "Triage copy", prompt: original.prompt)
    let plain = try draft.json
    draft.carry(over: original)
    let json = try draft.json
    for (key, value) in extra {
      #expect(json[key] == value, "\(key)")
      #expect(plain[key] == nil, "\(key)")
    }
    #expect(plain["enabled"] == nil)
  }

  @Test func aComputerThatMakesTheCopyOffIsAskedOnce() async throws {
    let host = CopyHost(makesOff: true)
    let copy = try await HostClient(channel: host).createRoutineOff(RoutineDraft(prompt: "p"), waits: [])
    #expect(!copy.enabled)
    #expect(host.asked.withLock { $0.map(\.method) } == ["routines.create"])
    #expect(host.asked.withLock { $0.first?.params["enabled"] } == false)
  }

  @Test func aCopyMadeOnIsTurnedOffAgainUntilThatGetsThrough() async throws {
    let host = CopyHost(failures: 2)
    let copy = try await HostClient(channel: host).createRoutineOff(
      RoutineDraft(prompt: "p"), waits: [.zero, .zero])
    #expect(!copy.enabled)
    #expect(
      host.asked.withLock { $0.map(\.method) }
        == ["routines.create", "routines.update", "routines.update", "routines.update"])
  }

  @Test func aCopyThatCannotBeTurnedOffIsReportedAsOn() async throws {
    let host = CopyHost(failures: 3)
    let left = await #expect(throws: RoutineLeftOn.self) {
      _ = try await HostClient(channel: host).createRoutineOff(RoutineDraft(prompt: "p"), waits: [.zero, .zero])
    }
    #expect(left?.routine.id == "r-1")
    #expect(left?.routine.enabled == true)
  }

  /// A computer whose copy comes back off, or on with its first `failures` updates unanswered.
  private final class CopyHost: HostChannel {
    let asked = Mutex<[(method: String, params: JSONValue)]>([])
    private let makesOff: Bool
    private let failures: Int

    init(makesOff: Bool = false, failures: Int = 0) {
      self.makesOff = makesOff
      self.failures = failures
    }

    func request(_ method: String, _ params: JSONValue) async throws -> JSONValue {
      let updates = asked.withLock {
        $0.append((method, params))
        return $0.count { $0.method == "routines.update" }
      }
      if method == "routines.create" { return RoutineCopyTests.routine(enabled: !makesOff) }
      guard updates > failures else { throw HostRequestError(code: "timeout", message: "No answer") }
      return RoutineCopyTests.routine(enabled: false)
    }

    func messages() -> AsyncStream<ChannelMessage> { AsyncStream { $0.finish() } }
  }
}
