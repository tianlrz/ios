import Foundation
import Testing

@testable import KettuKit

@Suite struct ProviderModelCodableTests {
  @Test func preservesUnmodeledAndFutureFieldsAcrossRoundTrip() throws {
    let raw: JSONObject = [
      "id": "gpt-5",
      "name": "GPT-5",
      "contextWindow": 200_000,
      "contextFilled": true,
      "maxOutputTokens": 16_384,
      "reasoning": true,
      "reasoningLevels": ["low", "high"],
      "protocols": ["chat", "responses"],
      "price": .null,
      "priceCleared": true,
      "enabled": true,
      "recommended": true,
      "source": "synced",
      "isNew": true,
      "newSince": 1_762_000_000_000,
      "missingUpstream": true,
      "missingSince": 1_762_000_100_000,
      "userModified": true,
      "onlyTicked": true,
      "edits": ["contextWindow": true],
      "reported": ["contextWindow": 128_000],
      "futureFlag": ["enabled": true],
    ]

    var model: ProviderModel = try JSONValue.object(raw).decode()
    model.enabled = false

    let encoded = try JSONValue(encoding: model)
    let object = try #require(encoded.objectValue)
    #expect(object["id"] == .string("gpt-5"))
    #expect(object["name"] == .string("GPT-5"))
    #expect(object["contextWindow"] == .int(200_000))
    #expect(object["contextFilled"] == .bool(true))
    #expect(object["maxOutputTokens"] == .int(16_384))
    #expect(object["reasoning"] == .bool(true))
    #expect(object["reasoningLevels"] == .array([.string("low"), .string("high")]))
    #expect(object["protocols"] == .array([.string("chat"), .string("responses")]))
    #expect(object["price"] == .null)
    #expect(object["priceCleared"] == .bool(true))
    #expect(object["enabled"] == .bool(false))
    #expect(object["recommended"] == .bool(true))
    #expect(object["source"] == .string("synced"))
    #expect(object["isNew"] == .bool(true))
    #expect(object["newSince"] == .int(1_762_000_000_000))
    #expect(object["missingUpstream"] == .bool(true))
    #expect(object["missingSince"] == .int(1_762_000_100_000))
    #expect(object["userModified"] == .bool(true))
    #expect(object["onlyTicked"] == .bool(true))
    #expect(object["edits"] == .object(["contextWindow": .bool(true)]))
    #expect(object["reported"] == .object(["contextWindow": .int(128_000)]))
    #expect(object["futureFlag"] == .object(["enabled": .bool(true)]))
  }

  @Test func omitsAbsentOptionalsAndKeepsExplicitNullsAndDefaults() throws {
    let raw: JSONObject = [
      "id": "minimal-model"
    ]

    let model: ProviderModel = try JSONValue.object(raw).decode()
    #expect(model.enabled == true)
    #expect(model.source == .custom)
    #expect(model.rest.isEmpty)

    let encoded = try JSONValue(encoding: model)
    let object = try #require(encoded.objectValue)
    #expect(object["id"] == .string("minimal-model"))
    #expect(object["contextWindow"] == .null)
    #expect(object["price"] == .null)
    #expect(object["enabled"] == .bool(true))
    #expect(object["source"] == .string("custom"))
    #expect(object["name"] == nil)
    #expect(object["maxOutputTokens"] == nil)
    #expect(object["reasoning"] == nil)
    #expect(object["reasoningLevels"] == nil)
    #expect(object["protocols"] == nil)
    #expect(object["recommended"] == nil)
    #expect(object["missingUpstream"] == nil)
    #expect(object["userModified"] == nil)
    #expect(object["contextFilled"] == nil)
    #expect(object["isNew"] == nil)
  }

  @Test func clearingContextFilledDoesNotDropOtherRestFields() throws {
    let raw: JSONObject = [
      "id": "claude-sonnet-4",
      "contextWindow": 200_000,
      "contextFilled": true,
      "isNew": true,
      "newSince": 1_762_000_000_000,
      "price": .null,
      "enabled": true,
      "source": "synced",
    ]

    var model: ProviderModel = try JSONValue.object(raw).decode()
    model.contextWindow = 256_000
    model.rest.removeValue(forKey: "contextFilled")
    model.userModified = true

    let encoded = try JSONValue(encoding: model)
    let object = try #require(encoded.objectValue)
    #expect(object["contextWindow"] == .int(256_000))
    #expect(object["contextFilled"] == nil)
    #expect(object["userModified"] == .bool(true))
    #expect(object["isNew"] == .bool(true))
    #expect(object["newSince"] == .int(1_762_000_000_000))
  }
}
