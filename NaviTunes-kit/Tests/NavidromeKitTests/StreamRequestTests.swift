import Foundation
import Testing
@testable import NavidromeKit

@Suite("Streaming quality")
struct StreamRequestTests {
    @Test("Without a limit the original plays as before")
    func original() {
        #expect(StreamRequest.plan(needsTranscoding: false, bitRate: 1000, limit: nil) == StreamRequest(format: .original))
        // 0 is the stored value of “Original”.
        #expect(StreamRequest.plan(needsTranscoding: false, bitRate: 1000, limit: 0) == StreamRequest(format: .original))
    }

    @Test("Above the limit the server transcodes to MP3 at the limit")
    func limited() {
        let request = StreamRequest.plan(needsTranscoding: false, bitRate: 900, limit: 192)
        #expect(request == StreamRequest(format: .transcoded("mp3"), maxBitRate: 192))
        #expect(request.isTranscoded)
    }

    @Test("Within the limit, or with an unknown bit rate decided by the limit")
    func withinLimit() {
        #expect(StreamRequest.plan(needsTranscoding: false, bitRate: 128, limit: 256) == StreamRequest(format: .original))
        #expect(StreamRequest.plan(needsTranscoding: false, bitRate: 256, limit: 256) == StreamRequest(format: .original))
        #expect(
            StreamRequest.plan(needsTranscoding: false, bitRate: 0, limit: 128)
                == StreamRequest(format: .transcoded("mp3"), maxBitRate: 128)
        )
    }

    @Test("A format the device can't read is transcoded at most at 320 kbps, or lower with a limit")
    func needsTranscoding() {
        #expect(
            StreamRequest.plan(needsTranscoding: true, bitRate: 900, limit: nil)
                == StreamRequest(format: .transcoded("mp3"), maxBitRate: 320)
        )
        #expect(
            StreamRequest.plan(needsTranscoding: true, bitRate: 100, limit: 128)
                == StreamRequest(format: .transcoded("mp3"), maxBitRate: 128)
        )
        #expect(!StreamRequest(format: .original).isTranscoded)
    }

    @Test("The request becomes the URL parameters")
    func parameters() {
        let (client, _) = TestServer.client { _ in .init(data: Data()) }

        let limited = URLRequest(url: client.streamURL(songID: "abc", request: StreamRequest(format: .transcoded("mp3"), maxBitRate: 128)))
        #expect(limited.url?.path() == "/rest/stream.view")
        #expect(limited.parameters["id"] == ["abc"])
        #expect(limited.parameters["format"] == ["mp3"])
        #expect(limited.parameters["maxBitRate"] == ["128"])

        let original = URLRequest(url: client.streamURL(songID: "abc", request: StreamRequest(format: .original)))
        #expect(original.parameters["format"] == ["raw"])
        #expect(original.parameters["maxBitRate"] == nil)
    }
}
