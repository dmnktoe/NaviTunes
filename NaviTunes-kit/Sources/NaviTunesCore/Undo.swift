import Foundation

extension UndoManager {
    func registerEdit<Target: AnyObject & Sendable>(
        on target: Target,
        named name: String,
        _ step: @escaping @MainActor @Sendable (Target, UndoManager) -> Void
    ) {
        nonisolated(unsafe) let manager = self
        registerUndo(withTarget: target) { target in
            MainActor.assumeIsolated {
                step(target, manager)
            }
        }
        setActionName(name)
    }
}

