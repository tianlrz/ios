import Foundation

/// How one item of "Update all" ended.
public enum MarketUpdateOutcome: Equatable, Sendable {
  case updated
  /// Left as it was, or waiting, until the user looks at it.
  case needsReview
  case failed(String)
  /// Nothing to do, or already under way.
  case skipped
}

/// What a whole "Update all" run did, keeping failures and reviews apart from what was updated.
public struct MarketUpdateReport: Equatable, Sendable {
  public struct Failure: Equatable, Sendable {
    public var name: String
    public var reason: String
  }

  public private(set) var updated = 0
  public private(set) var needsReview: [String] = []
  public private(set) var failed: [Failure] = []

  public init() {}

  public var needsAttention: Bool { !needsReview.isEmpty || !failed.isEmpty }

  public mutating func add(_ outcome: MarketUpdateOutcome, name: String) {
    switch outcome {
    case .updated: updated += 1
    case .needsReview: needsReview.append(name)
    case .failed(let reason): failed.append(Failure(name: name, reason: reason))
    case .skipped: break
    }
  }
}

/// Whether a server's new version can be applied without the user seeing it first.
public enum McpUpdateReview {
  /// True when the new version asks for a key or setting (as the desktop's `asksFirst`), or runs
  /// something else than what is installed: another command, argument, address, environment or
  /// sign-in. A package's version moving on in an argument is not something else.
  public static func isNeeded(from installed: McpSpec, to next: McpSpec) -> Bool {
    !next.inputs.isEmpty || unversioned(installed.json) != unversioned(next.json)
  }

  private static func unversioned(_ spec: JSONValue) -> JSONValue {
    guard case .object(var object) = spec, case .array(let args)? = object["args"] else { return spec }
    object["args"] = .array(
      args.map { arg in
        guard let text = arg.stringValue else { return arg }
        // `pkg@1.2.3`, `pkg==1.2.3`, `image:1.2`; an address such as `10.0.0.1` stays as it is.
        return .string(
          text.replacingOccurrences(
            of: #"(@|==|:)v?\d+\.\d+(\.\d+)?([-+][0-9A-Za-z.]+)?$"#, with: "$1*", options: .regularExpression))
      })
    return .object(object)
  }
}
