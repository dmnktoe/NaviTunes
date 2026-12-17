#if os(iOS)
import SwiftUI
import Tokens
import UIKit
import yl33lyMusicCore

final class NoticeHitArea {
    var frame: CGRect = .null
}

private final class PassthroughWindow: UIWindow {
    let hitArea: NoticeHitArea

    init(windowScene: UIWindowScene, hitArea: NoticeHitArea) {
        self.hitArea = hitArea
        super.init(windowScene: windowScene)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        hitArea.frame.contains(point) ? super.hitTest(point, with: event) : nil
    }
}

struct NoticeWindowInstaller: UIViewRepresentable {
    let center: NoticeCenter

    func makeUIView(context: Context) -> InstallerView {
        InstallerView(center: center)
    }

    func updateUIView(_ view: InstallerView, context: Context) {}

    final class InstallerView: UIView {
        private let notices: NoticeCenter
        private var overlay: UIWindow?

        init(center: NoticeCenter) {
            notices = center
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard overlay == nil, let scene = window?.windowScene else { return }
            let hitArea = NoticeHitArea()
            let host = UIHostingController(rootView: IslandToastHost(center: notices, hitArea: hitArea).tint(Palette.accent))
            host.view.backgroundColor = .clear
            let window = PassthroughWindow(windowScene: scene, hitArea: hitArea)
            window.windowLevel = .statusBar
            window.rootViewController = host
            window.isHidden = false
            overlay = window
        }
    }
}

extension View {
    func noticeWindow(_ center: NoticeCenter) -> some View {
        background(NoticeWindowInstaller(center: center).allowsHitTesting(false))
    }
}
#endif
