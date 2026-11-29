import CoreData
import XCTest
@testable import FreakLog

@MainActor
final class WebhookTests: XCTestCase {
  func testNoteMessagesUseTheNoteLayout() {
    let settings = WebhookManager.WebhookSettingsSnapshot(
      template: WebhookService.defaultTemplate,
      noteTemplate: WebhookService.defaultNoteTemplate,
      username: "Sam",
      isHyperlinked: false,
      substanceInfoUrl: "")
    XCTAssertEqual(WebhookService.content(forNote: "Peaking", settings: settings), "Sam: Peaking")
    let anonymous = WebhookManager.WebhookSettingsSnapshot(
      template: WebhookService.defaultTemplate,
      noteTemplate: WebhookService.defaultNoteTemplate,
      username: "",
      isHyperlinked: false,
      substanceInfoUrl: "")
    XCTAssertEqual(WebhookService.content(forNote: "Peaking", settings: anonymous), "Peaking")
  }

  func testIngestionMessagesKeepTheirLayout() {
    let data = WebhookManager.WebhookDataSnapshot(
      user: "",
      substance: "Caffeine",
      substanceDisplayName: "Caffeine",
      dose: 100,
      units: "mg",
      isEstimate: true,
      route: "oral",
      site: "",
      simpleSite: "",
      note: "")
    let settings = WebhookManager.WebhookSettingsSnapshot(
      template: WebhookService.defaultTemplate,
      noteTemplate: WebhookService.defaultNoteTemplate,
      username: "Sam",
      isHyperlinked: false,
      substanceInfoUrl: "")
    XCTAssertEqual(WebhookService.content(for: data, settings: settings), "Sam: ~100 mg Caffeine via oral")
  }

  func testSiteLabelsForJournalAndWebhookTemplates() {
    let context = PersistenceController(inMemory: true).viewContext
    let ingestion = Ingestion(context: context)
    let route = AdministrationRoute.intramuscular
    ingestion.administrationRoute = route.rawValue
    ingestion.administrationSite = "Left Deltoid"

    XCTAssertEqual(AdministrationSiteNameStyle.simple.label(for: ingestion.administrationSiteUnwrapped, route: route),
                   "Left shoulder")
    XCTAssertEqual(AdministrationSiteNameStyle.medical.label(for: ingestion.administrationSiteUnwrapped, route: route),
                   "Left deltoid")
    let settings = WebhookManager.WebhookSettingsSnapshot(
      template: "[{site} / {site_simple}]",
      noteTemplate: "",
      username: "",
      isHyperlinked: false,
      substanceInfoUrl: "")
    XCTAssertEqual(WebhookService.content(for: .init(ingestion: ingestion), settings: settings),
                   "left deltoid / left shoulder")
    XCTAssertEqual(ingestion.administrationSite, "Left Deltoid")

    ingestion.administrationSite = "Custom site"
    XCTAssertEqual(WebhookService.content(for: .init(ingestion: ingestion), settings: settings),
                   "custom site / custom site")
    ingestion.administrationSite = nil
    XCTAssertEqual(WebhookService.content(for: .init(ingestion: ingestion), settings: settings), "")
  }

  func testTimedNoteMessagesAreDeletedWithTheNote() throws {
    let context = PersistenceController(inMemory: true).viewContext
    let preset = WebhookPreset(context: context)
    preset.url = "https://example.com/webhook"
    let note = TimedNote(context: context)
    note.note = "Peaking"
    let message = WebhookMessage(context: context)
    message.messageId = "1"
    message.webhookPreset = preset
    message.timedNote = note
    try context.save()
    XCTAssertEqual(note.webhookMessagesSorted, [message])

    context.delete(note)
    try context.save()
    XCTAssertEqual(try context.count(for: WebhookMessage.fetchRequest()), 0)
    XCTAssertTrue(preset.messages?.count == 0)
  }

  func testCleanupDestinationsSurviveCascadesAndFailedRequests() async throws {
    let persistence = PersistenceController(inMemory: true)
    let context = persistence.viewContext
    let preset = WebhookPreset(context: context)
    preset.url = "https://example.com/preset"
    let note = TimedNote(context: context)
    let message = WebhookMessage(context: context)
    message.messageId = "11"
    message.destinationURL = "https://example.com/original"
    message.webhookPreset = preset
    message.timedNote = note
    try context.save()

    WebhookManager.stageMessageDeletion(for: [], timedNotes: [note], in: context)
    context.delete(note)
    context.rollback()
    XCTAssertEqual(try context.count(for: WebhookDeletion.fetchRequest()), 0)

    try WebhookManager.stageAllPresetDeletion(in: context)
    context.delete(note)
    try context.save()
    XCTAssertEqual(try context.count(for: WebhookMessage.fetchRequest()), 0)

    let first = WebhookManager(container: persistence.container, deleteMessage: { url, id in
      XCTAssertEqual(url, "https://example.com/original")
      XCTAssertEqual(id, "11")
      return false
    })
    let result = await first.retryPendingDeletions()
    XCTAssertFalse(result)
    XCTAssertEqual(try context.count(for: WebhookDeletion.fetchRequest()), 1)

    var retries = 0
    let restarted = WebhookManager(container: persistence.container, deleteMessage: { url, id in
      XCTAssertEqual(url, "https://example.com/original")
      XCTAssertEqual(id, "11")
      retries += 1
      return true
    })
    let retryResult = await restarted.retryPendingDeletions()
    XCTAssertTrue(retryResult)
    XCTAssertEqual(retries, 1)
    XCTAssertEqual(try context.count(for: WebhookDeletion.fetchRequest()), 0)
  }

