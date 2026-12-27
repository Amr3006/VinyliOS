import Foundation
import MediaPlayer

/// Apple Music catalog search through Apple's public iTunes Search API: no key,
/// no account, no MusicKit entitlement (which a free Apple ID can't get).
/// Playback goes through the system player by store ID, so it needs an Apple
/// Music subscription and nothing is circumvented.
struct CatalogItem: Decodable, Identifiable, Equatable {
    var wrapperType: String?
    var trackId: Int?
    var collectionId: Int?
    var trackName: String?
    var collectionName: String?
    var artistName: String?
    var artworkUrl100: String?
    var trackTimeMillis: Int?
    var trackCount: Int?
    var releaseDate: String?

    var isTrack: Bool { wrapperType == "track" }
    var id: String { isTrack ? "t\(trackId ?? 0)" : "c\(collectionId ?? 0)" }
    var title: String { (isTrack ? trackName : collectionName) ?? "Unknown" }
    var artist: String { artistName ?? "" }
    var duration: TimeInterval { Double(trackTimeMillis ?? 0) / 1000 }
    var year: String? { releaseDate.map { String($0.prefix(4)) } }

    func artwork(pixels: Int = 300) -> URL? {
        artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100bb", with: "\(pixels)x\(pixels)bb")) }
    }
}

struct CatalogResponse: Decodable {
    var results: [CatalogItem]
}

enum CatalogClient {
    private static var country: String { Locale.current.region?.identifier.lowercased() ?? "us" }

    static func searchSongs(_ term: String) async throws -> [CatalogItem] {
        try await fetch("search", ["term": term, "media": "music", "entity": "song", "limit": "25"])
            .filter(\.isTrack)
    }

    static func searchAlbums(_ term: String) async throws -> [CatalogItem] {
        try await fetch("search", ["term": term, "media": "music", "entity": "album", "limit": "20"])
            .filter { !$0.isTrack }
    }

    /// An album's songs in track order.
    static func albumTracks(collectionId: Int) async throws -> [CatalogItem] {
        try await fetch("lookup", ["id": String(collectionId), "entity": "song"]).filter(\.isTrack)
    }

    /// Adds a catalog item to the user's library (subscribers only).
    static func addToLibrary(productID: String) async -> Bool {
        await withCheckedContinuation { continuation in
            MPMediaLibrary.default().addItem(withProductID: productID) { _, error in
                continuation.resume(returning: error == nil)
            }
        }
    }

    static func decode(_ data: Data) throws -> [CatalogItem] {
        try JSONDecoder().decode(CatalogResponse.self, from: data).results
    }

    private static func fetch(_ endpoint: String, _ query: [String: String]) async throws -> [CatalogItem] {
        var components = URLComponents(string: "https://itunes.apple.com/\(endpoint)")!
        components.queryItems = (query.merging(["country": country]) { a, _ in a })
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, response) = try await URLSession.shared.data(from: components.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try decode(data)
    }
}
