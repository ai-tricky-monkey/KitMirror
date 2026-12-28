import XCTest
import Observation
@testable import PeaceRelay

final class InteractionTests: XCTestCase {
    @MainActor private func editor() -> Model {
        let model = Model(start: false)
        var snapshot = Snapshot()
        snapshot.catalog = [
            Item(id: "accounts", title: "Accounts", count: 3),
            Item(id: "shell", title: "Shell", count: 2),
            Item(id: "claude", title: "Claude", count: 2),
            Item(id: "skill:One", title: "ONE", count: 1),
            Item(id: "skill:Two", title: "Two", count: 1)
        ]
        snapshot.options = ["claude": ["rules", "shortcuts"]]
        snapshot.local_files = ["rules", "shortcuts"]
        snapshot.associations = ["claude": "claude"]
        model.loaded = true
        model.snapshot = snapshot
        return model
    }

    @MainActor func testAppearanceRoundTripAndResetOnlyLocalKeys() async throws {
        let name = "io.peacerelay.tests." + UUID().uuidString
        let storage = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { storage.removePersistentDomain(forName: name) }
        storage.set("other", forKey: "unrelated")
        storage.set("unknown", forKey: "relay.appearance")
        storage.set("removed", forKey: "relay.tint")
        storage.set("unrecognized", forKey: "relay.density")
        let options = AppearancePreferences(defaults: storage)
        XCTAssertTrue(options.isDefault)
        options.appearance = .dark
        options.tint = .jade
        options.density = .compact
        options.reduceMotion = true
        let restored = AppearancePreferences(defaults: try XCTUnwrap(UserDefaults(suiteName: name)))
        XCTAssertEqual(restored.appearance, .dark)
        XCTAssertEqual(restored.tint, .jade)
        XCTAssertEqual(restored.density, .compact)
        XCTAssertTrue(restored.reduceMotion)
        XCTAssertLessThan(restored.density.rowHeight, RelayDensity.regular.rowHeight)
        XCTAssertLessThan(restored.density.groupHeight, RelayDensity.regular.groupHeight)
        restored.reset()
        XCTAssertTrue(AppearancePreferences(defaults: storage).isDefault)
        XCTAssertEqual(storage.string(forKey: "unrelated"), "other")
    }

    @MainActor func testToggleAndFilterDoNotInvalidateUnrelatedObservers() async {
        let model = editor()
        let unchanged = expectation(description: "Navigation, authentication and inventory are independent of a checkbox")
        unchanged.isInverted = true
        withObservationTracking {
            _ = model.section
            _ = model.snapshot.configured
            _ = model.github
            _ = model.packages
            _ = model.scanStep
        } onChange: { unchanged.fulfill() }
        model.preferences[model.filterKey].search = "cla"
        model.changeGroup("claude", active: true)
        await fulfillment(of: [unchanged], timeout: 0.05)
        XCTAssertTrue(model.dirty)
    }

    @MainActor func testScrollAnchorsAreIndependentUntilTheirOwnQueryChanges() async {
        let model = editor()
        model.openRange(.upload, tab: "Skills")
        let upload = model.filterKey
        let top = model.preferences.position(for: upload)
        top.top = "skill:Two"
        model.openRange(.download, tab: "Skills")
        let download = model.preferences.position(for: model.filterKey)
        XCTAssertNil(download.top)
        download.top = "skill:One"
        model.openRange(.upload, tab: "Skills")
        model.preferences[upload].expanded = ["skill:Two"]
        XCTAssertEqual(model.preferences.position(for: upload).top, "skill:Two")
        model.preferences[upload].search = "one"
        XCTAssertNil(top.top)
        XCTAssertEqual(download.top, "skill:One")
        XCTAssertEqual(ScopeResults(model, filter: model.preferences[upload]).ids, ["skill:One"])
    }

