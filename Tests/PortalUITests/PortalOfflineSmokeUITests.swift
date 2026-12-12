import XCTest

final class PortalOfflineSmokeUITests: XCTestCase {
    @MainActor
    func testConfiguredLaunchOpensChatWithOptionalNavigation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--uitest"]
        // This is a configured UI shell test, not a connection test.
        app.launchEnvironment = ["PORTAL_GATEWAY_URL": "http://127.0.0.1:9", "PORTAL_API_KEY": ""]
        app.launch()
        dismissNotificationPromptIfNeeded()

        let profile = app.buttons["portalProfileButton"]
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any)["portalFirstMessage"].firstMatch.exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        profile.tap()
        XCTAssertTrue(app.staticTexts["Your assistant in Portal"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        app.buttons["portalHistoryButton"].tap()
        XCTAssertTrue(app.buttons["Current Chat"].waitForExistence(timeout: 5))
        app.buttons["Current Chat"].tap()

        app.buttons["portalAutopilotButton"].tap()
        if !app.staticTexts["Autopilot"].waitForExistence(timeout: 2) {
            app.buttons["portalAutopilotButton"].tap()
        }
        XCTAssertTrue(app.staticTexts["Autopilot"].waitForExistence(timeout: 5))
        app.buttons["portalSurfaceBack"].tap()

        let more = app.buttons["portalMoreButton"]
        tapCenter(of: more)
        if !app.buttons["Settings"].waitForExistence(timeout: 2) {
            tapCenter(of: more)
        }
        for name in ["Settings", "Sessions", "Crons", "Activity", "Skills", "Feed", "Learning", "Graphs", "Files", "Artifacts"] {
            XCTAssertTrue(app.buttons[name].exists, "Missing clickout: \(name)")
        }
        XCTAssertFalse(app.buttons["Forum"].exists)
        app.buttons["Activity"].tap()
        XCTAssertTrue(app.staticTexts["Activity"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["portalSurfaceBack"].tap()
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
    }

    @MainActor
    func testOnboardingRendersWithoutGatewaySecrets() throws {
        continueAfterFailure = false

        let app = XCUIApplication()
        app.launchArguments = ["--uitest"]
        app.launchEnvironment = [
            // Keep this test hermetic: do not auto-configure gateway settings.
            "PORTAL_GATEWAY_URL": "",
            "PORTAL_API_KEY": "",
            "API_SERVER_KEY": ""
        ]
        app.launch()

        dismissNotificationPromptIfNeeded()

        XCTAssertTrue(
            app.staticTexts["Connect to your harness"].waitForExistence(timeout: 15),
            "Onboarding should render when no CI gateway secrets are provided"
        )
        XCTAssertTrue(app.buttons["connectButton"].waitForExistence(timeout: 5), "Connect button should be visible")

        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "offline-onboarding"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    internal func testConnectedHomeComposerSendsAndResumes() throws {
        continueAfterFailure = false
        guard let endpoint = ProcessInfo.processInfo.environment["PORTAL_CHAT_FIXTURE_URL"],
              URL(string: endpoint)?.host == "127.0.0.1" else {
            XCTFail("Run with the dedicated loopback chat fixture")
            return
        }
        let application = XCUIApplication()
        application.launchArguments = ["--uitest"]
        application.launchEnvironment = ["PORTAL_GATEWAY_URL": endpoint, "PORTAL_API_KEY": ""]
        application.launch()
        dismissNotificationPromptIfNeeded()

        let firstComposer = application.descendants(matching: .any)["portalFirstMessage"].firstMatch
        XCTAssertTrue(firstComposer.waitForExistence(timeout: 15), application.debugDescription)
        firstComposer.tap()
        firstComposer.typeText("Portal first message fixture")
        application.buttons["portalFirstMessageSend"].tap()
        let thread = application.buttons["portalOpenThread"].firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 5))
        XCTAssertFalse(application.staticTexts["Fixture received your message"].exists)
        thread.tap()
        XCTAssertTrue(application.staticTexts["Fixture received your message"].waitForExistence(timeout: 30))
        let activity = application.buttons["portalThreadSessionActivity"]
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        XCTAssertFalse(application.staticTexts["Recorded session activity"].exists)
        activity.tap()
        XCTAssertTrue(application.staticTexts["Recorded session activity"].waitForExistence(timeout: 5))
        XCTAssertTrue(application.descendants(matching: .any)["portalThreadReply"].firstMatch.exists)

        let activityPane = application.scrollViews["portalThreadSessionActivityPane"]
        let unlinkedRun = attachedRun(titled: "Unlinked fixture run", in: application)
        XCTAssertTrue(scroll(activityPane, to: unlinkedRun), "Unlinked delegated work should be reachable in activity")
        unlinkedRun.tap()
        XCTAssertTrue(application.staticTexts["Unlinked fixture result"].waitForExistence(timeout: 5))
        application.buttons["Done"].tap()

        let linkedRun = attachedRun(titled: "Linked fixture run", in: application)
        XCTAssertTrue(scroll(activityPane, to: linkedRun), "Linked delegated work should be reachable in activity")
        linkedRun.tap()
        let child = application.staticTexts["Transcript from the real child"]
        XCTAssertTrue(child.waitForExistence(timeout: 10), "A linked run should open the child conversation")
        XCTAssertFalse(application.staticTexts["Fixture received your message"].exists)
        application.buttons["portalReturnToChat"].tap()
        XCTAssertTrue(application.staticTexts["Fixture received your message"].waitForExistence(timeout: 10))
        XCTAssertFalse(child.exists)
        let reply = application.descendants(matching: .any)["portalThreadReply"].firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        reply.tap()
        reply.typeText("Portal follow-up fixture")
        application.buttons["portalThreadReplySend"].tap()
        XCTAssertTrue(application.staticTexts["Fixture received your follow-up"].waitForExistence(timeout: 15))
        application.terminate()

        application.launch()
        XCTAssertTrue(thread.waitForExistence(timeout: 15))
        XCTAssertFalse(application.staticTexts["Fixture received your message"].exists)
        thread.tap()
        XCTAssertTrue(application.staticTexts["Fixture received your follow-up"].waitForExistence(timeout: 30))
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        XCTAssertEqual(application.staticTexts.matching(identifier: "Portal follow-up fixture").count, 1)
        XCTAssertEqual(application.staticTexts.matching(identifier: "Portal first message fixture").count, 1)
    }

    @MainActor
    internal func testRunningThreadSteersAndQueuesThroughItsComposer() throws {
        continueAfterFailure = false
        guard let endpoint = ProcessInfo.processInfo.environment["PORTAL_BUSY_THREAD_FIXTURE_URL"],
              URL(string: endpoint)?.host == "127.0.0.1" else {
            XCTFail("Run with the dedicated loopback busy-thread fixture")
            return
        }
        let app = XCUIApplication()
        app.launchArguments = ["--uitest"]
        app.launchEnvironment = ["PORTAL_GATEWAY_URL": endpoint, "PORTAL_API_KEY": ""]
        app.launch()
        dismissNotificationPromptIfNeeded()

        let root = app.descendants(matching: .any)["portalFirstMessage"].firstMatch
        XCTAssertTrue(root.waitForExistence(timeout: 15))
        root.tap()
        root.typeText("Plan a weekend trip")
        app.buttons["portalFirstMessageSend"].tap()
        let open = app.buttons["portalOpenThread"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()

        let steer = app.buttons["portalThreadSteer"]
        let queue = app.buttons["portalThreadReplySend"]
        XCTAssertTrue(steer.waitForExistence(timeout: 15))
        XCTAssertEqual(queue.label, "Queue")
        XCTAssertFalse(steer.isEnabled)
        let draft = app.descendants(matching: .any)["portalThreadReply"].firstMatch
        draft.tap()
        draft.typeText("Keep the trip car-free")
        steer.tap()
        XCTAssertTrue(app.staticTexts["Steering request accepted."].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["The trip is car-free."].exists)

        draft.tap()
        draft.typeText("Make a packing list next")
        queue.tap()
        XCTAssertTrue(app.staticTexts["Follow-up queued."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["The trip is car-free."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Packing list ready."].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Make a packing list next").count, 1)
        XCTAssertFalse(steer.exists)
        XCTAssertEqual(queue.label, "Send")
    }

    @MainActor
    private func attachedRun(titled title: String, in application: XCUIApplication) -> XCUIElement {
        application.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", title))
            .firstMatch
    }

    @MainActor
    private func scroll(_ scrollView: XCUIElement, to element: XCUIElement) -> Bool {
        guard scrollView.waitForExistence(timeout: 5) else { return false }
        for _ in 0..<12 {
            if element.exists && element.isHittable { return true }
            scrollView.swipeUp()
        }
        return element.exists && element.isHittable
    }

    @MainActor
    private func tapCenter(of element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    @MainActor
    private func dismissNotificationPromptIfNeeded() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let dontAllowButton = springboard.buttons["Don’t Allow"]
        if dontAllowButton.waitForExistence(timeout: 3) {
            dontAllowButton.tap()
        } else {
            let allowButton = springboard.buttons["Allow"]
            if allowButton.waitForExistence(timeout: 1) {
                allowButton.tap()
            }
        }
    }
}
