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
                if cameBack || (isSatisfied && self.connection.isOffline) {
                    self.refresh()
                }
            }
        }
    }
}