    @MainActor func testOneUndoPerGestureKeepsDirectionsIsolatedAndTracksDependencies() async {
        let model = editor()
        model.choose(["package:cask/claude"], add: true)
        XCTAssertEqual(model.uploads, ["package:cask/claude", "claude"])
        model.changeFile("rules", in: "claude", active: false)
        XCTAssertEqual(model.uploads, ["file:shortcuts", "package:cask/claude"])
        model.direction = .download
        XCTAssertFalse(model.canUndo)
        model.choose(["skill:One", "skill:Two"], add: true)
        model.direction = .upload
        model.undoSelection()
        XCTAssertEqual(model.uploads, ["package:cask/claude", "claude"])
        model.undoSelection()
        XCTAssertTrue(model.uploads.isEmpty)
        model.redoSelection()
        model.choose(["package:cask/claude"], add: false)
        XCTAssertTrue(model.uploads.isEmpty)
        XCTAssertFalse(model.canRedo)
        XCTAssertEqual(model.downloads.count, 2)
        model.direction = .download
        model.undoSelection()
        XCTAssertTrue(model.downloads.isEmpty)
        XCTAssertFalse(model.canUndo)
        model.restoreSelections()
        XCTAssertFalse(model.canRedo)
    }

    @MainActor func testSavedSnapshotCannotReplaceEditsMadeInFlight() async {
        let model = editor()
        model.choose(["package:cask/claude"], add: true)
        let sent = ScopeSubmission(upload: model.uploads, download: model.downloads)
        var response = model.snapshot
        response.upload = Array(sent.upload)
        model.choose(["skill:One"], add: true)
        model.direction = .download
        model.choose(["skill:Two"], add: true)
        model.acceptSavedScope(IndexedScope(response), submitted: sent)
        XCTAssertEqual(model.uploads, ["package:cask/claude", "claude", "skill:One"])
        XCTAssertEqual(model.downloads, ["skill:Two"])
        XCTAssertTrue(model.dirty)
        model.undoSelection()
        model.direction = .upload
        model.undoSelection()
        XCTAssertFalse(model.dirty)
        model.choose(["package:cask/claude"], add: false)
        XCTAssertEqual(model.uploads, ["claude"], "A saved group survives removing its package")
        model.restoreSelections()
        XCTAssertEqual(model.uploads, sent.upload)
        XCTAssertEqual(model.downloads, sent.download)
    }

    @MainActor func testEditingNeverMutatesAReviewInProgress() async {
        let model = editor()
        model.changeGroup("claude", active: true)
        model.inspect(["claude"])
        model.undoSelection()
        model.choose(["skill:One"], add: true)
        model.changeFile("rules", in: "claude", active: false)
        XCTAssertEqual(model.uploads, ["claude"])
        model.localFiles = nil
        model.busy = true
        model.choose(["skill:One"], add: true)
        XCTAssertEqual(model.uploads, ["claude"])
    }

    @MainActor func testRefreshingSetupDoesNotLoseInputOrReuseAnotherAccountsPairingData() async {
        let form = SetupDraft()
        let first = GitHubList(github: GitHubUser(login: "demo", id: 1), source: "app",
                               repositories: ["demo/drafts", "demo/PeaceRelay-vault"])
        form.connect(first)
        XCTAssertEqual(form.chosen, "demo/PeaceRelay-vault")
        form.chosen = "demo/drafts"
        form.newName = "My-Mac"
        form.filter = "draft"
        form.isJoining = true
        form.owner = "sample pairing text"
        form.connect(first)
        XCTAssertEqual(form.chosen, "demo/drafts")
        XCTAssertEqual(form.owner, "sample pairing text")
        XCTAssertEqual(form.newName, "My-Mac")
        form.connect(GitHubList(github: GitHubUser(login: "other", id: 2), source: "app", repositories: []))
        XCTAssertEqual(form.newName, "PeaceRelay-vault")
        XCTAssertTrue(form.owner.isEmpty && form.chosen.isEmpty && form.filter.isEmpty)
        XCTAssertFalse(form.isJoining)
    }

    @MainActor func testCommonAppsLeadSensitiveChoicesAndSnapshotUpdatesReindexNames() async {
        let model = editor()
        XCTAssertEqual(ScopeResults(model, filter: ScopeFilter()).ids, ["claude", "shell", "accounts"])
        XCTAssertTrue(model.uploads.isEmpty)
        model.openRange(.upload, tab: "Skills")
        model.snapshot.catalog.append(Item(id: "skill:more", title: "MZ-3", count: 1))
        XCTAssertEqual(ScopeResults(model, filter: ScopeFilter(search: "mz-")).ids, ["skill:more"])
    }
}
