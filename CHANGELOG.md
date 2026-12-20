# Changelog

All notable changes to StoreSwitch are documented here.

## [0.3.0] - 2026-12-20

### Fixed

- Sign-in on macOS 27 / App Store 3.0. Its sign-in fields are nested (sheet > sheet > scroll area > text field), so the script now searches the sheet recursively instead of looking only one level down. The old script signed out and then failed with “The App Store password field was not detected.” without filling anything in.
- The Apple ID is written through accessibility instead of simulated keystrokes, so an active input method (pinyin, Japanese, …) can no longer garble it. The password field still uses keystrokes, because macOS forces a Roman input source in secure fields.
- After signing out, the script waits up to ten seconds for “Sign In” to appear instead of trying once.

### Added

- Automatic Other Options > Don’t Upgrade when Apple offers to upgrade the account to two-factor authentication. System Events cannot read SwiftUI button labels, so a small JavaScript for Automation helper uses the accessibility API directly. It reads every translation of Other Options from macOS (AuthKitUI, 35 distinct labels). Don’t Upgrade comes from Apple’s server, so it is matched in English, Japanese and Chinese, with a narrow fallback to the second button of the options sheet. Verification-code prompts are never touched.
- Menu names are matched in English, Chinese and Japanese.
- GitHub Actions workflow that generates the project, checks the AppleScript, runs the tests and packages the app on every push, and publishes a release for `v*` tags.
- Release packaging builds for a generic macOS destination and fails unless the app is Universal (arm64 + x86_64), so CI runners cannot silently produce a single-architecture archive.
- Tests for the App Store 3.0 flow and for credentials never reaching a shell command.

### Security

- The JavaScript helper receives only a mode argument, never an Apple ID or password.

## [0.2.1] - 2026-07-17

### Added

- Complete English and Simplified Chinese localization for the interface, alerts, validation errors, automation errors and Apple Events permission text.
- Automatic language selection from macOS preferences, with English as the fallback for unsupported languages.

### Fixed

- Detect the App Store password field by its locale-independent `AXSecureTextField` subrole instead of the localized accessibility description. This fixes false “password field did not appear” failures on Chinese macOS.

## [0.2.0] - 2026-07-16

### Added

- Native SwiftUI account list, editor, notes and region labels.
- macOS Keychain storage for Apple ID credentials.
- App Store sign-out and sign-in automation with manual 2FA handoff.
- Recovery flow for credentials created by early ad-hoc builds.
- Stable local signing installer and reproducible public release packaging.
- StoreSwitch app icon and public project documentation.

### Security

- Credentials never enter command-line arguments, temporary files, the clipboard or application logs.
- Public release archives use a fixed designated requirement without embedding a maintainer development identity.
