import SwiftUI
import AppKit

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppPerfTracker.shared.start("App Launch Total")
        setupSignalHandlers()
        _ = OrivoUpdater.shared
        
        AppPerfTracker.shared.start("MenuBar Setup")
        MenuBarController.shared.setupMenuBar()
        AppPerfTracker.shared.stop("MenuBar Setup")
        
        MenuBarController.shared.onOpenDashboard = {
            self.showMainWindow()
        }
        
        // Show window and promote to regular app (shows in Dock) on startup
        self.showMainWindow()
        
        // Listen to window close events to return Orivo to background agent mode (hides from Dock)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowWillClose),
            name: NSWindow.willCloseNotification,
            object: nil
        )
        
        // Start Lampa auto-configuration server and native FlareSolverr
        AppPerfTracker.shared.start("Config Server Start")
        ConfigServer.shared.start()
        AppPerfTracker.shared.stop("Config Server Start")
        
        if SettingsManager.shared.settings.useInternalSolver {
            AppPerfTracker.shared.start("FlareSolverr Server Start")
            SolverServer.shared.start()
            AppPerfTracker.shared.stop("FlareSolverr Server Start")
        }
        
        let hasTorr = ServiceManager.shared.service(id: "torrserver").map { ServiceManager.shared.isBinaryInstalled(service: $0) } ?? false
        let hasJackett = ServiceManager.shared.service(id: "jackett").map { ServiceManager.shared.isBinaryInstalled(service: $0) } ?? false
        if hasTorr && hasJackett {
            AppPerfTracker.shared.start("Auto-start Services Launch")
            ServiceManager.shared.startAllAutoStartServices()
            Watchdog.shared.startMonitoring()
            AppPerfTracker.shared.stop("Auto-start Services Launch")
        }
        AppPerfTracker.shared.stop("App Launch Total")
    }
    
    private func setupSignalHandlers() {
        let sigtermHandler: @convention(c) (Int32) -> Void = { sig in
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
        signal(SIGTERM, sigtermHandler)
        signal(SIGINT, sigtermHandler)
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        Watchdog.shared.stopMonitoring()
        ConfigServer.shared.stop()
        SolverServer.shared.stop()
        ProcessSupervisor.shared.killAllSync()
        SettingsManager.shared.flush()
        LibraryManager.flushIfLoaded()
        LogManager.shared.closeAllHandles()
    }
    
    private func showMainWindow() {
        // Promote to regular application (shows in Dock)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        
        let openLib = SettingsManager.shared.settings.openLibraryOnLaunch
        let targetTitle = openLib ? "Library" : "Orivo"
        
        for window in NSApp.windows {
            if window.title == targetTitle {
                window.makeKeyAndOrderFront(nil)
                return
            }
        }
        
        // If target window not found, open it via notification triggers
        if openLib {
            NotificationCenter.default.post(name: NSNotification.Name("OpenLibraryWindow"), object: nil)
        } else {
            NotificationCenter.default.post(name: NSNotification.Name("OpenMainWindow"), object: nil)
        }
    }
    
    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window.title == "Orivo" || window.title == "Library" {
            // Check if there are any other visible main windows, excluding the one currently closing
            let otherVisible = NSApp.windows.filter { $0 !== window && $0.isVisible && ($0.title == "Orivo" || $0.title == "Library") }
            if otherVisible.isEmpty {
                let quitOnClose = SettingsManager.shared.settings.quitOnClose
                if quitOnClose {
                    NSApp.terminate(nil)
                } else {
                    // Demote to background agent (hides from Dock, stays in MenuBar)
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }
    }
}

@main
struct OrivoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    @State private var isOnboardingCompleted: Bool = {
        AppPerfTracker.shared.start("Onboarding Status Check")
        let serviceManager = ServiceManager.shared
        let hasTorr = serviceManager.service(id: "torrserver").map { serviceManager.isBinaryInstalled(service: $0) } ?? false
        let hasJackett = serviceManager.service(id: "jackett").map { serviceManager.isBinaryInstalled(service: $0) } ?? false
        AppPerfTracker.shared.stop("Onboarding Status Check")
        return hasTorr && hasJackett
    }()
    
    @State private var showSettings = false
    @State private var activeLogServiceId: String? = nil
    
    var body: some Scene {
        Window("Orivo", id: "MainWindow") {
            MainViewWrapper(
                isOnboardingCompleted: $isOnboardingCompleted,
                showSettings: $showSettings,
                activeLogServiceId: $activeLogServiceId
            )
            .preferredColorScheme(.dark)
            .frame(width: isOnboardingCompleted ? 340 : 500, height: isOnboardingCompleted ? 400 : 420)
            .background(OrivoTheme.bgWindow)
            .ignoresSafeArea()
        }
        .windowStyle(HiddenTitleBarWindowStyle())
        .windowResizability(.contentSize)
        
        Window("Library", id: "LibraryWindow") {
            LibraryWindowView()
                .preferredColorScheme(.dark)
                .frame(minWidth: 1024, minHeight: 700)
                .ignoresSafeArea()
        }
        .windowStyle(HiddenTitleBarWindowStyle())
    }
}

