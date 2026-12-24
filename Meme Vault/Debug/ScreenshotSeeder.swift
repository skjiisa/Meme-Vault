//
//  ScreenshotSeeder.swift
//  Meme Vault
//
//  DEBUG + simulator only. Fills an empty simulator photo library with a
//  prepared set of images, albums and capture dates, e.g. for App Store
//  screenshots. Launch with `SIMCTL_CHILD_MV_SEED_MANIFEST=<path to seed.json>`;
//  the app imports everything and then exits.
//
//  Manifest: {"photos": [{"file": "a.jpg", "album": "Pets" | null,
//                         "date": "2026-06-01T10:00:00Z"}, ...]}
//  `file` is relative to the manifest's directory. Albums are created (by
//  title) if they don't exist, in first-appearance order. Start from an empty
//  library (see the note in `seed`), or existing photos will show as unsorted.
//

#if DEBUG
import Foundation
import Photos

enum ScreenshotSeeder {
    private struct Manifest: Decodable {
        struct Photo: Decodable {
            let file: String
            let album: String?
            let date: Date
        }
        let photos: [Photo]
    }

    /// Runs the seed and exits the process if `MV_SEED_MANIFEST` is set.
    static func runIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard env["SIMULATOR_DEVICE_NAME"] != nil,
              let path = env["MV_SEED_MANIFEST"] else { return }
        Thread.detachNewThread {
            do {
                try seed(manifestURL: URL(fileURLWithPath: path))
                print("ScreenshotSeeder: done")
                exit(0)
            } catch {
                print("ScreenshotSeeder: failed: \(error)")
                exit(1)
            }
        }
    }

    private static func seed(manifestURL: URL) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(Manifest.self, from: Data(contentsOf: manifestURL))
        let baseURL = manifestURL.deletingLastPathComponent()

        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized else {
            throw NSError(domain: "ScreenshotSeeder", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Photos access is \(status.rawValue); run `simctl privacy <udid> grant photos app.lyons.Meme-Vault` first"
            ])
        }

        // Hiding or deleting existing photos needs a system prompt, so the
        // library is expected to be empty: wipe `data/Media/{DCIM,PhotoData}`
        // with the simulator shut down to drop its stock photos.
        let existing = PHAsset.fetchAssets(with: nil).count
        if existing > 0 {
            print("ScreenshotSeeder: warning: library already has \(existing) assets; they'll show as unsorted")
        }

        // Albums, created in manifest order so their creation order is stable.
        var albums: [String: PHAssetCollection] = [:]
        var albumOrder: [String] = []
        for title in manifest.photos.compactMap(\.album) where !albumOrder.contains(title) {
            albumOrder.append(title)
        }
        for title in albumOrder {
            let opts = PHFetchOptions()
            opts.predicate = NSPredicate(format: "title == %@", title)
            if let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: opts).firstObject {
                albums[title] = existing
                continue
            }
            var placeholderID: String?
            try PHPhotoLibrary.shared().performChangesAndWait {
                placeholderID = PHAssetCollectionChangeRequest
                    .creationRequestForAssetCollection(withTitle: title)
                    .placeholderForCreatedAssetCollection.localIdentifier
            }
            if let id = placeholderID {
                albums[title] = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
            }
        }

        // Photos, one change block each so a bad file doesn't sink the batch.
        for photo in manifest.photos {
            let fileURL = baseURL.appendingPathComponent(photo.file)
            try PHPhotoLibrary.shared().performChangesAndWait {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = fileURL.lastPathComponent
                request.addResource(with: .photo, fileURL: fileURL, options: options)
                request.creationDate = photo.date
                if let title = photo.album,
                   let album = albums[title],
                   let placeholder = request.placeholderForCreatedAsset {
                    PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
                }
            }
            print("ScreenshotSeeder: imported \(photo.file) -> \(photo.album ?? "unsorted")")
        }
    }
}
#endif
