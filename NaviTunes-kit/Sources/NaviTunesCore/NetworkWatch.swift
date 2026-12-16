import Network

extension AppModel {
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

