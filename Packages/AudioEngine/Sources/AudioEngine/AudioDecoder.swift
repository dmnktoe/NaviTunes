import AudioToolbox
@preconcurrency import AVFoundation
import Foundation

public enum AudioDecoderError: Error, Sendable, Equatable, LocalizedError {
    /// Core Audio kann die Datei nicht lesen.
    case unsupportedFormat(OSStatus)
    case decoding(OSStatus)
    case source(AudioSourceError)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat: "Dieses Audioformat kann nicht abgespielt werden."
        case .decoding(let status): "Die Audiodaten sind beschädigt (Fehler \(status))."
        case .source(let error): error.errorDescription
        }
    }
}

/// Welche Formate der Decoder selbst liest und welche der Server umwandeln muss.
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

    /// Dateiendungen, die Core Audio auf diesem System lesen kann. macOS weiß das selbst am besten:
    /// Neuere Versionen lesen zum Beispiel auch Ogg mit Opus.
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

    /// `true`, wenn Dateien mit dieser Endung voraussichtlich ohne Umwandlung abgespielt werden können.
    /// Ob es wirklich klappt, zeigt erst das Öffnen: Ein Container kann einen unbekannten Codec enthalten.
    public static func isPlayable(fileExtension: String) -> Bool {
        playableExtensions.contains(fileExtension.lowercased())
    }

    static func typeHint(fileExtension: String) -> AudioFileTypeID {
        typeHints[fileExtension.lowercased()] ?? 0
    }
}

/// Liest eine Audiodatei aus einer `AudioByteSource` und liefert sie als PCM.
///
/// Darunter liegen `AudioFile` und `ExtAudioFile` von Core Audio; sie lesen über Rückruffunktionen aus der
/// Quelle statt von der Platte. Deshalb funktionieren alle Formate, die macOS kennt (MP3, AAC, ALAC, FLAC,
/// WAV, AIFF), samt bildgenauem Spulen, auch während die Datei noch lädt.
///
/// Nicht threadsicher: Jeder Decoder gehört einem einzigen Thread.
final class AudioDecoder {
    /// Format der gelieferten Puffer: Float32, Kanäle getrennt, Abtastrate der Datei.
    let format: AVAudioFormat

    private let box: SourceBox
    private var fileID: AudioFileID?
    private var file: ExtAudioFileRef?

    /// Hält die Quelle für die Rückruffunktionen und merkt sich, woran ein Lesen gescheitert ist.
    private final class SourceBox {
        let source: any AudioByteSource
        var error: AudioSourceError?

        init(_ source: any AudioByteSource) {
            self.source = source
        }
    }

    /// Öffnet die Datei. Wartet dabei auf den Anfang der Daten.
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
        // Mehrkanal wird fürs Erste auf Stereo gelesen.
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
            // Ab hier sind alle Eigenschaften gesetzt: Beim Werfen läuft `deinit` und gibt beide Dateien
            // frei. Sie hier zusätzlich von Hand zu schließen, würde sie doppelt freigeben.
            throw box.error.map(AudioDecoderError.source) ?? .unsupportedFormat(status)
        }
    }

    deinit {
        if let file { ExtAudioFileDispose(file) }
        if let fileID { AudioFileClose(fileID) }
    }

    /// Liest die nächsten Frames. `nil` am Ende der Datei.
    func read(frames: AVAudioFrameCount) throws -> AVAudioPCMBuffer? {
        guard let file, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw AudioDecoderError.decoding(kAudioFileUnspecifiedError)
        }
        buffer.frameLength = frames
        var count = frames
        let status = ExtAudioFileRead(file, &count, buffer.mutableAudioBufferList)
        if let error = box.error { throw AudioDecoderError.source(error) }
        guard status == noErr else { throw AudioDecoderError.decoding(status) }
        buffer.frameLength = count
        return count == 0 ? nil : buffer
    }

    /// Setzt die Leseposition auf einen Frame (in der Abtastrate von `format`).
    func seek(toFrame frame: Int64) throws {
        guard let file else { return }
        let status = ExtAudioFileSeek(file, max(0, frame))
        if let error = box.error { throw AudioDecoderError.source(error) }
        guard status == noErr else { throw AudioDecoderError.decoding(status) }
    }

    /// Länge in Frames. Bei manchen Formaten (MP3 ohne Längenangabe) liest Core Audio dafür die ganze Datei.
    func lengthInFrames() -> Int64? {
        guard let file else { return nil }
        var length: Int64 = 0
        var size = UInt32(MemoryLayout<Int64>.size)
        let status = ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileLengthFrames, &size, &length)
        return status == noErr && length > 0 ? length : nil
    }
}
