import XCTest
@testable import PeaceRelay

final class ScopeTests: XCTestCase {
    func testFileSummaryCountsSelectableFilesAndFlagsMissingSelections() {
        let files = ["settings", "rules", "missing"]
        let available = Set(["settings", "rules", "other-app"])
        XCTAssertEqual(ScopeFileSummary.label(files: files, available: available, selected: []), "2 个文件")
        XCTAssertEqual(ScopeFileSummary.label(files: files, available: available, selected: ["rules"]), "已选 1 / 2")
        XCTAssertEqual(ScopeFileSummary.label(files: files, available: available, selected: ["missing"]), "已选 1 · 缺失 1")
        XCTAssertEqual(ScopeFileSummary.label(files: files, available: [], selected: []), "配置缺失")
    }

    @MainActor private func makeModel() -> Model {
        let m = Model(start: false)
        var s = Snapshot()
        s.catalog = [
            Item(id: "skill:mz-2", title: "mz-2", count: 1),
            Item(id: "skill:mz-11", title: "mz-11", count: 1),
            Item(id: "skill:bytedance-doc", title: "bytedance-doc", count: 1),
            Item(id: "skill:x-mz-2", title: "x-mz-2", count: 1),
            Item(id: "skill:other", title: "remote", count: 0),
            Item(id: "accounts", title: "Accounts", count: 1),
            Item(id: "claude", title: "Claude", count: 2),
            Item(id: "gemini", title: "Gemini", count: 0)
        ]
        s.options = ["claude": ["rules", "settings", "missing"], "gemini": ["gemini.json"]]
        s.associations = ["claude": "claude", "claude-code": "claude"]
        s.local_files = ["rules", "settings"]
        s.known = ["skill:other", "skill:mz-11"]
        s.remote_files = ["gemini.json"]
        s.remote_software = ["package:cask/remote"]
        s.last = "version"
        s.configured = true
        m.snapshot = s
        m.loaded = true
        m.openRange(.upload, tab: "Skills")
        return m
    }

    @MainActor func testPrefixAndExclusionKeepOtherSelectionsAndDirection() async {
        let m = makeModel()
        let all = ScopeResults(m, filter: ScopeFilter())
        XCTAssertEqual(all.ids.count, 4)
        m.choose(all.ids, add: true)
        let match = ScopeResults(m, filter: ScopeFilter(search: " MZ- "))
        XCTAssertEqual(match.ids, ["skill:mz-2","skill:mz-11"])
        XCTAssertEqual(match.checkedCount, 2)
        let exclude = ScopeResults(m, filter: ScopeFilter(search: "bytedance"))
        m.choose(exclude.ids, add: false)
        XCTAssertEqual(m.uploads, ["skill:mz-2","skill:mz-11","skill:x-mz-2"])
        XCTAssertEqual(ScopeResults(m, filter: ScopeFilter(search: "mz-", prefix: false)).ids.count, 3)
        m.openRange(.download, tab: "Skills")
        XCTAssertEqual(Set(ScopeResults(m, filter: ScopeFilter()).ids), ["skill:other", "skill:mz-11"])
        XCTAssertTrue(ScopeResults(m, filter: ScopeFilter(selectedOnly: true)).ids.isEmpty)
        m.choose(["skill:other"], add: true)
        XCTAssertEqual(m.uploads.count, 3)
        XCTAssertEqual(m.downloads, ["skill:other"])
        m.restoreSelections()
        XCTAssertFalse(m.dirty)
    }

    @MainActor func testScopeFiltersStayInTheirOwnDirectionAndPage() async {
        let m = makeModel()
        m.preferences[m.filterKey] = ScopeFilter(search: "mz-", selectedOnly: true)
        m.openRange(.download, tab: "Skills")
        XCTAssertFalse(m.preferences[m.filterKey].hasFilters)
        m.preferences[m.filterKey].search = "remote"
        m.openRange(.upload, tab: "软件清单")
        XCTAssertFalse(m.preferences[m.filterKey].hasFilters)
        m.openRange(.upload, tab: "Skills")
        XCTAssertEqual(m.preferences[m.filterKey], ScopeFilter(search: "mz-", selectedOnly: true))
        m.preferences[m.filterKey].clear()
        m.openRange(.download, tab: "Skills")
        XCTAssertEqual(m.preferences[m.filterKey].search, "remote")
    }

    @MainActor func testReadingInventoryNeverLocksScopeOrLeaksIntoCloud() async {
        let m = makeModel()
        m.scanning = true
        m.openRange(.upload, tab: "软件清单")
        XCTAssertTrue(m.canEditScope)
        m.changeGroup("claude", active: true)
        m.inventory = ["formula":["git"], "cask":["claude"]]
        XCTAssertEqual(m.uploads, ["claude"])
        XCTAssertEqual(ScopeResults(m, filter: ScopeFilter(category: "formula")).ids, ["package:formula/git"])
        XCTAssertFalse(ScopeResults(m, filter: ScopeFilter()).ids.contains("accounts"))
        m.openRange(.download, tab: "软件清单")
        XCTAssertEqual(ScopeResults(m, filter: ScopeFilter()).ids, ["gemini","package:cask/remote"])
        m.inspect(["gemini"])
        XCTAssertFalse(m.canEditScope)
        m.changeGroup("gemini", active: true)
        XCTAssertTrue(m.downloads.isEmpty)
    }

