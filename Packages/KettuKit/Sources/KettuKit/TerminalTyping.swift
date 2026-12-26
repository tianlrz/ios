import Foundation

/// The rules for what is typed into a terminal while the connection is away, as the desktop has
/// them (KettuAI/Kettu#10888): it waits for a moment only, and is given up whole, so no command runs
/// long after its Return, or without its beginning. A slow connection that stays up is not limited.
public struct TerminalTyping: Sendable {
  /// How long typing waits for a new connection before it is dropped.
  public static let hold: Duration = .seconds(2)

  /// The code of typing the channel gave up for having waited too long.
  public static let droppedCode = "input_dropped"

  /// Whether a new connection gives up the input request made at `asked`: one that waited past
  /// `hold`, unless the connection `moved` while it worked and the host had already read it.
  public static func gaveUp(
    _ method: String, asked: ContinuousClock.Instant, now: ContinuousClock.Instant, read: Bool, moved: Bool,
    hold: Duration = hold
  ) -> Bool {
    method == "terminals.input" && now - asked > hold && !(moved && read)
  }

  /// Whether a failed input leaves it unknown what reached the terminal, so what was typed behind
  /// it must not follow.
  public static func lost(_ error: any Error) -> Bool {
    guard let error = error as? HostRequestError else { return true }
    return [droppedCode, "offline", "host_restarted", "host_offline", "unavailable", "timeout"].contains(error.code)
  }

  /// Typed and not sent yet, in order.
  private var waiting: [String] = []
  /// One sender at a time, so keys arrive in the order they were typed.
  private var sending = false

  public init() {}

  /// Keeps what was typed. True when the caller is to start sending, with `next` until it is nil.
  public mutating func type(_ data: String) -> Bool {
    waiting.append(data)
    guard !sending else { return false }
    sending = true
    return true
  }

  /// The next to send; nil, which ends the sending, once nothing waits.
  public mutating func next() -> String? {
    guard !waiting.isEmpty else {
      sending = false
      return nil
    }
    return waiting.removeFirst()
  }

  /// Gives up all that waits, after one before it failed.
  public mutating func drop() {
    waiting = []
  }
}
