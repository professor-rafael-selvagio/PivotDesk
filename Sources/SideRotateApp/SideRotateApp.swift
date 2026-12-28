import AppKit
import SwiftUI
import SideRotateCore

final class SideRotateAppDelegate: NSObject, NSApplicationDelegate {
    weak var viewModel: SideRotateViewModel?
    private var sleepObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.viewModel?.cleanupForTermination()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }

        MainActor.assumeIsolated {
            viewModel?.cleanupForTermination()
        }
    }
}

@main
struct SideRotateApp: App {
    @NSApplicationDelegateAdaptor(SideRotateAppDelegate.self) private var appDelegate
    @StateObject private var viewModel = SideRotateViewModel()

    var body: some Scene {
        WindowGroup("PivotDesk") {
            MainView(viewModel: viewModel)
                .onAppear {
                    appDelegate.viewModel = viewModel
                    Task {
                        await viewModel.performInitialUpdateCheckIfNeeded()
                    }
                }
        }
        .windowStyle(.titleBar)
        .windowResizability(.contentSize)
        .defaultSize(width: 460, height: 590)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Verificar Atualizações…") {
                    Task {
                        await viewModel.checkForUpdates()
                    }
                }
            }
            CommandGroup(after: .toolbar) {
                Button("Atualizar Telas") {
                    viewModel.refreshDisplays()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}
