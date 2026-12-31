import SwiftUI

// SwiftUI Visual Effect view for macOS Translucent Sidebars
struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

// Horizontal Scroll section for feeds
struct HorizontalSection: View {
    let title: String
    let items: [TMDBMedia]
    let onSelect: (TMDBMedia) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .padding(.horizontal, 24)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(items, id: \.libraryKey) { media in
                        MovieCard(media: media, onSelect: onSelect)
                    }
                }
                .padding(.horizontal, 24)
            }
        }
    }
}

// Custom movie card without title/year labels for the Top 10 rank layout
struct RankMovieCard: View {
    let media: TMDBMedia
    let onSelect: (TMDBMedia) -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: {
            PreloadTracker.shared.startPreload(media: media)
            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                onSelect(media)
            }
        }) {
            ZStack(alignment: .topTrailing) {
                CachedAsyncImage(url: media.posterURL) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            Image(systemName: "film")
                                .foregroundColor(.white.opacity(0.2))
                        )
                }
                .frame(width: 130, height: 195)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(radius: isHovered ? 8 : 2)
                .scaleEffect(isHovered ? 1.03 : 1.0)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isHovered)

                // Rating tag
                if let rating = media.voteAverage, rating > 0 {
                    Text(String(format: "%.1f", rating))
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(rating >= 7.0 ? Color.green.opacity(0.85) : Color.orange.opacity(0.85))
                        )
                        .padding(6)
                }
            }
        }
        .buttonStyle(PlainButtonStyle())
        .onHover { hover in
            isHovered = hover
        }
    }
}

// Horizontal Rank list (Top 10 overlay numbers)
struct RankSection: View {
    let title: String
    let items: [TMDBMedia]
    let onSelect: (TMDBMedia) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .padding(.horizontal, 24)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 28) {
                    ForEach(Array(items.prefix(10).enumerated()), id: \.element.libraryKey) { index, media in
                        HStack(alignment: .bottom, spacing: -25) {
                            Text("\(index + 1)")
                                .font(.system(size: 130, weight: .black, design: .rounded))
                                .foregroundColor(.white.opacity(0.85))
                                .offset(y: 20) // Offsets vertical padding of system font to sit on the baseline
                                .zIndex(0)

                            RankMovieCard(media: media, onSelect: onSelect)
                                .zIndex(1)
                        }
                        .padding(.leading, index == 0 ? 12 : 0)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12) // Space for scale shadows
            }
        }
    }
}

// Individual movie poster cell
struct MovieCard: View {
    let media: TMDBMedia
    let onSelect: (TMDBMedia) -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: {
            PreloadTracker.shared.startPreload(media: media)
            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                onSelect(media)
            }
        }) {
            VStack(alignment: .leading, spacing: 6) {
                // Poster Image
                ZStack(alignment: .topTrailing) {
                    CachedAsyncImage(url: media.posterURL) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } placeholder: {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.06))
                            .overlay(
                                Image(systemName: "film")
                                    .foregroundColor(.white.opacity(0.2))
                            )
                    }
                    .frame(width: 130, height: 195)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(radius: isHovered ? 8 : 2)
                    .scaleEffect(isHovered ? 1.03 : 1.0)
                    .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isHovered)

                    // Rating tag
                    if let rating = media.voteAverage, rating > 0 {
                        Text(String(format: "%.1f", rating))
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(rating >= 7.0 ? Color.green.opacity(0.85) : Color.orange.opacity(0.85))
                            )
                            .padding(6)
                    }
                }

                // Poster Title
                Text(media.computedTitle)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .frame(width: 130, alignment: .leading)

                // Release Year
                Text(media.computedReleaseYear)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.5))
            }
        }
        .buttonStyle(PlainButtonStyle())
        .onHover { hover in
            isHovered = hover
        }
    }
}

