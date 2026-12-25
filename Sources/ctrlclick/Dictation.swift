import AVFoundation
import CtrlClickCore
import Speech
import SwiftUI

/// Dictée faite entièrement sur le Mac, avec la reconnaissance d'Apple.
/// `DictationTranscriber` écrit mieux les tailles (« 50 Mo ») que `SpeechTranscriber`.
@MainActor @Observable
final class Dictation {
    enum Phase: Equatable {
        case idle, starting, listening, needsDownload, downloading
        case failed(String)
    }
    private(set) var phase: Phase = .idle
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var microphone: Microphone?
    @ObservationIgnored private var language: String?

    /// `update` reçoit l'ancien texte et le nouveau. Il renvoie faux pour arrêter la dictée.
    func start(after base: String, language: String?, update: @escaping (String, String) -> Bool) {
        guard phase != .listening, phase != .starting else { return }
        self.language = language
        guard #available(macOS 26, *) else {
            phase = .failed(tr("La dictée intégrée demande macOS 26. Tu peux écrire, ou utiliser Édition > Démarrer la dictée.",
                               "Built-in dictation needs macOS 26. You can type, or use Edit > Start Dictation."))
            return
        }
        phase = .starting
        task = Task {
            do {
                try await listen(base, update)
                phase = .idle
            } catch is CancellationError { phase = .idle
            } catch DictationError.needsDownload { phase = .needsDownload
            } catch { phase = .failed(error.localizedDescription) }
            microphone?.stop()
            microphone = nil
        }
    }

    /// Termine proprement : les derniers mots sont encore transcrits.
    func stop() {
        if phase == .listening { microphone?.stop() } else if phase == .starting { task?.cancel() }
    }

    func download() {
        guard #available(macOS 26, *) else { return }
        phase = .downloading
        task = Task {
            do {
                let module = try await Self.transcriber(language)
                try await AssetInventory.assetInstallationRequest(supporting: [module])?.downloadAndInstall()
                phase = .idle
            } catch { phase = .failed(error.localizedDescription) }
        }
    }

    /// Langues que l'app peut transcrire sur ce Mac.
    static func languages() async -> [Locale] {
        guard #available(macOS 26, *) else { return [] }
        return await DictationTranscriber.supportedLocales
    }

    @available(macOS 26, *)
    private static func transcriber(_ language: String?) async throws -> DictationTranscriber {
        let wanted = Locale(identifier: language ?? Locale.preferredLanguages.first ?? "en-US")
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: wanted) else { throw DictationError.unsupported }
        // Même déjà installée, une langue doit être réservée par l'app. Leur nombre est limité : on n'en garde qu'une.
        let id = locale.identifier(.bcp47)
        if await DictationTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == id }) {
            for other in await AssetInventory.reservedLocales where other.identifier(.bcp47) != id { await AssetInventory.release(reservedLocale: other) }
            try await AssetInventory.reserve(locale: locale)
        }
        return DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: [])
    }

    @available(macOS 26, *)
    private func listen(_ base: String, _ update: @escaping (String, String) -> Bool) async throws {
        let transcriber = try await Self.transcriber(language)
        switch await AssetInventory.status(forModules: [transcriber]) {
        case .installed: break
        case .unsupported: throw DictationError.unsupported
        default: throw DictationError.needsDownload
        }
        var file: URL?
        #if DEBUG
        file = Preview.env["CTRLCLICK_DICTATION_FILE"].map { URL(fileURLWithPath: $0) }
        #endif
        if file == nil, await !AVCaptureDevice.requestAccess(for: .audio) { throw DictationError.noMicrophone }
        try Task.checkCancellation()

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw DictationError.unsupported }
        let microphone = Microphone(), sound = AsyncStream<AVAudioPCMBuffer>.makeStream()
        self.microphone = microphone
        if let file { try microphone.play(file, format: format, into: sound.continuation) } else { try microphone.start(format: format, into: sound.continuation) }
        phase = .listening

        try await analyzer.start(inputSequence: sound.stream.map { AnalyzerInput(buffer: $0) })
        // Le flux se ferme à l'arrêt du micro : on demande alors la fin de la transcription.
        let ending = Task { try await analyzer.finalizeAndFinishThroughEndOfInput() }
        defer { ending.cancel() }

        var confirmed = "", shown = base
        for try await result in transcriber.results {
            let part = String(result.text.characters)
            let spoken = (confirmed + part).trimmingCharacters(in: .whitespaces)
            if result.isFinal { confirmed += part }
            let next = base.isEmpty ? spoken : base.trimmingCharacters(in: .whitespaces) + " " + spoken
            guard update(shown, next) else { break }
            shown = next
        }
        await analyzer.cancelAndFinishNow()
    }
}

enum DictationError: LocalizedError {
    case unsupported, needsDownload, noMicrophone
    var errorDescription: String? {
        switch self {
        case .unsupported, .needsDownload: tr("Cette langue ne peut pas être transcrite sur ce Mac. Écris ta demande, ou change la langue dans les réglages.", "This language can't be transcribed on this Mac. Type your request, or change the language in Settings.")
        case .noMicrophone: tr("Le micro n'est pas autorisé. Tu peux l'activer dans Réglages Système > Confidentialité > Microphone, ou écrire.", "The microphone isn't allowed. Turn it on in System Settings > Privacy > Microphone, or type.")
        }
    }
}

/// Le son arrive sur un fil dédié : cette classe reste en dehors du fil principal.
private final class Microphone: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var continuation: AsyncStream<AVAudioPCMBuffer>.Continuation?

    func start(format: AVAudioFormat, into continuation: AsyncStream<AVAudioPCMBuffer>.Continuation) throws {
        self.continuation = continuation
        let input = engine.inputNode, source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, let converter = AVAudioConverter(from: source, to: format) else { throw DictationError.noMicrophone }
        converter.primeMethod = .none
        input.installTap(onBus: 0, bufferSize: 4096, format: source) { buffer, _ in
            if let converted = Self.convert(buffer, converter) { continuation.yield(converted) }
        }
        engine.prepare()
        try engine.start()
    }

    /// Pour les essais : lit un fichier son comme si c'était le micro.
    func play(_ url: URL, format: AVAudioFormat, into continuation: AsyncStream<AVAudioPCMBuffer>.Continuation) throws {
        self.continuation = continuation
        let file = try AVAudioFile(forReading: url)
        guard let converter = AVAudioConverter(from: file.processingFormat, to: format) else { throw DictationError.noMicrophone }
        converter.primeMethod = .none
        while file.framePosition < file.length, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) {
            try file.read(into: buffer)
            if let converted = Self.convert(buffer, converter) { continuation.yield(converted) }
        }
        continuation.finish()
    }

    func stop() {
        if engine.isRunning { engine.inputNode.removeTap(onBus: 0); engine.stop() }
        continuation?.finish()
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, _ converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32) else { return nil }
        var isUsed = false
        converter.convert(to: output, error: nil) { _, status in
            status.pointee = isUsed ? .noDataNow : .haveData
            defer { isUsed = true }
            return isUsed ? nil : buffer
        }
        return output.frameLength > 0 ? output : nil
    }
}
