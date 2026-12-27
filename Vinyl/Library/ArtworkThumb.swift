import MediaPlayer
import SwiftUI

private enum ThumbCache {
    static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 160            // bounded, so a 10,000-album library stays small
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()
}

/// Square cover from a media item, decoded off the main thread at the size
/// asked for and cached. Only rows on screen ever load.
struct ArtworkThumb: View {
    let item: MPMediaItem?
    var pixels: CGFloat = 200
    var corner: CGFloat = 8

    @State private var image: UIImage?

    private var key: String {
        guard let item else { return "none" }
        let id = item.albumPersistentID != 0 ? item.albumPersistentID : item.persistentID
        return "\(id)-\(Int(pixels))"
    }

    var body: some View {
        Color(.tertiarySystemFill)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                } else {
                    Image(systemName: "music.note")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .animation(.easeOut(duration: 0.2), value: image == nil)
            .task(id: key) { await load() }
            .accessibilityHidden(true)
    }

    private func load() async {
        guard let artwork = item?.artwork else { image = nil; return }
        let cacheKey = key as NSString
        if let hit = ThumbCache.cache.object(forKey: cacheKey) { image = hit; return }
        let side = pixels
        let loaded = await Task.detached(priority: .utility) {
            artwork.image(at: CGSize(width: side, height: side))
        }.value
        guard !Task.isCancelled else { return }
        if let loaded { ThumbCache.cache.setObject(loaded, forKey: cacheKey, cost: Int(side * side * 4)) }
        image = loaded
    }
}