struct KinoriumWatchItemCard: View {
    let item: KinoriumWatchItem
    let onSelect: (KinoriumWatchItem) -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: {
            onSelect(item)
        }) {
            VStack(alignment: .leading, spacing: 6) {
                CachedAsyncImage(url: item.posterURL) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            Image(systemName: "film")
                                .foregroundColor(.white.opacity(0.2))
                        )
                }
                .frame(width: 130, height: 195)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(radius: isHovered ? 8 : 2)
                .scaleEffect(isHovered ? 1.03 : 1.0)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isHovered)

                Text(item.title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .frame(width: 130, alignment: .leading)

                Text(item.year ?? item.originalTitle ?? "Кинориум")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.5))
                    .lineLimit(1)
                    .frame(width: 130, alignment: .leading)
            }
        }
        .buttonStyle(PlainButtonStyle())
        .onHover { hover in
            isHovered = hover
        }
    }
}

// Banner view for prominent hero layout (Apple TV Style)
struct HeroMarqueeView: View {
    let items: [TMDBMedia]
    let onSelect: (TMDBMedia) -> Void

    @State private var currentIndex = 0
    @State private var isHovered = false
    @StateObject private var library = LibraryManager.shared

    var body: some View {
        if items.isEmpty {
            EmptyView()
        } else {
            let media = items[currentIndex % items.count]

            ZStack(alignment: .bottomLeading) {
                // Backdrop Image
                CachedAsyncImage(url: media.backdropURL) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    Color.black.opacity(0.4)
                }
                .id(media.backdropURL)
                .frame(height: 420)
                .frame(maxWidth: .infinity)
                .clipped()

                // Vignette gradient overlays
                LinearGradient(
                    colors: [Color.black.opacity(0.8), Color.black.opacity(0.3), Color.clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 420)

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.2), Color(nsColor: .windowBackgroundColor)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 420)

                // Content Overlay
                VStack(alignment: .leading, spacing: 10) {
                    Text("ПОПУЛЯРНОЕ НА ORIVO")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.15))
                        .cornerRadius(4)

                    Text(media.computedTitle)
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .shadow(radius: 6)

                    HStack(spacing: 8) {
                        Text(media.computedReleaseYear)
                        Text("•")
                        Text(media.mediaType == "tv" ? "Сериал" : "Фильм")
                        if let rating = media.voteAverage, rating > 0 {
                            Text("•")
                            HStack(spacing: 3) {
                                Image(systemName: "star.fill")
                                    .foregroundColor(.yellow)
                                Text(String(format: "%.1f", rating))
                            }
                        }
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
                    .shadow(radius: 2)

                    Text(media.overview ?? "")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.8))
                        .lineLimit(3)
                        .frame(maxWidth: 520, alignment: .leading)
                        .shadow(radius: 2)

                    HStack(spacing: 12) {
                        Button(action: {
                            onSelect(media)
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "play.fill")
                                Text("Подробнее")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 10)
                            .background(Color.white)
                            .foregroundColor(.black)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(PlainButtonStyle())

                        let isFav = library.isFavorite(media: media)
                        Button(action: {
                            library.toggleFavorite(media: media)
                        }) {
                            Image(systemName: isFav ? "checkmark" : "plus")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 36, height: 36)
                                .background(Color.white.opacity(0.2))
                                .clipShape(Circle())
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    .padding(.top, 8)
                }
                .padding(40)

                // Left & Right navigation arrows
                if isHovered {
                    HStack {
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentIndex = (currentIndex - 1 + items.count) % items.count
                            }
                        }) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 40, height: 80)
                                .background(Color.black.opacity(0.3))
                                .cornerRadius(8)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .padding(.leading, 12)

                        Spacer()

                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentIndex = (currentIndex + 1) % items.count
                            }
                        }) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 40, height: 80)
                                .background(Color.black.opacity(0.3))
                                .cornerRadius(8)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .padding(.trailing, 12)
                    }
                    .frame(height: 420)
                }

                // Page Indicator dots
                HStack(spacing: 6) {
                    ForEach(0..<min(items.count, 8), id: \.self) { idx in
                        Circle()
                            .fill(idx == (currentIndex % items.count) ? Color.white : Color.white.opacity(0.3))
                            .frame(width: 6, height: 6)
                    }
                }
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(height: 420)
            .onHover { hover in
                withAnimation {
                    isHovered = hover
                }
            }
        }
    }
}
