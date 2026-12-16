import Network

extension AppModel {
    /// Syncs as soon as the network comes back. Without this the app only noticed a returning
    /// connection with the next sync started for another reason (activation, menu, pull to refresh).
    func watchNetwork() {
        Task { [weak self] in
            var wasSatisfied = true
            for await path in NWPathMonitor() {
                let isSatisfied = path.status == .satisfied
                let cameBack = isSatisfied && !wasSatisfied
                wasSatisfied = isSatisfied
                guard let self else { return }
                if cameBack || (isSatisfied && self.isOffline) {
                    self.refresh()
                }
            }
        }
    }

    private var isOffline: Bool {
        if case .offline = connection { return true }
        return false
    }
}
