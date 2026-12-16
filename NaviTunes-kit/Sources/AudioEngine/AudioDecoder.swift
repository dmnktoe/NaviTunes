import AudioToolbox
@preconcurrency import AVFoundation
import Foundation

public enum AudioDecoderError: Error, Sendable, Equatable, LocalizedError {
    /// Core Audio can't read the file.
    case unsupportedFormat(OSStatus)
    case decoding(OSStatus)
    case source(AudioSourceError)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat: String(localized: "This audio format can’t be played.", bundle: .module)
        case .decoding(let status): String(localized: "The audio data is damaged (error \(Int(status))).", bundle: .module)
        case .source(let error): error.errorDescription
        }
    }
}

/// Which formats the decoder reads itself and which the server has to transcode.
public enum AudioFormats {
    private static let typeHints: [String: AudioFileTypeID] = [
        "mp3": kAudioFileMP3Type,
        "m4a": kAudioFileM4AType, "m4b": kAudioFileM4BType, "mp4": kAudioFileMPEG4Type, "alac": kAudioFileM4AType,
        "aac": kAudioFileAAC_ADTSType,
        "flac": kAudioFileFLACType,
        "wav": kAudioFileWAVEType, "wave": kAudioFileWAVEType,
        "aif": kAudioFileAIFFType, "aiff": kAudioFileAIFFType, "aifc": kAudioFileAIFCType,
        "caf": kAudioFileCAFType,
    ]

    /// File extensions Core Audio can read on this system. macOS knows that best itself: newer versions
    /// also read Ogg with Opus, for example.
    public static let playableExtensions: Set<String> = {
        var known = Set(typeHints.keys)
        var size: UInt32 = 0
        var list: Unmanaged<CFArray>?
        if AudioFileGetGlobalInfoSize(kAudioFileGlobalInfo_AllExtensions, 0, nil, &size) == noErr,
           AudioFileGetGlobalInfo(kAudioFileGlobalInfo_AllExtensions, 0, nil, &size, &list) == noErr,
           let extensions = list?.takeRetainedValue() as? [String] {
            known.formUnion(extensions.map { $0.lowercased() })
        }
        return known
    }()

    /// `true` if files with this extension can probably be played without transcoding. Only opening the
    /// file shows whether it really works: a container can hold an unknown codec.
    public static func isPlayable(fileExtension: String) -> Bool {
        playableExtensions.contains(fileExtension.lowercased())
    }

    static func typeHint(fileExtension: String) -> AudioFileTypeID {
        typeHints[fileExtension.lowercased()] ?? 0
    }
}

/// Reads an audio file from an `AudioByteSource` and delivers it as PCM.
///
/// Underneath are Core Audio's `AudioFile` and `ExtAudioFile`; they read from the source through callbacks
/// instead of from disk. That is why every format macOS knows (MP3, AAC, ALAC, FLAC, WAV, AIFF) works,
/// including sample-accurate seeking, even while the file is still loading.
///
/// Not thread-safe: each decoder belongs to a single thread.
final class AudioDecoder {
    /// Format of the delivered buffers: Float32, non-interleaved channels, sample rate of the file.
    let format: AVAudioFormat

    private let box: SourceBox
    private var fileID: AudioFileID?
    private var file: ExtAudioFileRef?

    /// Holds the source for the callbacks and remembers why a read failed.
    private final class SourceBox {
        let source: any AudioByteSource
        var error: AudioSourceError?

        init(_ source: any AudioByteSource) {
            self.source = source
        }
    }

    /// Opens the file. Waits for the start of the data while doing so.
    init(source: any AudioByteSource, fileExtension: String) throws {
        box = SourceBox(source)
        let client = Unmanaged.passUnretained(box).toOpaque()

        var fileID: AudioFileID?
        var status = AudioFileOpenWithCallbacks(
            client,
            { client, position, count, buffer, actual in
                let box = Unmanaged<SourceBox>.fromOpaque(client).takeUnretainedValue()
                do {
                    actual.pointee = UInt32(try box.source.read(at: position, into: buffer, count: Int(count)))
                    return noErr
                } catch {
                    box.error = (error as? AudioSourceError) ?? .cancelled
                    actual.pointee = 0
                    return kAudioFileUnspecifiedError
                }
            },
            nil,
            { client in
                let box = Unmanaged<SourceBox>.fromOpaque(client).takeUnretainedValue()
                do {
                    return try box.source.size()
                } catch {
                    box.error = (error as? AudioSourceError) ?? .cancelled
                    return 0
                }
            },
            nil,
            AudioFormats.typeHint(fileExtension: fileExtension),
            &fileID
        )
        guard status == noErr, let fileID else {
            throw box.error.map(AudioDecoderError.source) ?? .unsupportedFormat(status)
        }
        self.fileID = fileID

        var file: ExtAudioFileRef?
        status = ExtAudioFileWrapAudioFileID(fileID, false, &file)
        guard status == noErr, let file else {
            AudioFileClose(fileID)
            throw box.error.map(AudioDecoderError.source) ?? .unsupportedFormat(status)
        }
        self.file = file

        var description = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        status = ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileDataFormat, &size, &description)
        // Multichannel audio is read as stereo for now.
        let channels = AVAudioChannelCount(min(max(description.mChannelsPerFrame, 1), 2))
        guard status == noErr, description.mSampleRate > 0,
              let format = AVAudioFormat(standardFormatWithSampleRate: description.mSampleRate, channels: channels) else {
            ExtAudioFileDispose(file)
            AudioFileClose(fileID)
            throw box.error.map(AudioDecoderError.source) ?? .unsupportedFormat(status)
        }
        self.format = format

        status = ExtAudioFileSetProperty(
            file, kExtAudioFileProperty_ClientDataFormat,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size), format.streamDescription
        )
        guard status == noErr else {
            // From here on all properties are set: throwing runs `deinit`, which releases both files.
            // Closing them here by hand as well would release them twice.
            throw box.error.map(AudioDecoderError.source) ?? .unsupportedFormat(status)
        }
    }

    deinit {
        if let file { ExtAudioFileDispose(file) }
        if let fileID { AudioFileClose(fileID) }
    }

    /// Reads the next frames. `nil` at the end of the file.
    func read(frames: AVAudioFrameCount) throws -> AVAudioPCMBuffer? {
        guard let file, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw AudioDecoderError.decoding(kAudioFileUnspecifiedError)
        }
        buffer.frameLength = frames
        var count = frames
        // A read interrupted earlier (see `AudioByteSource.interrupt()`) must not fail the next one.
        box.error = nil
        let status = ExtAudioFileRead(file, &count, buffer.mutableAudioBufferList)
        if let error = box.error { throw AudioDecoderError.source(error) }
        guard status == noErr else { throw AudioDecoderError.decoding(status) }
        buffer.frameLength = count
        return count == 0 ? nil : buffer
    }

    /// Sets the read position to a frame (in the sample rate of `format`).
    func seek(toFrame frame: Int64) throws {
        guard let file else { return }
        box.error = nil
        let status = ExtAudioFileSeek(file, max(0, frame))
        if let error = box.error { throw AudioDecoderError.source(error) }
        guard status == noErr else { throw AudioDecoderError.decoding(status) }
    }

    /// Length in frames. For some formats (MP3 without a length header) Core Audio reads the whole file for this.
    func lengthInFrames() -> Int64? {
        guard let file else { return nil }
        var length: Int64 = 0
        var size = UInt32(MemoryLayout<Int64>.size)
        let status = ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileLengthFrames, &size, &length)
        return status == noErr && length > 0 ? length : nil
    }
}
