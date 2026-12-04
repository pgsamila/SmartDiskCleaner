//
//  SmartDiskCleanerApp.swift
//  SmartDiskCleaner
//

import SwiftUI

@main
struct SmartDiskCleanerApp: App {
    @State private var viewModel = AppStateViewModel()

    var body: some Scene {
        WindowGroup(AppConfig.appName) {
            MainContainerView(viewModel: viewModel)
        }
        .defaultSize(
            width: AppConfig.defaultWindowWidth,
            height: AppConfig.defaultWindowHeight
        )
        .windowResizability(.contentMinSize)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About \(AppConfig.appName)") {
                    viewModel.openAbout()
                }
            }

            CommandMenu("Scan") {
                Button("Quick Scan") {
                    viewModel.startQuickScan()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(viewModel.isScanning || viewModel.isCleaning)

                Button("Custom / Manual Scan…") {
                    viewModel.showManualScanPicker = true
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(viewModel.isScanning || viewModel.isCleaning)

                Divider()

                Button("Open macOS Bin") {
                    viewModel.openMacOSBin()
                }
            }

            CommandGroup(replacing: .help) {
                Button("SmartDisk Cleaner Help & FAQ") {
                    viewModel.showHelpSheet = true
                }
                .keyboardShortcut("?", modifiers: .command)
            }
        }

        Settings {
            SmartDiskSettingsView(viewModel: viewModel, isPresentedAsSheet: false)
        }
    }
}
