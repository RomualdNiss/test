import AVFoundation
import Speech
import SwiftUI

/// La dictée de la barre Fadio : le micro écoute, la transcription arrive en direct dans le champ, puis
/// la phrase passe par le même parseur que le texte tapé (`BarParser`). Reconnaissance sur l'iPhone quand
/// il la permet ; rien n'est gardé.
@MainActor
@Observable
final class VoiceInput {
    enum Phase: Equatable {
        case idle
        /// Permissions et démarrage du micro.
        case starting
        case listening
        /// Le micro est coupé ; on attend la dernière transcription.
        case finishing
    }

    enum Failure: Equatable {
        /// Micro ou reconnaissance vocale refusés : on propose d'ouvrir Réglages.
        case denied
        /// Pas de reconnaissance pour cette langue, ou service indisponible.
        case unavailable
        /// Un appel, une autre app a pris le micro.
        case interrupted
        /// Rien entendu, ou la reconnaissance a échoué.
        case nothingHeard
    }

    private(set) var phase: Phase = .idle
    private(set) var failure: Failure?
    /// Ce qui a été compris jusqu'ici.
    private(set) var transcript = ""
    /// Le volume de la voix, de 0 à 1, pour animer le bouton.
    private(set) var level: Double = 0

    var isActive: Bool { phase != .idle }

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var interruptionObserver: NSObjectProtocol?
    private var silenceTimer: Task<Void, Never>?
    private var tapInstalled = false

    /// Au bout de ce silence après une phrase, la dictée se termine seule.
    private let pauseToFinish: Double = 2.2
    /// Sans un mot au bout de ce délai, on arrête.
    private let waitForFirstWord: Double = 8

    func start() async {
        guard phase == .idle else { return }
        failure = nil
        transcript = ""
        level = 0
        phase = .starting

        guard await Self.authorize() else {
            phase = .idle
            failure = .denied
            return
        }
        guard phase == .starting else { return } // annulé pendant la demande de permission
        guard let recognizer = SFSpeechRecognizer(locale: Self.speechLocale), recognizer.isAvailable else {
            phase = .idle
            failure = .unavailable
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.taskHint = .dictation
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }
            self.request = request

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceError.noMicrophone }
            Self.installTap(on: input, format: format, request: request) { [weak self] level in
                Task { @MainActor in self?.level = level }
            }
            tapInstalled = true
            engine.prepare()
            try engine.start()

            task = Self.recognize(with: recognizer, request: request) { [weak self] text, isFinal, failed in
                Task { @MainActor in self?.receive(text: text, isFinal: isFinal, failed: failed) }
            }
            observeInterruptions()
            phase = .listening
            armTimer(after: waitForFirstWord)
        } catch {
            stopAudio()
            task?.cancel()
            task = nil
            request = nil
            phase = .idle
            failure = .unavailable
        }
    }

    /// « Terminé » : on coupe le micro et on garde ce qui a été compris.
    func finish() {
        guard phase == .listening || phase == .starting else { return }
        if phase == .starting {
            phase = .idle
            return
        }
        phase = .finishing
        silenceTimer?.cancel()
        request?.endAudio()
        stopAudio()
        // Filet : si la reconnaissance ne rend jamais sa version finale, on rend la main quand même.
        silenceTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.complete()
        }
    }

    /// « Annuler » : on oublie tout.
    func cancel() {
        guard phase != .idle else { return }
        silenceTimer?.cancel()
        task?.cancel()
        stopAudio()
        transcript = ""
        complete()
    }

    func clearFailure() { failure = nil }

    // MARK: Réception

    private func receive(text: String?, isFinal: Bool, failed: Bool) {
        guard phase != .idle else { return }
        if let text, !text.isEmpty {
            transcript = text
            if phase == .listening { armTimer(after: pauseToFinish) }
        }
        if isFinal || failed {
            if failed && transcript.isEmpty && phase == .listening {
                failure = .nothingHeard
            }
            complete()
        }
    }

    private func armTimer(after seconds: Double) {
        silenceTimer?.cancel()
        silenceTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.phase == .listening else { return }
            if self.transcript.isEmpty {
                self.failure = .nothingHeard
                self.cancel()
            } else {
                self.finish()
            }
        }
    }

    private func complete() {
        silenceTimer?.cancel()
        silenceTimer = nil
        stopAudio()
        task = nil
        request = nil
        level = 0
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        phase = .idle
    }

    private func stopAudio() {
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func observeInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.phase == .listening else { return }
                if self.transcript.isEmpty {
                    self.failure = .interrupted
                    self.cancel()
                } else {
                    self.finish()
                }
            }
        }
    }

    // MARK: Hors de l'acteur principal (fil audio, file de la reconnaissance)

    private enum VoiceError: Error { case noMicrophone }

    /// La langue de l'app (français par défaut), avec la région de l'iPhone si elle correspond.
    private static var speechLocale: Locale {
        let language = Bundle.main.preferredLocalizations.first ?? "fr"
        if Locale.current.language.languageCode?.identifier == language { return Locale.current }
        return Locale(identifier: language == "en" ? "en-US" : "fr-FR")
    }

    nonisolated private static func authorize() async -> Bool {
        let speech = await withCheckedContinuation { (continuation: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speech == .authorized else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    nonisolated private static func installTap(on node: AVAudioInputNode, format: AVAudioFormat,
                                               request: SFSpeechAudioBufferRecognitionRequest,
                                               level: @escaping @Sendable (Double) -> Void) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            level(loudness(of: buffer))
        }
    }

    nonisolated private static func recognize(with recognizer: SFSpeechRecognizer,
                                              request: SFSpeechAudioBufferRecognitionRequest,
                                              update: @escaping @Sendable (String?, Bool, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            update(result?.bestTranscription.formattedString, result?.isFinal ?? false, error != nil)
        }
    }

    /// Le volume d'un morceau de son, ramené entre 0 (silence) et 1.
    nonisolated private static func loudness(of buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0] else { return 0 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<count { sum += samples[index] * samples[index] }
        let rms = (sum / Float(count)).squareRoot()
        let decibels = 20 * log10(max(rms, 0.000_01))
        return Double(min(max((decibels + 50) / 50, 0), 1))
    }
}
