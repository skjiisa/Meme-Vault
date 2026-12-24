# Camera Collie screenshot seed

The seed contains 52 [CC0 photos from Wikimedia Commons](CREDITS.md). Six albums hold 37 photos across Flowers, Food, Hikes, Home Ideas, Pets and Travel. The other 15 appear in **Unsorted**. Keep food vegan and exclude religious imagery when changing the set.

## Capture targets

Apple's [screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) allow 1–10 PNG or JPEG images per device size. The December 2026 overview requires a medium Dynamic Island iPhone and, for this app, a 13-inch iPad. The table also requires a large Face ID set if no large Dynamic Island set is supplied. Plan for all three rows below and recheck the slots before submission.

| Simulator example | Display | Portrait pixels |
| --- | --- | --- |
| iPhone 17 Pro | Dynamic Island, medium | 1206 × 2622 |
| iPhone 17 Pro Max | Dynamic Island, large | 1320 × 2868 |
| iPad Pro 13-inch (M5) | 13-inch iPad | 2064 × 2752 |

These are example resolutions. For landscape, reverse width and height.

## Prepare a disposable simulator

**The script erases each target's photo library.** Use fresh, disposable simulators only. Verify each UDID in Xcode's Devices and Simulators window. Run from the repository root in the same shell.

1. Build the Debug app for the simulator.

   ```sh
   dd_dir="$(mktemp -d)" &&
   xcodebuild -project "Meme Vault.xcodeproj" -scheme "Meme Vault" -configuration Debug \
     -destination "generic/platform=iOS Simulator" -derivedDataPath "$dd_dir" build
   ```

2. Set `UDID` to the verified simulator identifier. The script accepts additional UDIDs as separate arguments and downloads missing files into the ignored `photos/` directory.

   ```sh
   Tools/ScreenshotSeed/seed_sim.sh "$dd_dir/Build/Products/Debug-iphonesimulator/Meme Vault.app" "${UDID:?Set UDID first}"
   ```

3. Check for `ScreenshotSeeder: done` on each target. Investigate any warning, failure or missing completion before continuing. The seeder exits after import. Open Camera Collie normally and verify 15 unfiled items and six albums. The script grants Photos access and skips onboarding and the first tip.

## Shot list

Show the [app in action](https://developer.apple.com/app-store/review/guidelines/#accurate-metadata). Capture each phone size in portrait and iPad full screen in landscape. Let thumbnails and animations settle. Keep Debug menus, prompts and personal content out of frame.

| Order | Both iPhones | iPad |
| --- | --- | --- |
| 1. Sort | In **Unsorted**, show the Labrador with the thumbnail strip and Pets visible. | In **Unsorted**, show Lake Issyk-Kul with Hikes and Travel visible. Adjust album columns to fit. |
| 2. Batch | Tap **Bulk select** and select the two dogs and two cats. Show “4 selected”. | Tap **Bulk select** and select the two beaches and two lakes. Keep the selection count and destinations visible. |
| 3. Result | Tap Pets to file the batch. Long-press Pets → **View Contents** to show the updated album (11 photos). | File the four in Travel, then long-press Travel → **View Contents** to show the 14-photo grid. |

Check the exported pixel dimensions against the table. Review the images at thumbnail size for legible controls.

## Files

- `seed.json` lists the file, album (`null` for unsorted), date and URLs for each photo. The Debug-only `ScreenshotSeeder` reads it on the simulator.
- `download.py` fetches missing photos.
- [CREDITS.md](CREDITS.md) lists sources and licenses.
