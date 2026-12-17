#if os(iOS)
import LibraryStore
import SwiftUI
import UIKit
import yl33lyMusicCore

enum MenuIcon {
    static func artist(_ artist: ArtistCredit, in session: AppModel.Session) -> Image {
        guard let id = session.content.artistCovers.coverArt(artistKey: artist.key),
              let cover = session.covers.cachedImage(id: id, size: .thumbnail) else {
            return Image(systemName: "music.mic")
        }
        return Image(uiImage: clipped(cover, to: .circle))
    }

    static func album(cover id: String?, in session: AppModel.Session) -> Image {
        guard let id, let cover = session.covers.cachedImage(id: id, size: .thumbnail) else {
            return Image(systemName: "square.stack")
        }
        return Image(uiImage: clipped(cover, to: .roundedSquare))
    }

    static func preload(_ track: TrackRow, in session: AppModel.Session) async {
        let ids = [track.coverArt] + track.linkedArtists.map { session.content.artistCovers.coverArt(artistKey: $0.key) }
        for id in ids.compactMap(\.self) {
            _ = try? await session.covers.image(id: id, size: .thumbnail)
        }
    }

    private enum Outline {
        case circle
        case roundedSquare
    }

    private static func clipped(_ cover: CGImage, to outline: Outline) -> UIImage {
        let bounds = CGRect(origin: .zero, size: CGSize(width: side, height: side))
        let scale = side / CGFloat(max(1, min(cover.width, cover.height)))
        let drawn = CGSize(width: CGFloat(cover.width) * scale, height: CGFloat(cover.height) * scale)
        let origin = CGPoint(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2)
        return UIGraphicsImageRenderer(bounds: bounds).image { _ in
            switch outline {
            case .circle: UIBezierPath(ovalIn: bounds).addClip()
            case .roundedSquare: UIBezierPath(roundedRect: bounds, cornerRadius: albumRadius).addClip()
            }
            UIImage(cgImage: cover).draw(in: CGRect(origin: origin, size: drawn))
        }
        .withRenderingMode(.alwaysOriginal)
    }

    private static let side: CGFloat = 24
    private static let albumRadius: CGFloat = 4
}
#endif
