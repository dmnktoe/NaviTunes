#if os(iOS)
import LibraryStore
import SwiftUI
import UIKit
import yl33lyMusicCore

enum ArtistMenuIcon {
    static func image(for artist: ArtistCredit, in session: AppModel.Session) -> Image {
        guard let id = session.content.artistCovers.coverArt(artistKey: artist.key),
              let cover = session.covers.cachedImage(id: id, size: .thumbnail) else {
            return Image(systemName: "music.mic")
        }
        return Image(uiImage: round(cover))
    }

    static func preload(_ artists: [ArtistCredit], in session: AppModel.Session) async {
        let ids = artists.compactMap { session.content.artistCovers.coverArt(artistKey: $0.key) }
        for id in ids {
            _ = try? await session.covers.image(id: id, size: .thumbnail)
        }
    }

    private static func round(_ cover: CGImage) -> UIImage {
        let bounds = CGRect(origin: .zero, size: CGSize(width: side, height: side))
        let scale = side / CGFloat(max(1, min(cover.width, cover.height)))
        let drawn = CGSize(width: CGFloat(cover.width) * scale, height: CGFloat(cover.height) * scale)
        let origin = CGPoint(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2)
        return UIGraphicsImageRenderer(bounds: bounds).image { _ in
            UIBezierPath(ovalIn: bounds).addClip()
            UIImage(cgImage: cover).draw(in: CGRect(origin: origin, size: drawn))
        }
        .withRenderingMode(.alwaysOriginal)
    }

    private static let side: CGFloat = 24
}
#endif
