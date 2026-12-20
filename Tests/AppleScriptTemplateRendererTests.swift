import XCTest
@testable import StoreSwitch

final class AppleScriptTemplateRendererTests: XCTestCase {
    func testLiveBundleContainsReadableTemplate() throws {
        let renderer = try AppleScriptTemplateRenderer.live()
        let source = try renderer.render(
            credentials: AccountCredentials(appleID: "test@example.com", password: "test-password")
        )
        XCTAssertTrue(source.contains("test@example.com"))
        XCTAssertTrue(source.contains("test-password"))
        XCTAssertTrue(source.contains("AXSecureTextField"))
        XCTAssertTrue(source.contains("AppleLanguages"))
        XCTAssertTrue(source.contains("The App Store password field was not detected."))
    }

    func testTemplateCoversAppStore3SignInFlow() throws {
        let source = try AppleScriptTemplateRenderer.live().render(
            credentials: AccountCredentials(appleID: "test@example.com", password: "test-password")
        )
        // App Store 3.0 nests the sign-in fields (sheet > sheet > scroll area > text field).
        XCTAssertTrue(source.contains("collectFields"))
        // The Apple ID is written through accessibility so an input method cannot intercept it.
        XCTAssertTrue(source.contains("set value of tf to txt"))
        // Two-factor upgrade prompt: Other Options comes from macOS itself, Don't Upgrade from Apple's server.
        XCTAssertTrue(source.contains("OTHER_OPTIONS"))
        for label in ["アップグレードしない", "Don’t Upgrade", "不升级", "不要升級"] {
            XCTAssertTrue(source.contains(label), "missing Don't Upgrade label: \(label)")
        }
    }

    func testCredentialsNeverReachShellCommands() throws {
        let source = try AppleScriptTemplateRenderer.live().render(
            credentials: AccountCredentials(appleID: "test@example.com", password: "test-password")
        )
        let shellLines = source.components(separatedBy: .newlines).filter { $0.contains("do shell script") }
        XCTAssertFalse(shellLines.isEmpty)
        for line in shellLines {
            for secret in ["targetEmail", "targetPassword", "test@example.com", "test-password"] {
                XCTAssertFalse(line.contains(secret), "credential reaches a shell command: \(line)")
            }
        }
    }

    func testRenderEscapesCredentialsAndRemovesPlaceholders() throws {
        let renderer = AppleScriptTemplateRenderer(
            template: "set account to \"__STORE_SWITCH_APPLE_ID__\"\nset password to \"__STORE_SWITCH_PASSWORD__\""
        )
        let source = try renderer.render(
            credentials: AccountCredentials(
                appleID: "name+\"test\"@example.com",
                password: "a\\b\"c\nline"
            )
        )

        XCTAssertFalse(source.contains(AppleScriptTemplateRenderer.appleIDPlaceholder))
        XCTAssertFalse(source.contains(AppleScriptTemplateRenderer.passwordPlaceholder))
        XCTAssertTrue(source.contains("name+\\\"test\\\"@example.com"))
        XCTAssertTrue(source.contains("a\\\\b\\\"c\\nline"))
    }

    func testInvalidTemplateFailsBeforeAutomation() {
        let renderer = AppleScriptTemplateRenderer(template: "return 1")
        XCTAssertThrowsError(
            try renderer.render(credentials: AccountCredentials(appleID: "x", password: "y"))
        )
    }
}
