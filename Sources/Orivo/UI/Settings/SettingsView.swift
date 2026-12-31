import SwiftUI

public struct SettingsView: View {
    @StateObject var settingsManager = SettingsManager.shared
    @StateObject var serviceManager = ServiceManager.shared
    @StateObject var loc = LocalizationManager.shared
    @StateObject var updater = OrivoUpdater.shared
    @Binding var showSettings: Bool
    
    @AppStorage("showOnlinePlayback") var showOnlineButton = false
    @AppStorage("catalogInterfaceMode") var catalogInterfaceMode: String = "lampa"
    
    @State var activeCategory: SettingsCategory
    let openKinorium: Bool
    @State var showingAdvanced = false
    @State var showingParserSettings = false
    @State var showingExternalSettings = false
    @State var selectedLogServiceId: String? = nil
    
    // CUB Pairing state
    @State var cubPairingCode: String = ""
    @State var cubPairingStatusText: String = ""
    @State var isPollingCUB = false
    
    // Trakt Pairing state
    @State var traktPairingCode: String = ""
    @State var traktPairingStatusText: String = ""
    @State var isPollingTrakt = false
    
    @ObservedObject var kinorium = KinoriumClient.shared
    @State var kinoriumInputEmail = ""
    @State var kinoriumInputPassword = ""
    @State var kinoriumStatusText = ""
    @State var isLoggingInKinorium = false
    @StateObject var appleLogin = KinoriumAppleLogin()
    @State var showingKinoriumLoginSheet = false
    @State var kinoriumLoginURL: URL? = nil
    
    @State var indexers: [JackettIndexer] = []
    @State var isLoadingIndexers = false
    
    public init(showSettings: Binding<Bool>, openKinorium: Bool = false) {
        self.openKinorium = openKinorium
        self._activeCategory = State(initialValue: openKinorium ? .sync : .general)
        self._showSettings = showSettings
    }
    
    enum SettingsCategory: String, CaseIterable, Identifiable {
        case general = "general"
        case parser = "parser"
        case components = "components"
        case sync = "sync"
        case external = "external"
        
        var id: String { self.rawValue }
        
        @MainActor
        func title(loc: LocalizationManager) -> String {
            switch self {
            case .general:
                return loc.tr("general")
            case .parser:
                return loc.currentLanguage == "ru" ? "Парсер и Jackett" : "Parser & Jackett"
            case .components:
                return loc.tr("components")
            case .sync:
                return loc.currentLanguage == "ru" ? "Синхронизация" : "Synchronization"
            case .external:
                return loc.currentLanguage == "ru" ? "Внешние сервера" : "External Servers"
            }
        }
        