  func testUpdatesKeepLatestContentDuringPostAndPatch() async throws {
    let persistence = PersistenceController(inMemory: true)
    let context = persistence.viewContext
    let preset = WebhookPreset(context: context)
    preset.url = "https://example.com/webhook"
    let note = TimedNote(context: context)
    note.note = "Original"
    try context.save()
    let transport = GatedTransport()
    let manager = WebhookManager(container: persistence.container, sendMessage: transport.send)

    manager.sendWebhooks(for: note, presetObjectIDs: [preset.objectID])
    let posted = await transport.waitForRequests(1)
    XCTAssertTrue(posted)
    guard posted else { return }
    XCTAssertNil(transport.requests[0].messageId)

    note.note = "Edited during POST"
    try context.save()
    manager.editWebhookMessages(for: note)
    transport.succeed(0, messageId: "9")

    let patched = await transport.waitForRequests(2)
    XCTAssertTrue(patched)
    guard patched else { return }
    XCTAssertEqual(transport.requests[1].messageId, "9")
    XCTAssertTrue(transport.requests[1].content.contains("Edited during POST"))

    for content in ["Intermediate", "Final"] {
      note.note = content
      try context.save()
      manager.editWebhookMessages(for: note)
    }
    XCTAssertEqual(transport.requests.count, 2)
    transport.succeed(1, messageId: "9")

    let updated = await transport.waitForRequests(3)
    XCTAssertTrue(updated)
    guard updated else { return }
    XCTAssertEqual(transport.requests[2].messageId, "9")
    XCTAssertTrue(transport.requests[2].content.contains("Final"))
    transport.succeed(2, messageId: "9")
  }

  func testLatePostIDIsCleanedUpWhenItsOwnerDisappears() async throws {
    let persistence = PersistenceController(inMemory: true)
    let context = persistence.viewContext
    let preset = WebhookPreset(context: context)
    preset.url = "https://example.com/webhook"
    let note = TimedNote(context: context)
    note.note = "Original"
    try context.save()

    let transport = GatedTransport()
    let deleted = expectation(description: "Late delivery cleaned up")
    let manager = WebhookManager(
      container: persistence.container,
      sendMessage: transport.send,
      deleteMessage: { url, messageId in
        XCTAssertEqual(url, "https://example.com/webhook")
        XCTAssertEqual(messageId, "8")
        deleted.fulfill()
        return false
      },
      reportFailure: { _ in })

    manager.sendWebhooks(for: note, presetObjectIDs: [preset.objectID])
    let posted = await transport.waitForRequests(1)
    XCTAssertTrue(posted)
    guard posted else { return }
    WebhookManager.stageMessageDeletion(for: [], timedNotes: [note], in: context)
    context.delete(note)
    context.delete(preset)
    try context.save()
    transport.succeed(0, messageId: "8")

    await fulfillment(of: [deleted], timeout: 2)
    XCTAssertEqual(try context.count(for: WebhookMessage.fetchRequest()), 0)
    XCTAssertEqual(try context.count(for: WebhookDeletion.fetchRequest()), 1)
  }

  func testPostWithoutUsableResponseIsNotRetried() async {
    for lostResponse in [false, true] {
      var count = 0
      let result = await WebhookService.sendWebhookWithRetry(
        url: "https://example.com/webhook?thread_id=10&wait=false",
        content: "Test",
        loadData: { request in
          count += 1
          XCTAssertEqual(request.httpMethod, "POST")
          let components = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
          XCTAssertEqual(components?.queryItems?.filter { $0.name == "wait" }.map(\.value), ["true"])
          XCTAssertEqual(components?.queryItems?.first { $0.name == "thread_id" }?.value, "10")
          if lostResponse { throw URLError(.networkConnectionLost) }
          let url = try XCTUnwrap(request.url)
          let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil))
          return (Data(), response)
        })
      XCTAssertEqual(count, 1)
      XCTAssertFalse(result.success)
      XCTAssertEqual(result.error as? WebhookService.DeliveryError, .unknownDelivery)
    }
  }
}

@MainActor
private final class GatedTransport {
  struct Request {
    let content: String
    let messageId: String?
  }

  private(set) var requests: [Request] = []
  private var replies: [Int: CheckedContinuation<WebhookResult, Never>] = [:]

  func send(url: String, content: String, messageId: String?) async -> WebhookResult {
    await withCheckedContinuation { reply in
      replies[requests.count] = reply
      requests.append(Request(content: content, messageId: messageId))
    }
  }

  func waitForRequests(_ count: Int) async -> Bool {
    for _ in 0..<100 {
      if requests.count >= count { return true }
      try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return false
  }

  func succeed(_ index: Int, messageId: String) {
    replies.removeValue(forKey: index)?.resume(returning: WebhookResult(success: true, messageId: messageId, error: nil))
  }
}
