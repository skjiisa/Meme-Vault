# Camera Collie TestFlight checklist

**Use disposable media only.** [iCloud Photos syncs deletions across devices](https://support.apple.com/en-us/104967). Start with an empty Trash in Camera Collie. Record build, device, OS, approximate library size and pass/fail/untested per check. Report steps and expected vs. actual results without private images.

## First session

- [ ] On first launch, verify the Photos prompt follows **Get Started**. Try denied and Limited Access. Both should explain the block. Use **Open Settings** to grant Full Access and return. Confirm **Unsorted** opens.
- [ ] With no photos or regular albums, expect **No Photos in Library**. Add samples in Photos without creating albums. Tap **Refresh** and expect **Create Your First Album**. Verify the sorting tip stays hidden.
- [ ] Tap **Create Album**. Check that a blank name disables **Create** and **Cancel** leaves Photos unchanged. Try again with a name. Verify the album appears in Photos and sorting starts without a relaunch. Dismiss the tip, file all the samples and check for **All Sorted!**.

## Sorting

Prepare two regular albums (one with several photos), several unfiled photos and a short video. Relaunch Camera Collie.

- [ ] Tap an album, check membership in Photos, then **Undo** in the same session. Verify the original queue position and album count. Repeat with **Bulk select** and several items, including the video.
- [ ] In **Contexts → +**, choose **Specific Album**, select the populated album and pick the other as destination. Save and open it. File one item, verify it stays in the source, then relaunch with **Open at Launch → Last Used**. Check the context and remaining items.
- [ ] **Skip** a sample. Check **More → Skipped** in that context, tap the sample and **Unskip**. Verify it returns once to the queue.

## Writes and recovery

- [ ] Use **Move to Trash**, then **Undo**. Check the queue and Trash count. Move two samples to Trash. Check both still exist in Photos. In **More → Trash**, cancel the system prompt for a long-press **Delete**, then again for **Empty Trash**. Both samples should remain in both places, including after relaunch.
- [ ] **Restore** one sample and verify it leaves Trash. With only the other disposable sample pending, confirm **Empty Trash**. Check Trash clears, the restored sample survives and only the confirmed item moves to Recently Deleted in Photos.
- [ ] **Partial failure.** In Unsorted, select a large batch, turn on **Multi-select albums**, and choose two disposable albums. Remove one test album in Photos on another synced device and let the change sync. Toggle **Multi-select albums** off to apply. Verify a visible error, successful memberships and counts in Photos, and that incomplete items stay selected for retry.
- [ ] **Undo after partial success.** In the same session, undo once. Verify only successful changes revert, unrelated memberships survive and no queue items duplicate. If undo fails, check for an error, tap **Undo** again and verify only failed changes retry. Compare counts with Photos after relaunch. Mark any failure path you couldn't trigger **untested**.

## Scale and layout

- [ ] With thousands of items and many albums, time cold launch to first usable photo. Swipe quickly, bulk select, switch contexts and open a large album via long-press → **View Contents**. Note stalls, crashes, stale counts or mismatched thumbnails.
- [ ] With optimized iCloud storage, try an uncached item offline. Check that other local photos remain usable. Reconnect and tap **Retry** if offered. Verify the correct image loads and filing it updates Photos.
- [ ] With VoiceOver, navigate onboarding, select photos and albums, undo and restore. Check labels, selection state, focus and error announcements. Repeat at the largest Dynamic Type size with Reduce Motion enabled. Flag clipped controls or distracting movement.
- [ ] On iPad, rotate and resize from full screen to a narrow window during bulk selection and context editing. Verify selection persists, grids reflow, and controls, sheets and **Save** stay reachable with the keyboard open.
