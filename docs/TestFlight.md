# Meme Vault TestFlight checklist

For sorting, prepare two regular albums (one with several photos), several unfiled photos and a short video. **Use disposable media only.** [iCloud Photos syncs deletions across devices](https://support.apple.com/en-us/104967). Start with an empty Trash in Meme Vault. Record build, device, OS, approximate library size and pass/fail/untested per check. Report steps and expected vs. actual results without private images.

## First session

- [ ] On first launch, verify the Photos prompt follows **Get Started**. Try denied and Limited Access. Both should explain the block. Use **Open Settings** to grant Full Access and return. Confirm **Unsorted** opens.
- [ ] On a fresh test device, check an empty library, then add photos without creating albums. Verify no crash or active photo actions. Create a regular album in Photos and relaunch. Confirm unfiled items now appear.
- [ ] Tap an album, check membership in Photos, then **Undo** in the same session. Verify the original queue position and album count. Repeat with **Bulk select** and several items, including the video.
- [ ] In **Contexts → +**, choose **Specific Album**, select the populated album and pick the other as destination. Save and open it. File one item, verify it stays in the source, then relaunch with **Open at Launch → Last Used**. Check the context and remaining items.
- [ ] **Skip** a sample. Check **More → Skipped** in that context, tap the sample and **Unskip**. Verify it returns once to the queue.

## Writes and recovery

- [ ] Use **Move to Trash**, then **Undo**. Check the queue and Trash count. Move two samples to Trash. Check both still exist in Photos. In **More → Trash**, cancel the system prompt for a long-press **Delete**, then again for **Empty Trash**. Both samples should remain in both places, including after relaunch.
- [ ] **Restore** one sample and verify it leaves Trash. With only the other disposable sample pending, confirm **Empty Trash**. Check Trash clears, the restored sample survives and only the confirmed item moves to Recently Deleted in Photos.
- [ ] **Partial failure.** In Unsorted, select a large batch, turn on **Multi-select albums**, choose two test albums and toggle it off to apply. During the writes, try removing one disposable destination album in Photos on another synced device. Compare each surviving membership and count with Photos. Check for a visible error on failed writes and that items with no successful destination remain available.
- [ ] **Undo after partial success.** In the same session, undo once. Verify only successful changes revert, unrelated memberships survive and no queue items duplicate. If undo fails, check for an error and compare counts with Photos before and after relaunch. Mark any failure path you couldn't trigger **untested**. A missing album alone doesn't prove a write failed.

## Scale and layout

- [ ] With thousands of items and many albums, time cold launch to first usable photo. Swipe quickly, bulk select, switch contexts and open a large album via long-press → **View Contents**. Note stalls, crashes, stale counts or mismatched thumbnails.
- [ ] With optimized iCloud storage, try an uncached item offline. Check that other local photos remain usable. Reconnect and tap **Retry** if offered. Verify the correct image loads and filing it updates Photos.
- [ ] With VoiceOver, navigate onboarding, select photos and albums, undo and restore. Check labels, selection state, focus and error announcements. Repeat at the largest Dynamic Type size with Reduce Motion enabled. Flag clipped controls or distracting movement.
- [ ] On iPad, rotate and resize from full screen to a narrow window during bulk selection and context editing. Verify selection persists, grids reflow, and controls, sheets and **Save** stay reachable with the keyboard open.
