import Foundation
import Testing

@testable import KettuKit

@Suite struct TerminalTypingRules {
  private let asked = ContinuousClock.now

  private func gaveUp(
    _ method: String = "terminals.input", after waited: Duration, read: Bool = false, moved: Bool = false
  ) -> Bool {
    TerminalTyping.gaveUp(method, asked: asked, now: asked + waited, read: read, moved: moved)
  }

  @Test func givesUpOnlyInputThatWaitedPastTheHold() {
    #expect(!gaveUp(after: TerminalTyping.hold))
    #expect(gaveUp(after: TerminalTyping.hold + .milliseconds(1)))
    #expect(!gaveUp("sessions.send", after: .seconds(60)))
    // The dropped connection took the answer: the host may have run it, and it isn't sent again.
    #expect(gaveUp(after: .seconds(3), read: true))
    // A move that worked brings the answer of what the host read.
    #expect(!gaveUp(after: .seconds(3), read: true, moved: true))
    #expect(gaveUp(after: .seconds(3), moved: true))
  }

  @Test func nothingFollowsInputThatMayNotHaveArrived() {
    for code in [TerminalTyping.droppedCode, "offline", "host_restarted", "host_offline", "unavailable", "timeout"] {
      #expect(TerminalTyping.lost(HostRequestError(code: code, message: "")))
    }
    #expect(TerminalTyping.lost(CancellationError()))
    #expect(!TerminalTyping.lost(HostRequestError(code: "terminal_not_allowed", message: "")))
  }

  @Test func sendsInTheOrderTypedAndDropsWhatWaitsWhole() {
    var typing = TerminalTyping()
    let starts = [typing.type("rm -rf build"), typing.type("/tmp")]
    #expect(starts == [true, false])
    let first = typing.next()
    #expect(first == "rm -rf build")
    let again = typing.type("\r")
    #expect(!again)
    typing.drop()
    let dropped = typing.next()
    #expect(dropped == nil)
    let restarts = typing.type("ls\r")
    #expect(restarts)
    let sent = [typing.next(), typing.next()]
    #expect(sent == ["ls\r", nil])
  }
}

@Suite struct TerminalTypingAcrossConnections {
  /// Types while what the device sends is lost, waits, and lets the connection drop.
  private func typeAcrossADrop(hold: Duration) async throws -> (Setup, Result<JSONValue, any Error>) {
    let setup = await Setup()
    await setup.host.speak(3)
    var timing = fastTiming
    timing.inputHold = hold
    let channel = setup.channel(timing: timing)
    let recorder = Recorder(channel.messages())
    try await recorder.until { $0.states.last == .connected }
    await setup.host.deafen(true)
    let typed = Task { try await channel.request("terminals.input", ["terminalId": "t-1", "data": "make\r"]) }
    try await waitFor { await setup.host.unheard.contains { $0["method"] == "terminals.input" } }
    try await Task.sleep(for: .milliseconds(200))
    await setup.host.deafen(false)
    await setup.host.drop()
    let result = await typed.result
    // What isn't typing still goes on over the new connection.
    #expect(try await channel.request("echo", "back") == "back")
    await channel.stop()
    return (setup, result)
  }

  @Test(.timeLimit(.minutes(1))) func typingThatWaitedTooLongIsNotSentOnTheNewConnection() async throws {
    let (setup, result) = try await typeAcrossADrop(hold: .milliseconds(100))
    #expect(throws: HostRequestError.self) { try result.get() }
    if case .failure(let error) = result {
      #expect((error as? HostRequestError)?.code == TerminalTyping.droppedCode)
    }
    #expect(await !setup.host.requests.contains { $0["method"] == "terminals.input" })
  }

  @Test(.timeLimit(.minutes(1))) func typingOverAShortDropIsSentAgain() async throws {
    let (setup, result) = try await typeAcrossADrop(hold: .seconds(30))
    #expect(throws: Never.self) { try result.get() }
    #expect(await setup.host.requests.filter { $0["method"] == "terminals.input" }.count == 1)
  }
}