struct MainViewWrapper: View {
    @Binding var isOnboardingCompleted: Bool
    @Binding var showSettings: Bool
    @Binding var activeLogServiceId: String?
    
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        mainView
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenMainWindow"))) { _ in
                openWindow(id: "MainWindow")
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenLibraryWindow"))) { _ in
                openWindow(id: "LibraryWindow")
            }
            .onAppear {
                if isOnboardingCompleted && SettingsManager.shared.settings.openLibraryOnLaunch {
                    openWindow(id: "LibraryWindow")
                    dismiss()
                }
            }
            .onChange(of: isOnboardingCompleted) { completed in
                if completed && SettingsManager.shared.settings.openLibraryOnLaunch {
                    openWindow(id: "LibraryWindow")
                    dismiss()
                }
            }
    }
    
    @ViewBuilder
    private var mainView: some View {
        if !isOnboardingCompleted {
            OnboardingView(onboardingCompleted: $isOnboardingCompleted)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .move(edge: .trailing)),
                    removal: .opacity.combined(with: .move(edge: .leading))
                ))
        } else {
            ZStack {
                if showSettings {
                    SettingsView(showSettings: $showSettings)
                        .transition(.move(edge: .trailing))
                } else {
                    DashboardView(showSettings: $showSettings, activeLogServiceId: $activeLogServiceId)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: showSettings)
        }
    }
}

struct LibraryWindowView: View {
    @StateObject private var appState = AppStateManager.shared
    @Environment(\.openWindow) private var openWindow
    
    var body: some View {
        ZStack {
            MainCatalogView()
                .ignoresSafeArea()
            
            if let player = appState.activePlayer {
                PlayerView(player: player, url: appState.activePlayerURL, title: appState.activePlayerTitle, onClose: {
                    appState.closePlayer()
                })
                .id(ObjectIdentifier(player))
                .transition(.opacity)
                .ignoresSafeArea()
            }
            
            // HUD Toast Notification Overlay
            if let hudMessage = appState.hudMessage {
                VStack {
                    HStack {
                        Spacer()
                        HStack(spacing: 8) {
                            Image(systemName: appState.hudIsSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundColor(appState.hudIsSuccess ? Color.green : Color.red)
                                .font(.system(size: 14, weight: .bold))
                            
                            Text(hudMessage)
                                .foregroundColor(.white)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 20)
                                .fill(Color.black.opacity(0.85))
                                .shadow(color: Color.black.opacity(0.3), radius: 10, x: 0, y: 5)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 20)
                                .stroke(appState.hudIsSuccess ? Color.green.opacity(0.2) : Color.red.opacity(0.2), lineWidth: 1)
                        )
                        .padding(.top, 24)
                        .padding(.trailing, 24)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Spacer()
                }
                .ignoresSafeArea()
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: appState.hudMessage)
                .zIndex(999) // Force overlay on top of player
            }
        }
        .sheet(item: $appState.kinoriumRatingTarget) { target in
            KinoriumRatingModalView(target: target)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenLibraryWindow"))) { _ in
            openWindow(id: "LibraryWindow")
        }
    }
}
