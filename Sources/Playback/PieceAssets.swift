import AVFoundation
import Synchronization

/// Gives AVPlayer the playlist of a song's pieces. AVPlayer asks for the playlist at a made-up address,
/// answered here; the pieces themselves come straight from YouTube.
final class PieceAssets: NSObject, AVAssetResourceLoaderDelegate, Sendable {
    static let shared = PieceAssets()

    private struct Song: Sendable {
        let url: URL
        let pieces: PieceList
    }

    private struct Songs: Sendable {
        var byName: [String: Song] = [:]
        var names: [String] = []
    }

    private static let scheme = "vela-pieces"
    /// More songs than are ever loaded at once. AVPlayer may ask again for one it still plays.
    private static let kept = 40

    private let songs = Mutex(Songs())
    private let queue = DispatchQueue(label: "PieceAssets")

    func asset(for url: URL, pieces: PieceList) -> AVURLAsset? {
        let name = UUID().uuidString
        guard let address = URL(string: "\(Self.scheme)://\(name)/song.m3u8") else { return nil }
        songs.withLock {
            $0.byName[name] = Song(url: url, pieces: pieces)
            $0.names.append(name)
            if $0.names.count > Self.kept { $0.byName[$0.names.removeFirst()] = nil }
        }
        let asset = AVURLAsset(url: address)
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        guard let address = request.request.url, address.scheme == Self.scheme,
              let name = address.host(),
              // Addresses may come back in lowercase.
              let song = songs.withLock({ $0.byName[name.uppercased()] }) else { return false }
        let playlist = Data(song.pieces.playlist(url: song.url).utf8)
        request.contentInformationRequest?.contentType = "public.m3u-playlist"
        request.contentInformationRequest?.contentLength = Int64(playlist.count)
        request.contentInformationRequest?.isByteRangeAccessSupported = false
        request.dataRequest?.respond(with: playlist)
        request.finishLoading()
        return true
    }
}