        var icon: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .parser: return "network"
            case .components: return "cpu"
            case .sync: return "arrow.triangle.2.circlepath"
            case .external: return "server.rack"
            }
        }
    }
    
    public var body: some View {
        GeometryReader { geo in
            if geo.size.width >= 600 {
                // Wide, spacious, macOS native-style settings pane
                largeTwoPaneLayout
            } else {
                // Original compact settings list for small window dashboard
                compactSettingsView
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let error = settingsManager.storageError {
                Text(error).foregroundStyle(.red).padding()
            }
        }
        .sheet(isPresented: $showingKinoriumLoginSheet) {
            if let url = kinoriumLoginURL {
                KinoriumLoginSheet(url: url) { result in
                    showingKinoriumLoginSheet = false
                    
                    switch result {
                    case .cookie(let cookiesString, let cookies):
                        let extractedEmail = cookies.first(where: { 
                            let name = $0.name.lowercased()
                            return name.contains("mail") || name.contains("login") || name.contains("user") || name.contains("name")
                        })?.value ?? "OAuth Profile"
                        
                        performKinoriumLogin {
                            try await kinorium.loginWithCookies(cookiesString, email: extractedEmail)
                        }
                    case .deepLink(let rawURL, let parameters):
                        let isGoogle = rawURL.contains("type=google")
                        let email = isGoogle 
                            ? (parameters["email"] ?? "") 
                            : (parameters["access_token[email]"] ?? "Apple OAuth Profile")
                        let token = isGoogle 
                            ? (parameters["access_token"] ?? "") 
                            : (parameters["access_token[id]"] ?? "")
                        let secret = parameters["secret"] ?? ""
                        
                        performKinoriumLogin {
                            if isGoogle {
                                try await kinorium.authenticateWithGoogle(accessToken: token, email: email, secret: secret)
                            } else {
                                try await kinorium.authenticateWithApple(accessTokenID: token, email: email, secret: secret)
                            }
                        }
                    }
                } onCancel: {
                    showingKinoriumLoginSheet = false
                }
            }
        }
    }
    
    // MARK: - Large Two-Pane Layout
    var largeTwoPaneLayout: some View {
        HStack(spacing: 0) {
            // Sidebar Navigation Pane
            VStack(alignment: .leading, spacing: 0) {
                Text(loc.tr("settings"))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                    .padding(.bottom, 18)
                
                ForEach(SettingsCategory.allCases) { category in
                    SidebarButton(
                        title: category.title(loc: loc),
                        icon: category.icon,
                        isSelected: activeCategory == category && selectedLogServiceId == nil
                    ) {
                        selectedLogServiceId = nil
                        activeCategory = category
                    }
                }

                Spacer()
            }
            .frame(width: 220)
            .background(Color.white.opacity(0.02))
            
            Divider()
                .background(Color.white.opacity(0.1))
            
            // Details Pane Content area
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                    .ignoresSafeArea()
                
                if let serviceId = selectedLogServiceId {
                    // Logs view inside details pane
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Button(action: { selectedLogServiceId = nil }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "chevron.left")
                                    Text("Назад к службам")
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.blue)
                            }
                            .buttonStyle(PlainButtonStyle())
                            
                            Spacer()
                            
                            Button(action: triggerClearLogs) {
                                Text(loc.tr("clear"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.blue)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        .padding(.bottom, 4)
                        
                        LogConsoleView(serviceId: serviceId, activeLogServiceId: $selectedLogServiceId)
                    }
                    .padding(24)
                    .transition(.move(edge: .trailing))
                } else {
                    ScrollViewReader { reader in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 20) {
                                Text(activeCategory.title(loc: loc))
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                    .padding(.bottom, 8)

                                switch activeCategory {
                                case .general:
                                    largeGeneralCategory
                                case .parser:
                                    largeParserCategory
                                case .components:
                                    largeComponentsCategory
                                case .sync:
                                    largeSyncCategory
                                case .external:
                                    largeExternalCategory
                                }
                            }
                            .padding(24)
                        }
                        .onAppear {
                            if openKinorium {
                                reader.scrollTo("kinorium", anchor: .top)
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .preferredColorScheme(.dark)
    }
    
    // MARK: - Category Sections
    @ViewBuilder
    var largeGeneralCategory: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Box 1: Startup & Window policies
            VStack(alignment: .leading, spacing: 12) {
                Text("Запуск и закрытие")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.4))
                
                Toggle(loc.tr("launch_login"), isOn: Binding(
                    get: { settingsManager.settings.launchAtLogin },
                    set: { settingsManager.updateSetting(\.launchAtLogin, value: $0) }
                ))
                .toggleStyle(CheckboxToggleStyle())
                
                Toggle(loc.tr("open_library_launch"), isOn: Binding(
                    get: { settingsManager.settings.openLibraryOnLaunch },
                    set: { settingsManager.updateSetting(\.openLibraryOnLaunch, value: $0) }
                ))
                .toggleStyle(CheckboxToggleStyle())
                
                Toggle(loc.tr("quit_on_close"), isOn: Binding(
                    get: { settingsManager.settings.quitOnClose },
                    set: { settingsManager.updateSetting(\.quitOnClose, value: $0) }
                ))
                .toggleStyle(CheckboxToggleStyle())
            }
            .padding(16)
            .background(Color.white.opacity(0.04))
            .cornerRadius(12)
            
            // Box 2: Interface config
            VStack(alignment: .leading, spacing: 14) {
                Text("Язык и интерфейс")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.4))
                
                HStack {
                    Text(loc.tr("language"))
                        .foregroundColor(.white.opacity(0.8))
                    Spacer()
                    Picker("", selection: $loc.currentLanguage) {
                        Text(loc.tr("english")).tag("en")
                        Text(loc.tr("russian")).tag("ru")
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .frame(width: 140)
                }
                
                Divider()
                    .background(Color.white.opacity(0.08))
                
                HStack {
                    Text(loc.currentLanguage == "ru" ? "Интерфейс каталога" : "Catalog Interface")
                        .foregroundColor(.white.opacity(0.8))
                    Spacer()
                    Picker("", selection: $catalogInterfaceMode) {
                        Text(loc.currentLanguage == "ru" ? "Нативный" : "Native").tag("native")
                        Text("Lampa Web").tag("lampa")
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .frame(width: 160)
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.04))
            .cornerRadius(12)
        }
        .font(.system(size: 13))
    }
    
    func loadIndexers() {
        isLoadingIndexers = true
        Task {
            do {
                self.indexers = try await JackettClient.shared.fetchIndexers()
            } catch {
                print("Failed to load indexers: \(error.localizedDescription)")
            }
            isLoadingIndexers = false
        }
    }
    
    func handleBackAction() {
        if selectedLogServiceId != nil {
            selectedLogServiceId = nil
        } else if showingParserSettings {
            showingParserSettings = false
        } else if showingExternalSettings {
            showingExternalSettings = false
        } else if showingAdvanced {
            showingAdvanced = false
        } else {
            showSettings = false
        }
    }
    
    func triggerClearLogs() {
        if let serviceId = selectedLogServiceId {
            NotificationCenter.default.post(name: NSNotification.Name("ClearLogs"), object: serviceId)
        }
    }
    
    func openServiceWebUI(serviceId: String) {
        let port = serviceId == "torrserver" ? ServiceManager.shared.resolvedTorrServerPort : ServiceManager.shared.resolvedJackettPort
        if let url = URL(string: "http://127.0.0.1:\(port)/") {
            NSWorkspace.shared.open(url)
        }
    }
}
