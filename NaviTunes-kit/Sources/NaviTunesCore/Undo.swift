import Foundation

extension UndoManager {
    /// Registers an undo step for an edit of the library or a playlist and names it in the Edit menu
    /// (“Undo Rating”).
    ///
    /// The step runs on the main actor, like the models it calls. It gets the undo manager back, so the
    /// edit it repeats with the old value registers its own reversal, which becomes the redo step.
    func registerEdit<Target: AnyObject & Sendable>(
        on target: Target,
        named name: String,
        _ step: @escaping @MainActor @Sendable (Target, UndoManager) -> Void
    ) {
        // Undo and redo run on the main thread; the manager only travels into the step from there.
        nonisolated(unsafe) let manager = self
        registerUndo(withTarget: target) { target in
            MainActor.assumeIsolated {
                step(target, manager)
            }
        }
        setActionName(name)
    }
}
