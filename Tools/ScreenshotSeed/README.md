# Screenshot seed

Fills a simulator with 52 public-domain (CC0) photos from Wikimedia Commons for App Store screenshots:

- **In albums (37):** Flowers, Food, Hikes, Home Ideas, Pets, Travel.
- **Unsorted (15):** dated after everything else, so the sort queue opens on them.

Content rules for this set: food is vegan only, and there's no religious imagery.

## Use

1. Build the Debug app for the simulator. For example:
   ```sh
   xcodebuild -project "Meme Vault.xcodeproj" -scheme "Meme Vault" -configuration Debug \
     -destination "generic/platform=iOS Simulator" -derivedDataPath build/dd build
   ```
2. Run the seed script with that app and one or more simulator UDIDs:
   ```sh
   Tools/ScreenshotSeed/seed_sim.sh "build/dd/Build/Products/Debug-iphonesimulator/Meme Vault.app" <udid>...
   ```

The script erases the simulator's photo library first. Photos are downloaded into the git-ignored `photos/` folder on first run.

Required App Store sizes as of December 2026:

- **iPhone 6.9":** 1320×2868, for example an iPhone 17 or 18 Pro Max.
- **iPad 13":** 2064×2752, for example an iPad Pro 13-inch (M5).

## Files

- **`seed.json`:** each photo's file, album (`null` means unsorted), capture date and download URL. The app reads it through `ScreenshotSeeder` (DEBUG, simulator only).
- **`download.py`:** fetches any missing photos.
- **`CREDITS.md`:** the source and license of each photo.
