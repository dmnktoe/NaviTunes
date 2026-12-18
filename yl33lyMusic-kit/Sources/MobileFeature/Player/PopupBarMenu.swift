#if os(iOS)
import UIKit

final class PopupBarMenu: NSObject, UIContextMenuInteractionDelegate {
    private var close: () -> Void = {}

    func install(on bar: UIView, close: @escaping () -> Void) {
        self.close = close
        let isInstalled = bar.interactions.contains { ($0 as? UIContextMenuInteraction)?.delegate === self }
        guard !isInstalled else { return }
        bar.addInteraction(UIContextMenuInteraction(delegate: self))
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: [
                UIAction(title: String(localized: "Close Player"), image: UIImage(systemName: "xmark")) { [weak self] _ in
                    self?.close()
                }
            ])
        }
    }
}
#endif
