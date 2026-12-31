import SwiftUI

public enum CatalogTab: String, CaseIterable, Identifiable {
    case search = "Поиск"
    case trending = "Главная"
    case movies = "Фильмы"
    case tvShows = "Сериалы"
    case history = "История"
    case favorites = "Избранное"
    case kinoriumWatchlist = "Буду смотреть"
    case settings = "Настройки"
    
    public var id: String { self.rawValue }
    
    public var icon: String {
        switch self {
        case .search: return "magnifyingglass"
        case .trending: return "house"
        case .movies: return "film"
        case .tvShows: return "tv"
        case .history: return "clock"
        case .favorites: return "star"
        case .kinoriumWatchlist: return "bookmark"
        case .settings: return "gearshape"
        }
    }
}

public struct MainCatalogView: View {
    @State private var selectedTab: CatalogTab = .trending
    @State private var searchQuery: String = ""
    @State private var searchResults: [TMDBMedia] = []
    @State private var isSearching: Bool = false
    
    // Catalog feeds
    @State private var trendingMovies: [TMDBMedia] = []
    @State private var trendingTVShows: [TMDBMedia] = []
    @State private var popularMovies: [TMDBMedia] = []
    @State private var popularTVShows: [TMDBMedia] = []
    
    // Additional feeds
    @State private var trendingTodayMovies: [TMDBMedia] = []
    @State private var topRatedMovies: [TMDBMedia] = []
    @State private var topRatedTVShows: [TMDBMedia] = []
    
    // Genre feeds
    @State private var comedyMovies: [TMDBMedia] = []
    @State private var thrillerMovies: [TMDBMedia] = []
    @State private var scifiMovies: [TMDBMedia] = []
    @State private var familyMovies: [TMDBMedia] = []
    @State private var historyMovies: [TMDBMedia] = []
    @State private var crimeMovies: [TMDBMedia] = []
    
    @State private var selectedMedia: TMDBMedia? = nil
    @State private var isLoading: Bool = false
    @State private var errorMessage: String? = nil
    @State private var kinoriumWatchlist: [KinoriumWatchItem] = []
    @State private var kinoriumWatchlistError: String? = nil
    @State private var isLoadingKinoriumWatchlist = true
    @State private var watchlistUpdatedAt: Date?
    @State private var watchlistRequestID = UUID()
    @State private var openKinoriumSettings = false
    @ObservedObject private var kinorium = KinoriumClient.shared
    
    @StateObject private var library = LibraryManager.shared
    @AppStorage("catalogInterfaceMode") private var catalogInterfaceMode: String = "lampa"
    @AppStorage("cardTransitionStyle") private var cardTransitionStyle: String = "native"
    @State private var showOrivoAccountAlert = false
    
    // Lampa owns one web view shared by its catalog tabs.
    @State private var searchTask: Task<Void, Never>?
    @State private var matchTask: Task<Void, Never>?
    @State private var searchError: String?
    @State private var retry = 0

    private var usesLampa: Bool {
        catalogInterfaceMode == "lampa" && [.trending, .movies, .tvShows, .search].contains(selectedTab)
    }

    private var pageID: String { usesLampa ? "lampa" : selectedTab.id }

    public init() {}

    public var body: some View {
        ZStack {
            HStack(spacing: 0) {
            // Apple TV-Style Vibrancy Sidebar
            VStack(alignment: .leading, spacing: 0) {
                // Spacer for window control buttons (traffic lights)
                Spacer().frame(height: 52)
                
                // Group 1: General Navigation
                VStack(alignment: .leading, spacing: 0) {
                    sidebarItem(for: .search)
                    sidebarItem(for: .trending)
                    sidebarItem(for: .movies)
                    sidebarItem(for: .tvShows)
                }
                .padding(.bottom, 20)
                
                // Group 2: Library (Медиатека)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Медиатека")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.3))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 8)
                    
                    sidebarItem(for: .history)
                    sidebarItem(for: .favorites)
                    sidebarItem(for: .kinoriumWatchlist)
                }
                .padding(.bottom, 20)
                
                // Group 3: Settings
                VStack(alignment: .leading, spacing: 0) {
                    Text("Система")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.3))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 8)
                    
                    sidebarItem(for: .settings)
                }
                
