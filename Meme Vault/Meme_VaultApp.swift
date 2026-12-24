//
//  Meme_VaultApp.swift
//  Meme Vault
//
//  Created by Elaine Lyons on 5/4/26.
//

import SwiftUI
import SwiftData

@main
struct Meme_VaultApp: App {
    @State private var modelContainer: ModelContainer?

    init() {
        #if DEBUG
        ScreenshotSeeder.runIfRequested()
        #endif
        _modelContainer = State(initialValue: LocalStore.open())
    }

    var body: some Scene {
        WindowGroup {
            if let modelContainer {
                RootView()
                    .environment(PhotoLibrary.shared)
                    .modelContainer(modelContainer)
            } else {
                StorageRecoveryView(title: "Can’t Open Camera Collie") {
                    modelContainer = LocalStore.open()
                }
            }
        }
    }
}

struct StorageRecoveryView: View {
    let title: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("Camera Collie couldn’t access its saved data. Check that your device has free storage, then try again. Keep the app installed to preserve your data.")
        } actions: {
            Button("Try Again", action: retry)
                .buttonStyle(.borderedProminent)
        }
    }
}