    @MainActor func testPartialSelectionDoesNotExpandOrDisappearWhenTogglingPackage() async {
        let m = makeModel()
        m.openRange(.upload, tab: "软件清单")
        let cask = "package:cask/claude"
        m.changeGroup("claude", active: true)
        m.changeFile("settings", in: "claude", active: false)
        XCTAssertEqual(m.uploads, ["file:rules"])
        let partial = ScopeResults(m, filter: ScopeFilter(selectedOnly: true))
        XCTAssertEqual(partial.ids, ["claude"])
        XCTAssertTrue(partial.unchecked.isEmpty)
        m.choose([cask], add: true)
        XCTAssertEqual(m.uploads, ["file:rules", cask])
        m.choose([cask], add: false)
        XCTAssertEqual(m.uploads, ["file:rules"])
        m.changeGroup("claude", active: true)
        XCTAssertEqual(m.uploads, ["claude"])
        m.changeGroup("claude", active: false)
        XCTAssertTrue(m.uploads.isEmpty)
    }

    @MainActor func testSuggestedVaultIsAnExactMatchForTheAuthenticatedOwner() async {
        XCTAssertEqual(GitHubSetup.defaultRepository, "PeaceRelay-vault")
        let vaults = ["someone/PeaceRelay-vault", "Example/KitMirror-vault", "Example/PeaceRelay-Vault"]
        XCTAssertEqual(GitHubSetup.suggested(in: vaults, owner: "example"), vaults.last)
        XCTAssertEqual(GitHubSetup.suggested(in: Array(vaults.dropLast()), owner: "Example"), "")
        XCTAssertEqual(GitHubSetup.suggested(in: vaults, owner: "some"), "")
    }

    @MainActor func testDirectionChangeShowsOnlyItsOwnVerification() async {
        let m = makeModel()
        XCTAssertEqual(Direction.upload.scopeLabel, "上传到云端")
        XCTAssertEqual(Direction.download.scopeLabel, "下载到本机")
        m.report = Verification(direction: .upload, revision: "example", checks: [],
                                applications: [], discrepancies: [], complete: true)
        m.banner = "上传并核验完成"
        XCTAssertEqual(m.badgeReport?.direction, .upload)
        m.direction = .download
        XCTAssertNil(m.badgeReport)
        XCTAssertTrue(m.banner.isEmpty)
        m.section = "核验结果"
        XCTAssertEqual(m.badgeReport?.direction, .upload)
        m.banner = "上传并核验完成"
        m.openRange(.download, tab: "软件清单")
        XCTAssertTrue(m.banner.isEmpty)
        XCTAssertNil(m.badgeReport)
        m.direction = .upload
        XCTAssertEqual(m.badgeReport?.revision, "example")
        m.choose(["skill:mz-2"], add: true)
        XCTAssertNil(m.badgeReport)
    }

    func testNewlyPairedAndDownloadOnlyMacStartOnCloudSnapshot() {
        var s = Snapshot()
        XCTAssertEqual(s.initialDirection, .upload)
        s.configured = true
        XCTAssertEqual(s.initialDirection, .upload)
        s.last = "example"
        XCTAssertEqual(s.initialDirection, .download)
        s.owner = true
        XCTAssertEqual(s.initialDirection, .upload)
        s.download = ["skill:demo"]
        XCTAssertEqual(s.initialDirection, .download)
        s.upload = ["codex"]
        XCTAssertEqual(s.initialDirection, .upload)
        s.owner = false
        XCTAssertEqual(s.initialDirection, .upload)
    }

    @MainActor func testDraftExplainsWhichDirectionHasChanges() async {
        let m = makeModel()
        XCTAssertNil(m.draftDescription)
        m.choose(["skill:mz-2"], add: true)
        m.direction = .download
        XCTAssertEqual(m.draftDescription, "上传范围尚未保存")
        m.choose(["skill:other"], add: true)
        XCTAssertEqual(m.draftDescription, "上传和下载范围尚未保存")
        m.direction = .upload
        m.choose(["skill:mz-2"], add: false)
        XCTAssertEqual(m.draftDescription, "下载范围尚未保存")
        m.restoreSelections()
        XCTAssertFalse(m.dirty)
    }

    @MainActor func testSearchWorkWithTwoThousandSkills() async {
        let m = makeModel()
        var s = Snapshot()
        s.catalog = (0..<2000).map { n in
            let name = (n.isMultiple(of: 2) ? "mz-" : "tools-") + String(n)
            return Item(id: "skill:" + name, title: name, count: 1)
        }
        m.snapshot = s
        var samples = [Double]()
        let terms = ["m", "mz", "mz-", "mz-10", "mz-100", "none", ""]
        let expected = [1000, 1000, 1000, 56, 6, 0, 2000]
        for i in 0..<70 {
            let position = i % terms.count
            let filter = ScopeFilter(search: terms[position])
            let start = DispatchTime.now().uptimeNanoseconds
            let rows = ScopeResults(m, filter: filter)
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            samples.append(Double(elapsed) / 1_000_000)
            XCTAssertEqual(rows.ids.count, expected[position])
        }
        let sorted = samples.sorted()
        print(String(format: "ScopeResults 2000 items / 70 filters: p50 %.2f ms, p95 %.2f ms",
                     sorted[35], sorted[66]))
    }
}