                Spacer()
                
                // Apple Account - Profile Row
                Button(action: {
                    showOrivoAccountAlert = true
                }) {
                    HStack(spacing: 10) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 24))
                            .foregroundColor(.white.opacity(0.5))
                        
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Orivo Account")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundColor(.white)
                            Text("Облачные функции (Скоро)")
                                .font(.system(size: 9))
                                .foregroundColor(.white.opacity(0.4))
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.04))
                    .cornerRadius(8)
                }
                .buttonStyle(PlainButtonStyle())
                .padding(.horizontal, 12)
                .padding(.bottom, 20)
            }
            .frame(width: 200)
            .background(
                VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
            )
            
            Divider()
                .background(Color.white.opacity(0.1))
            
            // Main Content Area
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                    .ignoresSafeArea()
                
                ZStack {
                    if usesLampa {
                        LibraryWebView()
                            .ignoresSafeArea()
                    } else {
                        nativePage
                    }
                }
                .id(pageID)
                .transition(.opacity)
                .zIndex(1)

                // Loading Overlay (Only visible in native mode)
                if isLoading && catalogInterfaceMode == "native" {
                    Color.black.opacity(0.4)
                        .ignoresSafeArea()
                        .zIndex(2)
                    ProgressView()
                        .scaleEffect(1.2)
                        .zIndex(3)
                }
            }
            .animation(.easeInOut(duration: 0.32), value: pageID)
            .safeAreaInset(edge: .bottom) {
                if let errorMessage, !usesLampa, [.trending, .movies, .tvShows].contains(selectedTab) {
                    HStack {
                        Text(errorMessage)
                        Button("Повторить") { retry += 1 }
                    }.padding()
                }
            }
        }
        
        if let media = selectedMedia {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .transition(.opacity)
                // Keep the dimming layer above the catalog until its fade finishes.
                .zIndex(1)
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        selectedMedia = nil
                    }
                }
            
            MovieDetailView(media: media, onClose: {
                withAnimation(.easeInOut(duration: 0.3)) {
                    selectedMedia = nil
                }
            })
            .frame(width: 800, height: 600)
            .background(Color(nsColor: .windowBackgroundColor))
            .cornerRadius(16)
            .shadow(radius: 20)
            .transition(.asymmetric(
                insertion: .move(edge: .bottom).combined(with: .opacity),
                removal: .opacity
            ))
            .zIndex(100)
        }
        }
        .animation(.easeInOut(duration: 0.3), value: selectedMedia != nil)
        .frame(minWidth: 850, minHeight: 600)
        .onChange(of: selectedMedia) { media in
            if let media = media {
                PreloadTracker.shared.start(for: media.libraryKey)
            }
        }
        .alert("Orivo Account", isPresented: $showOrivoAccountAlert) {
            Button("ОК", role: .cancel) {}
        } message: {
            Text("Авторизация для облачных функций Orivo Account будет доступна в будущих обновлениях.")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("CloseCatalogSheets"))) { _ in
            selectedMedia = nil
        }
        .onChange(of: searchQuery) { _ in
            searchTask?.cancel()
            isSearching = false
            searchResults = []
            searchError = nil
        }
        .onChange(of: selectedTab) { _ in matchTask?.cancel() }
        .onDisappear { searchTask?.cancel(); matchTask?.cancel() }
        .task(id: retry) {
            await loadFeedData()
        }
    }
    
    @ViewBuilder
    private var nativePage: some View {
        switch selectedTab {
        case .trending:
            ScrollView {
                VStack(spacing: 28) {
                    if !trendingMovies.isEmpty {
                        HeroMarqueeView(items: trendingMovies) { media in
                            selectedMedia = media
                        }
                    }

                    // Top 10 giant overlay list
                    if !trendingMovies.isEmpty {
                        RankSection(title: "Топ-10 за неделю", items: trendingMovies) { media in
                            selectedMedia = media
                        }
                        .padding(.top, 10)
                    }

                    if !trendingTodayMovies.isEmpty {
                        HorizontalSection(title: "Сейчас смотрят", items: trendingTodayMovies) { media in
                            selectedMedia = media
                        }
                    }

                    if !trendingTVShows.isEmpty {
                        HorizontalSection(title: "Сериалы в тренде", items: trendingTVShows) { media in
                            selectedMedia = media
                        }
                    }

                    if !topRatedMovies.isEmpty {
                        HorizontalSection(title: "Топ фильмов", items: topRatedMovies) { media in
                            selectedMedia = media
                        }
                    }

                    if !topRatedTVShows.isEmpty {
                        HorizontalSection(title: "Топ сериалов", items: topRatedTVShows) { media in
                            selectedMedia = media
                        }
                    }

                    if !comedyMovies.isEmpty {
                        HorizontalSection(title: "Комедии", items: comedyMovies) { media in
                            selectedMedia = media
                        }
                    }

                    if !thrillerMovies.isEmpty {
                        HorizontalSection(title: "Триллеры", items: thrillerMovies) { media in
                            selectedMedia = media
                        }
                    }

                    if !scifiMovies.isEmpty {
                        HorizontalSection(title: "Фантастика", items: scifiMovies) { media in
                            selectedMedia = media
                        }
                    }

                    if !familyMovies.isEmpty {
                        HorizontalSection(title: "Семейные фильмы", items: familyMovies) { media in
                            selectedMedia = media
                        }
                    }

                    if !historyMovies.isEmpty {
                        HorizontalSection(title: "Исторические", items: historyMovies) { media in
                            selectedMedia = media
                        }
                    }

                    if !crimeMovies.isEmpty {
                        HorizontalSection(title: "Криминал", items: crimeMovies) { media in
                            selectedMedia = media
                        }
                    }
                }
                .padding(.bottom, 32)
            }
            .ignoresSafeArea()

        case .movies:
            ScrollView {
                VStack(spacing: 28) {
                    if !popularMovies.isEmpty {
                        HeroMarqueeView(items: popularMovies) { media in
                            selectedMedia = media
                        }
                    }

                    HorizontalSection(title: "Популярные фильмы", items: popularMovies) { media in
                        selectedMedia = media
                    }
                }
                .padding(.bottom, 32)
            }
            .ignoresSafeArea()

        case .tvShows:
            ScrollView {
                VStack(spacing: 28) {
                    if !popularTVShows.isEmpty {
                        HeroMarqueeView(items: popularTVShows) { media in
                            selectedMedia = media
                        }
                    }

                    HorizontalSection(title: "Популярные сериалы", items: popularTVShows) { media in
                        selectedMedia = media
                    }
                }
                .padding(.bottom, 32)
            }
            .ignoresSafeArea()

        case .search:
            VStack(spacing: 0) {
                Spacer().frame(height: 52)

                // Search Bar Header
                HStack(spacing: 12) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.white.opacity(0.4))
                        TextField("Поиск фильмов, сериалов...", text: $searchQuery)
                            .textFieldStyle(PlainTextFieldStyle())
                            .foregroundColor(.white)
                            .font(.system(size: 14))
                            .onSubmit {
                                performSearch()
                            }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(8)

                    Button("Найти") {
                        performSearch()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(24)

                if isSearching {
                    Spacer()
                    ProgressView()
                    Spacer()
                } else if searchResults.isEmpty {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 40))
                            .foregroundColor(.white.opacity(0.3))
                        Text(searchError ?? "Введите поисковый запрос")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.white.opacity(0.5))
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 160), spacing: 16)], spacing: 20) {
                            ForEach(searchResults, id: \.libraryKey) { media in
                                MovieCard(media: media) { selected in
                                    selectedMedia = selected
                                }
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                    }
                }
            }

        case .history:
            historyView
                .padding(.top, 40)

        case .favorites:
            favoritesView
                .padding(.top, 40)

        case .kinoriumWatchlist:
            kinoriumWatchlistView
                .padding(.top, 40)

        case .settings:
            SettingsView(showSettings: .constant(true), openKinorium: openKinoriumSettings)
                .onDisappear { openKinoriumSettings = false }
                .padding(.top, 40)
        }
    }

    private func sidebarItem(for tab: CatalogTab) -> some View {
        SidebarButton(title: tab.rawValue, icon: tab.icon, isSelected: selectedTab == tab) {
            selectedTab = tab
        }
    }

    @ViewBuilder
    private var favoritesView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Избранное")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                
                let favorites = library.favorites
                if favorites.isEmpty {
                    VStack(spacing: 12) {
                        Spacer().frame(height: 100)
                        Image(systemName: "star")
                            .font(.system(size: 48))
                            .foregroundColor(.white.opacity(0.2))
                        Text("Список избранного пуст")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white.opacity(0.4))
                        Text("Добавляйте фильмы и сериалы в избранное для быстрого доступа")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.3))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 300)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 160), spacing: 16)], spacing: 20) {
                        ForEach(favorites, id: \.libraryKey) { media in
                            MovieCard(media: media) { selected in
                                selectedMedia = selected
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
        }
    }
    
    @ViewBuilder
    private var historyView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("История просмотров")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    
                    Spacer()
                    
                    if !library.history.isEmpty {
                        Button(action: {
                            library.clearHistory()
                        }) {
                            Text("Очистить")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.red.opacity(0.8))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.red.opacity(0.1))
                                .cornerRadius(6)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                
                let history = library.history
                if history.isEmpty {
                    VStack(spacing: 12) {
                        Spacer().frame(height: 100)
                        Image(systemName: "clock")
                            .font(.system(size: 48))
                            .foregroundColor(.white.opacity(0.2))
                        Text("История просмотров пуста")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white.opacity(0.4))
                        Text("Здесь будут отображаться фильмы и сериалы, которые вы запускали")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.3))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 300)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 160), spacing: 16)], spacing: 20) {
                        ForEach(history, id: \.libraryKey) { media in
                            MovieCard(media: media) { selected in
                                selectedMedia = selected
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
        }
    }
    
    @ViewBuilder
    private var kinoriumWatchlistView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Кинориум: Буду смотреть")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Group {
                            if let watchlistUpdatedAt, kinorium.sessionState == .authenticated {
                                Text("Обновлено в \(watchlistUpdatedAt.formatted(.dateTime.hour().minute().second()))")
                            } else if isLoadingKinoriumWatchlist {
                                Text("Загружаем список из Кинориума…")
                            }
                        }
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.55))
                    }
                    
                    Spacer()
                    
                    Button(action: {
                        Task { await loadKinoriumWatchlist() }
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                            Text("Обновить")
                        }
                        .font(.system(size: 12, weight: .semibold))
                    }
                    .disabled(isLoadingKinoriumWatchlist)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                
                if isLoadingKinoriumWatchlist {
                    HStack {
                        Spacer()
                        ProgressView()
                            .scaleEffect(1.0)
                            .padding(.top, 80)
                        Spacer()
                    }
                } else if kinorium.sessionState == .needsLogin {
                    Button("Войти в Кинориум") {
                        openKinoriumSettings = true
                        selectedTab = .settings
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                } else if let kinoriumWatchlistError {
                    VStack(spacing: 12) {
                        Spacer().frame(height: 80)
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 42))
                            .foregroundColor(.orange.opacity(0.75))
                        Text("Не удалось загрузить список")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white.opacity(0.75))
                        Text(kinoriumWatchlistError)
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.45))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                } else if kinoriumWatchlist.isEmpty {
                    VStack(spacing: 12) {
                        Spacer().frame(height: 100)
                        Image(systemName: "bookmark")
                            .font(.system(size: 48))
                            .foregroundColor(.white.opacity(0.2))
                        Text("Список пуст")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white.opacity(0.4))
                        Text("Когда в Кинориуме появятся фильмы в списке «Буду смотреть», они будут отображаться здесь.")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.3))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 160), spacing: 16)], spacing: 20) {
                        ForEach(kinoriumWatchlist) { item in
                            KinoriumWatchItemCard(item: item) { clickedItem in
                                selectKinoriumItem(clickedItem)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
        }
        .task {
            await loadKinoriumWatchlist()
        }
    }
    
    private func loadFeedData() async {
        errorMessage = nil
        isLoading = trendingMovies.isEmpty
        await withTaskGroup(of: (Int, [TMDBMedia]?).self) { group in
            group.addTask { (0, try? await TMDBClient.shared.fetchTrendingMovies()) }
            group.addTask { (1, try? await TMDBClient.shared.fetchTrendingTVShows()) }
            group.addTask { (2, try? await TMDBClient.shared.fetchPopularMovies()) }
            group.addTask { (3, try? await TMDBClient.shared.fetchPopularTVShows()) }
            group.addTask { (4, try? await TMDBClient.shared.fetchTrendingToday()) }
            group.addTask { (5, try? await TMDBClient.shared.fetchTopRatedMovies()) }
            group.addTask { (6, try? await TMDBClient.shared.fetchTopRatedTVShows()) }
            group.addTask { (7, try? await TMDBClient.shared.fetchMoviesByGenre(id: 35)) }
            group.addTask { (8, try? await TMDBClient.shared.fetchMoviesByGenre(id: 53)) }
            group.addTask { (9, try? await TMDBClient.shared.fetchMoviesByGenre(id: 878)) }
            group.addTask { (10, try? await TMDBClient.shared.fetchMoviesByGenre(id: 10751)) }
            group.addTask { (11, try? await TMDBClient.shared.fetchMoviesByGenre(id: 36)) }
            group.addTask { (12, try? await TMDBClient.shared.fetchMoviesByGenre(id: 80)) }
            for await (index, items) in group {
                if Task.isCancelled { return }
                if index < 4 { isLoading = false }
                guard let items else {
                    errorMessage = "Не удалось загрузить часть каталога TMDB."
                    continue
                }
                switch index {
                case 0: trendingMovies = items
                case 1: trendingTVShows = items
                case 2: popularMovies = items
                case 3: popularTVShows = items
                case 4: trendingTodayMovies = items
                case 5: topRatedMovies = items
                case 6: topRatedTVShows = items
                case 7: comedyMovies = items
                case 8: thrillerMovies = items
                case 9: scifiMovies = items
                case 10: familyMovies = items
                case 11: historyMovies = items
                case 12: crimeMovies = items
                default: break
                }
            }
        }
        isLoading = false
    }

    private func performSearch() {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        searchTask?.cancel()
        isSearching = true
        searchError = nil
        searchTask = Task {
            do {
                let items = try await TMDBClient.shared.searchMulti(query: query)
                guard !Task.isCancelled else { return }
                searchResults = items
                if items.isEmpty { searchError = "Ничего не найдено" }
            } catch {
                guard !Task.isCancelled else { return }
                searchResults = []
                searchError = error.localizedDescription
            }
            isSearching = false
        }
    }

    private func loadKinoriumWatchlist() async {
        let requestID = UUID()
        watchlistRequestID = requestID
        watchlistUpdatedAt = nil
        isLoadingKinoriumWatchlist = true
        kinoriumWatchlistError = nil
        do {
            let items = try await KinoriumClient.shared.fetchFutureWatchlist()
            guard watchlistRequestID == requestID, !Task.isCancelled else { return }
            kinoriumWatchlist = items
            watchlistUpdatedAt = Date()
        } catch {
            guard watchlistRequestID == requestID, !Task.isCancelled else { return }
            kinoriumWatchlistError = error.localizedDescription
        }
        isLoadingKinoriumWatchlist = false
    }
    
    private func selectKinoriumItem(_ item: KinoriumWatchItem) {
        matchTask?.cancel()
        matchTask = Task {
            do {
                let match = try await CatalogMatch.resolve(item)
                guard !Task.isCancelled else { return }
                selectedMedia = match
            } catch {
                guard !Task.isCancelled else { return }
                AppStateManager.shared.showHUD(message: error.localizedDescription, isSuccess: false)
            }
        }
    }
}
