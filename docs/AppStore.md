# Meme Vault for the App Store (English, US)

Copy only the text inside each block. Counts include spaces, commas and internal line breaks. Limits checked December 23, 2026 against Apple's [app information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/) and [platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/). Recheck UTF-8 byte counts when localizing keywords and review notes.

## Subtitle (23/30 characters)

```text
Sort photos into albums
```

## Promotional text (126/170 characters)

```text
Turn a few spare minutes into a tidier camera roll. Select your favorite pet photos and add them all to an album with one tap.
```

## Description (927/4,000 characters)

```text
Give your favorite memes, vacation shots and screenshots a home in the albums you already use in Photos.

Open Unsorted to find photos you haven't added to an album yet. Swipe to a photo and tap an album to file it. The next photo appears, ready to sort.

Sort at your own pace
- Select several photos for one album or add a single photo to several albums.
- Undo a filing mistake while you sort.
- Skip a photo and come back to it later under Skipped.

Focus on one project
Create a context to sort from a specific album into a few others. For example, start with a trip album and pick out photos for Food and Hikes. The originals stay in your trip album.

Review before deleting
Choose Move to Trash to set photos aside in Meme Vault. Review them there and restore any you want to keep before emptying Trash.

Meme Vault needs Full Access to Photos to check album membership and save your changes. No app account is required.
```

## Keywords (90/100 bytes)

```text
organizer,camera roll,screenshots,library,cleanup,batch,swipe,declutter,unsorted,favorites
```

## App Review notes (1,125/4,000 bytes)

```text
No sign-in or demo account is required. Meme Vault uses PhotoKit to check which items are already in regular user albums and to update those albums in Photos. Limited Access exposes only selected items and doesn't provide the album list needed for sorting.

1. In Photos, create a regular album named Test. Save three disposable photos outside any album. Use a test library with only these samples if possible.
2. Launch Meme Vault. Tap Continue twice, then Get Started. Allow Full Access to Photos and dismiss the tip with Got It. If you chose Limited Access or denied access, tap Open Settings, choose Photos > Full Access and return.
3. In Unsorted, swipe to a sample and tap Test. The queue advances. Check the Test album in Photos, then return and tap Undo. The sample leaves Test and returns to the queue.
4. Tap Skip (arrow pointing to a vertical line). Open More (...) > Skipped, tap the sample and choose Unskip. Tap Done.
5. On another sample, tap Move to Trash (trash can). Open More (...) > Trash, tap the sample and choose Restore. This only clears the pending deletion. No library deletion is needed for review.
```

## Before submission

- Check the public support site for working contact information as required by Apple. [Support](../SUPPORT.md) routes reports to GitHub Issues. Confirm the developer's actual contact details separately before choosing a Support URL.
- Run the [TestFlight checklist](TestFlight.md) and prepare the [iPhone and iPad screenshots](../Tools/ScreenshotSeed/README.md).
