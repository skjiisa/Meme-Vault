# Camera Collie simulator photo seed

Use this sample library to try sorting in a Debug build of Camera Collie.

> [!WARNING]
> **The script erases the entire photo library on each target simulator.** Use only a fresh, disposable simulator. Verify its identifier (UDID) in Xcode’s Devices and Simulators window before running the script.

## Setup

You’ll need Xcode, an iOS simulator and Python 3. Run both steps from the repository root in the same shell. Camera Collie uses the `Meme Vault` project and scheme and builds as `Meme Vault.app`.

1. Build the Debug app.

   ```sh
   dd_dir="$(mktemp -d)" &&
   xcodebuild -project "Meme Vault.xcodeproj" -scheme "Meme Vault" -configuration Debug \
     -destination "generic/platform=iOS Simulator" -derivedDataPath "$dd_dir" build
   ```

2. After the build succeeds, paste the verified UDID between the empty quotes below.

   ```sh
   udid=''
   app="$dd_dir/Build/Products/Debug-iphonesimulator/Meme Vault.app"
   test -d "$app" && Tools/ScreenshotSeed/seed_sim.sh "$app" "${udid:?Set the disposable simulator UDID first}"
   ```

The script downloads missing photos to the ignored `photos/` folder, resets the simulator’s photo library, installs the app and grants Photos access. The seeder imports the photos and exits. The script skips onboarding and the first sorting tip and attempts to set the status bar to 9:41.

## Verify the import

Check for `ScreenshotSeeder: done` in the output. Investigate any warning, failure or missing completion message even if the script exits successfully.

Open Camera Collie normally. Expect **15 items in Unsorted** and **37 photos across six albums** (Flowers, Food, Hikes, Home Ideas, Pets and Travel), for 52 photos total.

[seed.json](seed.json) lists each photo’s file, date, album (`null` for unsorted) and source URLs. See [credits](CREDITS.md) for sources and licenses. Keep additions CC0, with vegan food only and no religious imagery.
