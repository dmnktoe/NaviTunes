import Foundation
import NavidromeKit
@testable import yl33lyMusicCore
import Testing

@Suite("Notice mapping")
struct NoticeMappingTests {
    @Test("Sync errors become typed notices")
    func syncErrors() {
        let wrongPassword = NavidromeError.api(SubsonicAPIError(code: 40, message: "Wrong username or password"))
        #expect(Notice.sync(wrongPassword) == .signInRejected)

        let offline = NavidromeError.transport(.notConnectedToInternet)
        #expect(Notice.sync(offline) == .serverUnreachable(reason: offline.localizedDescription))
        #expect(Notice.sync(NavidromeError.http(statusCode: 503))?.key == .connection)

        let decoding = NavidromeError.decoding(endpoint: "getSongs", description: "bad")
        #expect(Notice.sync(decoding) == .syncFailed(reason: decoding.localizedDescription))
        #expect(Notice.sync(CocoaError(.fileWriteOutOfSpace))?.key == .sync)
        #expect(Notice.sync(CancellationError()) == nil)
    }

    @Test("Edit errors keep the edit and the reason, unless the sign-in was rejected")
    func editErrors() {
        let missing = NavidromeError.api(SubsonicAPIError(code: 70, message: "Playlist"))
        #expect(Notice.playlistEdit(.rename, missing) == .playlistEditFailed(.rename, reason: missing.localizedDescription))
        #expect(Notice.libraryEdit(.favorite, missing) == .libraryEditFailed(.favorite, reason: missing.localizedDescription))

        let rejected = NavidromeError.api(SubsonicAPIError(code: 44, message: ""))
        #expect(Notice.playlistEdit(.addSongs, rejected) == .signInRejected)
        #expect(Notice.libraryEdit(.rating, rejected) == .signInRejected)
    }

    @Test("Severity, symbol and action follow the case")
    func presentation() {
        #expect(Notice.signInRejected.severity == .error)
        #expect(Notice.signInRejected.action == .signIn)
        #expect(Notice.syncFailed(reason: "x").action == .retrySync)
        #expect(Notice.serverUnreachable(reason: "x").severity == .warning)
        #expect(Notice.stationUnplayable(name: "FM4", stationID: "7").action == .retryStation(id: "7"))
        #expect(Notice.addedToQueue(count: 3, placement: .later).severity == .success)
        #expect(Notice.addedToQueue(count: 1, placement: .next).systemImage != Notice.addedToQueue(count: 1, placement: .later).systemImage)
        #expect(Notice.noSimilarSongs.severity == .info)
        #expect(Notice.downloads(failed: 0, reason: "x") == .downloadsFailed(count: 1, reason: "x"))
        #expect(!Notice.addedToPlaylist(name: "Mix", count: 2).isWorthSystemNotification)
        #expect(Notice.syncFailed(reason: "x").isWorthSystemNotification)
    }

    @Test("Actions survive a round trip through a system notification")
    func actionCoding() throws {
        let action = Notice.Action.retryStation(id: "42")
        let data = try JSONEncoder().encode(action)
        #expect(try JSONDecoder().decode(Notice.Action.self, from: data) == action)
    }
}

@MainActor
@Suite("Notice center")
struct NoticeCenterTests {
    @Test("Shows the first notice and queues the rest in order")
    func queues() {
        let center = NoticeCenter(timing: .manual)
        center.post(.noSimilarSongs)
        center.post(.addedToQueue(count: 1, placement: .later))
        #expect(center.current?.notice == .noSimilarSongs)
        #expect(center.pending.map(\.notice) == [.addedToQueue(count: 1, placement: .later)])

        center.dismiss()
        #expect(center.current?.notice == .addedToQueue(count: 1, placement: .later))
        center.dismiss()
        #expect(center.current == nil)
    }

    @Test("A notice of the same kind replaces the one shown instead of stacking")
    func replacesShown() {
        let center = NoticeCenter(timing: .manual)
        center.post(.addedToQueue(count: 1, placement: .later))
        let id = center.current?.id
        center.post(.addedToQueue(count: 4, placement: .next))
        center.post(.addedToQueue(count: 4, placement: .next))
        #expect(center.current?.id == id)
        #expect(center.current?.notice == .addedToQueue(count: 4, placement: .next))
        #expect(center.current?.revision == 2)
        #expect(center.pending.isEmpty)
    }

    @Test("A queued notice of the same kind is updated in place")
    func replacesPending() {
        let center = NoticeCenter(timing: .manual)
        center.post(.noSimilarSongs)
        center.post(.downloadsFailed(count: 1, reason: "a"))
        center.post(.downloadsFailed(count: 3, reason: "b"))
        #expect(center.pending.map(\.notice) == [.downloadsFailed(count: 3, reason: "b")])
    }

    @Test("Errors move ahead of milder notices that wait")
    func prioritizes() {
        let center = NoticeCenter(timing: .manual)
        center.post(.noSimilarSongs)
        center.post(.addedToQueue(count: 1, placement: .later))
        center.post(.serverUnreachable(reason: "x"))
        center.post(.syncFailed(reason: "y"))
        #expect(center.pending.map(\.notice.severity) == [.error, .warning, .success])
    }

    @Test("A full queue drops its mildest notice")
    func limits() {
        let center = NoticeCenter(timing: .manual)
        center.post(.signInRejected)
        center.post(.noSimilarSongs)
        center.post(.syncFailed(reason: "x"))
        center.post(.smartPlaylistsNotSaved)
        center.post(.downloadsFailed(count: 1, reason: "x"))
        center.post(.playbackStopped)
        #expect(center.pending.count == NoticeCenter.queueLimit)
        #expect(!center.pending.contains { $0.notice == .noSimilarSongs })
    }

    @Test("External delivery takes the notice away from the window")
    func external() {
        let center = NoticeCenter(timing: .manual)
        var delivered: [Notice] = []
        center.externalDelivery = { notice in
            delivered.append(notice)
            return notice.isWorthSystemNotification
        }
        center.post(.syncFailed(reason: "x"))
        center.post(.noSimilarSongs)
        #expect(delivered.count == 2)
        #expect(center.current?.notice == .noSimilarSongs)
    }

    @Test("Actions go to the handler first, otherwise to the interface")
    func actions() {
        let center = NoticeCenter(timing: .manual)
        var handled: [Notice.Action] = []
        center.handler = { action in
            handled.append(action)
            return action == .retrySync
        }
        center.post(.syncFailed(reason: "x"))
        center.perform(.retrySync)
        #expect(handled == [.retrySync])
        #expect(center.current == nil)
        #expect(center.pendingAction == nil)

        center.perform(.signIn)
        #expect(center.pendingAction == .signIn)
    }

    @Test("Notices leave on their own unless held")
    func autoDismiss() async throws {
        let center = NoticeCenter(timing: NoticeCenter.Timing(duration: { _ in .milliseconds(40) }, gap: .zero))
        center.post(.noSimilarSongs)
        center.hold()
        try await Task.sleep(for: .milliseconds(120))
        #expect(center.current?.notice == .noSimilarSongs)

        center.release()
        try await Task.sleep(for: .milliseconds(200))
        #expect(center.current == nil)
    }

    @Test("Dismissing all clears the queue")
    func dismissAll() {
        let center = NoticeCenter(timing: .manual)
        center.post(.signInRejected)
        center.post(.noSimilarSongs)
        center.dismissAll()
        #expect(center.current == nil)
        #expect(center.pending.isEmpty)
    }
}
