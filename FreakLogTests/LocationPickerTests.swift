import XCTest
@testable import FreakLog

@MainActor
final class LocationPickerTests: XCTestCase {
  func testReopeningAfterDiscardStartsWithTheOriginalNameAndCoordinates() {
    let manager = LocationManager()
    let original = Location(name: "Home", longitude: 0, latitude: 47)
    manager.selectLocation(original)
    var draft = LocationPickerDraft(location: manager.selectedLocation)
    draft.select(Location(name: "Home", longitude: 10, latitude: 0))
    draft.rename("New place")

    let reopened = LocationPickerDraft(location: manager.selectedLocation)
    XCTAssertEqual(reopened.name, "Home")
    XCTAssertEqual(reopened.location?.longitude, 0)
    XCTAssertEqual(reopened.location?.latitude, 47)

    manager.selectLocation(draft.location)
    XCTAssertEqual(manager.selectedLocation?.name, "New place")
    XCTAssertEqual(manager.selectedLocation?.longitude, 10)
    XCTAssertEqual(manager.selectedLocation?.latitude, 0)
  }

  func testLocationSuggestionOnlyFillsAnUntouchedEmptyDraft() {
    let suggestion = Location(name: "Current location", longitude: 5, latitude: 0)
    var draft = LocationPickerDraft(location: nil)
    draft.suggest(suggestion)
    XCTAssertEqual(draft.location?.latitude, 0)

    draft.rename("My place")
    draft.suggest(suggestion)
    XCTAssertEqual(draft.location?.name, "My place")
    draft.select(nil)
    draft.suggest(suggestion)
    XCTAssertNil(draft.location)

    let saved = Location(name: "Saved place", longitude: nil, latitude: nil)
    var existing = LocationPickerDraft(location: saved)
    existing.suggest(suggestion)
    XCTAssertEqual(existing.name, "Saved place")
    XCTAssertNil(existing.location?.longitude)
  }
}
