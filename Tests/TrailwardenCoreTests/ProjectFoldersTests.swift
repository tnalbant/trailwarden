// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class ProjectFoldersTests: XCTestCase {
    private let home = "/Users/demo"
    private let folders = ProjectFolders(
        sessionFolders: [
            "aurora": "/Users/demo/dev/aurora",
            "ledger": "/Users/demo/dev/ledger/",
            "home": "/Users/demo",
            "worktree": "/Users/demo/dev/aurora/.claude/worktrees/fix-a"
        ],
        home: "/Users/demo")

    func testAFolderBelowTheStartIsTheSameProject() {
        for cwd in [
            "/Users/demo/dev/aurora", "/Users/demo/dev/aurora/Sources/App", nil, "",
            "/Users/demo/dev/aurora/.claude/worktrees/fix-b/Sources", "/private/tmp/build", "/Users/demo",
            "/Users/demo/Library/Caches/x"
        ] {
            XCTAssertEqual(
                folders.project(session: "aurora", cwd: cwd),
                "/Users/demo/dev/aurora",
                cwd ?? "nil")
        }
        XCTAssertEqual(folders.project(session: "worktree", cwd: nil), "/Users/demo/dev/aurora")
        XCTAssertEqual(
            folders.project(session: "ledger", cwd: "/Users/demo/dev/ledger"),
            "/Users/demo/dev/ledger")
    }

    func testWorkInAnotherProjectCountsThere() {
        XCTAssertEqual(
            folders.project(session: "aurora", cwd: "/Users/demo/dev/ledger/src"), "/Users/demo/dev/ledger")
        XCTAssertEqual(
            folders.project(session: "aurora", cwd: "/Users/demo/dev/aurora-api"),
            "/Users/demo/dev/aurora-api",
            "a longer name is another folder")
    }

    func testASessionFromTheHomeFolderCountsWhereItWent() {
        XCTAssertEqual(
            folders.project(session: "home", cwd: "/Users/demo/dev/aurora/docs"),
            "/Users/demo/dev/aurora")
        XCTAssertEqual(folders.project(session: "home", cwd: "/Users/demo/notes"), "/Users/demo/notes")
        XCTAssertEqual(folders.project(session: "home", cwd: "/private/tmp/x"), "/Users/demo")
        XCTAssertEqual(folders.project(session: "home", cwd: nil), "/Users/demo")
    }

    func testAnUnknownSessionHasItsOwnFolderOrNone() {
        XCTAssertEqual(folders.project(session: "?", cwd: "/Users/demo/dev/new"), "/Users/demo/dev/new")
        XCTAssertNil(folders.project(session: "?", cwd: nil))
    }

    func testLabelsAreShortAndTellTheSameNamesApart() {
        let labels = ProjectFolders.labels(
            for: ["/Users/demo", "/Users/demo/dev/web", "/Users/demo/old/web", "/Users/demo/dev/aurora", "/"],
            home: home)
        XCTAssertEqual(labels, [
            "/Users/demo": "~",
            "/Users/demo/dev/web": "dev/web",
            "/Users/demo/old/web": "old/web",
            "/Users/demo/dev/aurora": "aurora",
            "/": "/"
        ])
    }
}
