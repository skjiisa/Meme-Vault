# Running the unit tests

Select the shared `Meme Vault` scheme and press ⌘U in Xcode, or run this command from the repository root with an iPhone 17 Pro simulator on iOS 26.2 installed.

```sh
xcodebuild test \
  -project 'Meme Vault.xcodeproj' \
  -scheme 'Meme Vault' \
  -destination "${TEST_DESTINATION:-platform=iOS Simulator,name=iPhone 17 Pro,OS=26.2}" \
  -parallel-testing-enabled NO \
  -derivedDataPath "$(mktemp -d "$TMPDIR/MemeVaultTests.XXXXXXXX")"
```

To target a specific simulator, set `TEST_DESTINATION` to `platform=iOS Simulator,id=<simulator UUID>` first. Disabling parallel testing keeps Xcode from launching simulator clones.

## Keeping tests isolated

The scheme builds the app and runs Swift Testing in a hostless bundle. The test target includes the original model, sort session, and supporting source files through Xcode target membership. App startup, onboarding, and the on-disk data store stay out of the test process.

Use a fresh in-memory container for persistence tests. For queue tests, supply synthetic asset IDs, populate every destination and pinned album in the evaluator cache before calling `updateQueue(from:)`, and pass a current-asset resolver that returns `nil`. Cache misses and the normal session startup path can trigger PhotoKit fetches. The suite requires no photo library access.
