import Foundation
import CoreAudio
import AudioToolbox
import AVFoundation
import Accelerate
import QuartzCore
import os
import AppKit
import Combine

// MARK: - Real-Time Safe Ring Buffer (Never Blocks Audio Thread)

final class RealtimeAudioRingBuffer: @unchecked Sendable {
    private let capacity: Int
    private let left: UnsafeMutablePointer<Float>
    private let right: UnsafeMutablePointer<Float>
    private var writeIndex: Int = 0
    private var readIndex: Int = 0
    private var availableFrames: Int = 0
    private var lock = os_unfair_lock_s()

    private let fftSize = 1024
    private let fftBuf: UnsafeMutablePointer<Float>
    private var fftWritePos: Int = 0
    private var peakTracker: Float = 0
    private var totalFramesSeen: Int = 0

    init(capacity: Int = 32768) {
        self.capacity = capacity
        self.left = .allocate(capacity: capacity)
        self.right = .allocate(capacity: capacity)
        self.fftBuf = .allocate(capacity: fftSize)
        self.left.initialize(repeating: 0, count: capacity)
        self.right.initialize(repeating: 0, count: capacity)
        self.fftBuf.initialize(repeating: 0, count: fftSize)
    }

    deinit {
        left.deallocate()
        right.deallocate()
        fftBuf.deallocate()
    }

    func reset() {
        os_unfair_lock_lock(&lock)
        writeIndex = 0
        readIndex = 0
        availableFrames = 0
        peakTracker = 0
        totalFramesSeen = 0
        os_unfair_lock_unlock(&lock)
    }

    /// Called strictly on CoreAudio IOProc real-time thread
    func writeFromCoreAudio(_ bufferList: UnsafePointer<AudioBufferList>) {
        guard os_unfair_lock_trylock(&lock) else { return }
        defer { os_unfair_lock_unlock(&lock) }

        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: bufferList))
        guard !abl.isEmpty else { return }

        if abl.count == 1, let data = abl[0].mData {
            let channels = max(1, Int(abl[0].mNumberChannels))
            let totalFloats = Int(abl[0].mDataByteSize) / MemoryLayout<Float>.size
            let frames = totalFloats / channels
            let ptr = data.assumingMemoryBound(to: Float.self)

            for f in 0..<frames {
                let l = ptr[f * channels]
                let r = channels > 1 ? ptr[f * channels + 1] : l
                pushSample(l, r)
            }
        } else if abl.count >= 2, let lData = abl[0].mData, let rData = abl[1].mData {
            let frames = Int(abl[0].mDataByteSize) / MemoryLayout<Float>.size
            let lPtr = lData.assumingMemoryBound(to: Float.self)
            let rPtr = rData.assumingMemoryBound(to: Float.self)
            for f in 0..<frames {
                pushSample(lPtr[f], rPtr[f])
            }
        }
    }

    @inline(__always)
    private func pushSample(_ l: Float, _ r: Float) {
        let mono = 0.5 * (l + r)
        let absVal = abs(mono)
        if absVal > peakTracker { peakTracker = absVal }
        totalFramesSeen &+= 1

        fftBuf[fftWritePos] = mono
        fftWritePos = (fftWritePos + 1) % fftSize

        left[writeIndex] = l
        right[writeIndex] = r
        writeIndex = (writeIndex + 1) % capacity
        if availableFrames < capacity {
            availableFrames += 1
        } else {
            readIndex = (readIndex + 1) % capacity
        }
    }

    /// Called on AVAudioSourceNode render thread (for live Audio FX playback)
    func readInto(leftOut: UnsafeMutablePointer<Float>, rightOut: UnsafeMutablePointer<Float>?, frameCount: Int) {
        guard os_unfair_lock_trylock(&lock) else {
            memset(leftOut, 0, frameCount * MemoryLayout<Float>.size)
            if let r = rightOut { memset(r, 0, frameCount * MemoryLayout<Float>.size) }
            return
        }
        defer { os_unfair_lock_unlock(&lock) }

        let maxLag = 6144
        if availableFrames > maxLag {
            let skip = availableFrames - 2048
            readIndex = (readIndex + skip) % capacity
            availableFrames -= skip
        }

        for i in 0..<frameCount {
            if availableFrames > 0 {
                let l = left[readIndex]
                let r = right[readIndex]
                readIndex = (readIndex + 1) % capacity
                availableFrames -= 1
                leftOut[i] = l
                rightOut?[i] = r
            } else {
                leftOut[i] = 0
                rightOut?[i] = 0
            }
        }
    }

    func copyLatestFFTWindow(into dest: inout [Float]) -> (peak: Float, framesSeen: Int) {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }

        let count = min(dest.count, fftSize)
        var idx = (fftWritePos - count + fftSize) % fftSize
        for i in 0..<count {
            dest[i] = fftBuf[idx]
            idx = (idx + 1) % fftSize
        }
        return (peakTracker, totalFramesSeen)
    }
}

// MARK: - Tap Planning

/// What the audio tap should be doing for the current settings and player.
struct AudioTapPlan: Equatable {
    /// Set only for Audio FX: the one app whose sound is muted and replayed through the effects.
    let effectsTarget: String?

    var usesEffects: Bool { effectsTarget != nil }

    /// Returns nil when no tap is needed. Effects never apply to anything but the music player,
    /// so calls, videos and alerts keep their original sound.
    static func make(beatSync: Bool, effects: Bool, source: MusicSource) -> AudioTapPlan? {
        if effects {
            switch source {
            case .spotify: return AudioTapPlan(effectsTarget: "com.spotify.client")
            case .appleMusic: return AudioTapPlan(effectsTarget: "com.apple.Music")
            case .none: break
            }
        }
        return beatSync ? AudioTapPlan(effectsTarget: nil) : nil
    }
}

enum AudioTapError: LocalizedError {
    case playerNotFound

    var errorDescription: String? {
        "Audio FX starts when your music player begins playing"
    }
}

// MARK: - Non-MainActor CoreAudio HAL Controller (macOS 14.2+)

final class CoreAudioTapController: @unchecked Sendable {
    private let controlQueue = DispatchQueue(label: "com.tunn.coreaudio.control")
    private let ioQueue = DispatchQueue(label: "com.tunn.coreaudio.io", qos: .userInteractive)
    private let ringBuffer: RealtimeAudioRingBuffer

    private var tapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?

    init(ringBuffer: RealtimeAudioRingBuffer) {
        self.ringBuffer = ringBuffer
    }

    @available(macOS 14.2, *)
    func start(plan: AudioTapPlan, completion: @escaping @Sendable (Result<Double, Error>) -> Void) {
        controlQueue.async { [weak self] in
            guard let self = self else { return }
            self.teardownLocked()
            do {
                let sampleRate = try self.createTapLocked(plan: plan)
                completion(.success(sampleRate))
            } catch {
                completion(.failure(error))
            }
        }
    }

    func stop() {
        controlQueue.async { [weak self] in
            self?.teardownLocked()
        }
    }

    /// For app termination, where queued work would never run.
    func stopAndWait() {
        controlQueue.sync { teardownLocked() }
    }

    @available(macOS 14.2, *)
    private func createTapLocked(plan: AudioTapPlan) throws -> Double {
        let tapDesc: CATapDescription
        if let bundleID = plan.effectsTarget {
            guard let targetObj = Self.findProcessObject(bundleID: bundleID) else {
                throw AudioTapError.playerNotFound
            }
            tapDesc = CATapDescription(stereoMixdownOfProcesses: [targetObj])
            tapDesc.muteBehavior = .mutedWhenTapped
        } else {
            var excluded: [AudioObjectID] = []
            if let myObj = Self.translatePIDToProcessObject(ProcessInfo.processInfo.processIdentifier) {
                excluded.append(myObj)
            }
            tapDesc = CATapDescription(stereoGlobalTapButExcludeProcesses: excluded)
            tapDesc.muteBehavior = .unmuted
        }

        let tapUUID = UUID()
        tapDesc.uuid = tapUUID
        tapDesc.isPrivate = true

        var createdTapID = AudioObjectID(kAudioObjectUnknown)
        let tapErr = AudioHardwareCreateProcessTap(tapDesc, &createdTapID)
        guard tapErr == noErr else {
            throw NSError(domain: "Tunn.Audio", code: Int(tapErr), userInfo: [
                NSLocalizedDescriptionKey: "Could not create system audio tap (OSStatus \(tapErr)). Grant System Audio Recording in Privacy & Security."
            ])
        }

        var format = AudioStreamBasicDescription()
        var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var formatAddr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(createdTapID, &formatAddr, 0, nil, &formatSize, &format)
        let sampleRate = format.mSampleRate > 8000 ? format.mSampleRate : 48000.0

        let outputID = Self.defaultOutputDeviceID()
        let outputUID = Self.deviceUID(of: outputID) ?? ""

        let aggregateDict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Tunn Private Tap",
            kAudioAggregateDeviceUIDKey: "com.tunn.tap.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUUID.uuidString,
                    kAudioSubTapDriftCompensationKey: true
                ]
            ]
        ]

        var createdAggID = AudioObjectID(kAudioObjectUnknown)
        let aggErr = AudioHardwareCreateAggregateDevice(aggregateDict as CFDictionary, &createdAggID)
        guard aggErr == noErr else {
            AudioHardwareDestroyProcessTap(createdTapID)
            throw NSError(domain: "Tunn.Audio", code: Int(aggErr), userInfo: [
                NSLocalizedDescriptionKey: "Failed to build private aggregate device (OSStatus \(aggErr))."
            ])
        }

        var procID: AudioDeviceIOProcID?
        let rb = self.ringBuffer
        let procErr = AudioDeviceCreateIOProcIDWithBlock(&procID, createdAggID, ioQueue) { _, inInputData, _, _, _ in
            rb.writeFromCoreAudio(inInputData)
        }

        guard procErr == noErr, let validProc = procID else {
            AudioHardwareDestroyAggregateDevice(createdAggID)
            AudioHardwareDestroyProcessTap(createdTapID)
            throw NSError(domain: "Tunn.Audio", code: Int(procErr), userInfo: [
                NSLocalizedDescriptionKey: "Failed to start audio IO callback (OSStatus \(procErr))."
            ])
        }

        let startErr = AudioDeviceStart(createdAggID, validProc)
        guard startErr == noErr else {
            AudioDeviceDestroyIOProcID(createdAggID, validProc)
            AudioHardwareDestroyAggregateDevice(createdAggID)
            AudioHardwareDestroyProcessTap(createdTapID)
            throw NSError(domain: "Tunn.Audio", code: Int(startErr), userInfo: [
                NSLocalizedDescriptionKey: "AudioDeviceStart failed (OSStatus \(startErr))."
            ])
        }

        self.tapID = createdTapID
        self.aggregateID = createdAggID
        self.ioProcID = validProc
        return sampleRate
    }

    private func teardownLocked() {
        // Strict teardown order required by CoreAudio HAL
        if let proc = ioProcID, aggregateID != AudioObjectID(kAudioObjectUnknown) {
            AudioDeviceStop(aggregateID, proc)
            AudioDeviceDestroyIOProcID(aggregateID, proc)
            ioProcID = nil
        }
        if aggregateID != AudioObjectID(kAudioObjectUnknown) {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != AudioObjectID(kAudioObjectUnknown) {
            if #available(macOS 14.2, *) {
                AudioHardwareDestroyProcessTap(tapID)
            }
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    private static func defaultOutputDeviceID() -> AudioObjectID {
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID)
        return deviceID
    }

    private static func deviceUID(of deviceID: AudioObjectID) -> String? {
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let err = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &uid)
        guard err == noErr else { return nil }
        return uid?.takeRetainedValue() as String?
    }

    @available(macOS 14.2, *)
    private static func translatePIDToProcessObject(_ pid: pid_t) -> AudioObjectID? {
        var pidVal = pid
        var objID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let err = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            UInt32(MemoryLayout<pid_t>.size),
            &pidVal,
            &size,
            &objID
        )
        return (err == noErr && objID != AudioObjectID(kAudioObjectUnknown)) ? objID : nil
    }

    @available(macOS 14.2, *)
    private static func findProcessObject(bundleID: String) -> AudioObjectID? {
        var size: UInt32 = 0
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return nil }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var list = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &list) == noErr else {
            return nil
        }

        for obj in list {
            var bID: Unmanaged<CFString>?
            var bSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var bAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyBundleID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(obj, &bAddr, 0, nil, &bSize, &bID) == noErr,
               let str = bID?.takeRetainedValue() as String?,
               str == bundleID {
                return obj
            }
        }
        return nil
    }
}

// MARK: - MainActor ViewModel: FFT Beat Detector + Live AVAudioEngine FX

@MainActor
final class AudioSyncEngine: ObservableObject {
    // High-frequency live meter readings are intentionally NOT @Published so they never trigger
    // 1,700+/sec SwiftUI view-tree invalidations; Metal shaders, Canvases, and active kinetic words
    // sample them directly on their own render cadence.
    var bass: Double = 0
    var mids: Double = 0
    var highs: Double = 0
    var energy: Double = 0
    var beatPulse: Double = 0
    var spectrum: [Double] = Array(repeating: 0, count: 24)
    @Published var status: AudioTapStatus = .inactive
    @Published var statusDetail: String = "Idle"

    private let ringBuffer: RealtimeAudioRingBuffer
    private let tapController: CoreAudioTapController
    private var isTapRunning: Bool = false
    /// The plan that is running, starting, or last failed. Prevents restart loops on every settings change.
    private var activePlan: AudioTapPlan?
    /// Identifies the newest start or stop, so a slow start cannot report success after a stop.
    private var generation = 0
    private var cancellables: Set<AnyCancellable> = []
    private var outputDeviceListener: AudioObjectPropertyListenerBlock?
    private var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    /// Why effects stepped aside. The original sound plays while this is set.
    private enum EffectsBlock { case playerMissing, silent }
    private var effectsBlock: EffectsBlock?
    private var missingPlayerRetries = 0
    private var playerSource: MusicSource = .none
    private var silentSince: CFTimeInterval?
    private var engineObserver: AnyCancellable?

    private static let maxMissingPlayerRetries = 5
    private static let missingPlayerRetryDelay = 1.0
    private static let sourceLossGrace = 2.5
    private static let silenceWarningDelay = 3.0
    private static let silenceEffectsDelay = 8.0

    private var isProcessingEffects: Bool { isTapRunning && activePlan?.usesEffects == true }

    // Live Audio FX Engine (Slowed+Reverb, Nightcore, 8D, Bass Boost, Echo, 10-band EQ)
    private var fxEngine: AVAudioEngine?
    private var fxSourceNode: AVAudioSourceNode?
    private var fxTimePitch = AVAudioUnitTimePitch()
    private var fxEQ = AVAudioUnitEQ(numberOfBands: 10)
    private var fxReverb = AVAudioUnitReverb()
    private var fxDelay = AVAudioUnitDelay()
    private var fxPannerMixer = AVAudioMixerNode()
    private var spatialPhase: Double = 0

    // FFT & Beat detection state
    private let fftSize = 1024
    private let log2n = vDSP_Length(10)
    private var fftSetup: FFTSetup?
    private var hannWindow: [Float] = []
    private var timeSamples: [Float] = []
    private var windowedBuf: [Float] = []
    private var realpBuf: [Float] = []
    private var imagpBuf: [Float] = []
    private var magnitudesBuf: [Float] = []
    private var rollingBassAvg: Double = 0.05
    private var analysisTimer: Timer?
    private weak var settings: AppSettings?
    private weak var musicMonitor: MusicMonitor?

    init() {
        let rb = RealtimeAudioRingBuffer()
        self.ringBuffer = rb
        self.tapController = CoreAudioTapController(ringBuffer: rb)
        self.fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        self.hannWindow = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&self.hannWindow, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        self.timeSamples = [Float](repeating: 0, count: fftSize)
        self.windowedBuf = [Float](repeating: 0, count: fftSize)
        self.realpBuf = [Float](repeating: 0, count: fftSize / 2)
        self.imagpBuf = [Float](repeating: 0, count: fftSize / 2)
        self.magnitudesBuf = [Float](repeating: 0, count: fftSize / 2)
        configureEQBands()
    }

    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }

    private func configureEQBands() {
        for (i, freq) in AppSettings.eqFrequencies.enumerated() {
            let band = fxEQ.bands[i]
            band.filterType = .parametric
            band.frequency = freq
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
        fxReverb.loadFactoryPreset(.largeHall2)
        fxReverb.wetDryMix = 0
        fxDelay.delayTime = 0.28
        fxDelay.feedback = 38
        fxDelay.lowPassCutoff = 6500
        fxDelay.wetDryMix = 0
    }

    func bind(settings: AppSettings, musicMonitor: MusicMonitor) {
        self.settings = settings
        self.musicMonitor = musicMonitor
        playerSource = musicMonitor.currentTrack.source
        observeChanges(settings: settings, music: musicMonitor)
        startAnalysisLoop()
        reconfigureTapIfNeeded()
    }

    private func observeChanges(settings: AppSettings, music: MusicMonitor) {
        cancellables.removeAll()

        // Dispatch main queue, not RunLoop.main, so effects follow a slider while it is being dragged.
        settings.objectWillChange
            .debounce(for: .milliseconds(80), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.reconfigureTapIfNeeded() }
            .store(in: &cancellables)

        // One failed poll looks like "no player". Wait before dropping effects for it.
        music.$currentTrack
            .map(\.source)
            .removeDuplicates()
            .map { source in
                Just(source).delay(for: .seconds(source == .none ? Self.sourceLossGrace : 0), scheduler: DispatchQueue.main)
            }
            .switchToLatest()
            .removeDuplicates()
            .sink { [weak self] source in
                guard let self, self.playerSource != source else { return }
                self.playerSource = source
                self.retryMissingPlayer()
                self.reconfigureTapIfNeeded()
            }
            .store(in: &cancellables)

        music.$currentTrack
            .map(\.id)
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.retryMissingPlayer() }
            .store(in: &cancellables)

        // The player registers with Core Audio when sound starts, so retry a waiting tap on play.
        music.$isPlaying
            .removeDuplicates()
            .filter { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.retryMissingPlayer() }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
            .store(in: &cancellables)

        observeOutputDevice()
    }

    /// The tap is tied to one output device. Follow the user to headphones, speakers or AirPlay.
    private func observeOutputDevice() {
        guard outputDeviceListener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.activePlan != nil else { return }
                self.reconnect()
            }
        }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let result = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, listener
        )
        if result == noErr { outputDeviceListener = listener }
    }

    private func retryMissingPlayer() {
        guard effectsBlock == .playerMissing else { return }
        effectsBlock = nil
        missingPlayerRetries = 0
        reconfigureTapIfNeeded()
    }

    /// Turns effects off without changing the user's setting, so the player is never left muted.
    private func blockEffects(_ reason: EffectsBlock, detail: String) {
        effectsBlock = reason
        reconfigureTapIfNeeded()
        status = reason == .silent ? .silentPermissionSuspected : .waitingForPlayer
        statusDetail = detail
    }

    /// Restarts the tap even if the settings have not changed.
    func reconnect() {
        activePlan = nil
        effectsBlock = nil
        missingPlayerRetries = 0
        reconfigureTapIfNeeded()
    }

    func reconfigureTapIfNeeded() {
        guard let settings = settings else { return }
        if !settings.audioFXEnabled { effectsBlock = nil }
        guard let plan = AudioTapPlan.make(
            beatSync: settings.beatSyncEnabled, effects: settings.audioFXEnabled && effectsBlock == nil, source: playerSource
        ) else {
            if activePlan != nil || isTapRunning { stopTapAndFX() }
            guard effectsBlock == nil else { return }
            let waiting = settings.audioFXEnabled
            status = waiting ? .waitingForPlayer : .inactive
            statusDetail = waiting ? "Play a song to hear Audio FX" : "Beat sync and Audio FX are off"
            return
        }

        guard #available(macOS 14.2, *) else {
            status = .unsupportedOS
            statusDetail = "System audio tap requires macOS 14.2 or later"
            return
        }
        if plan == activePlan {
            applyLiveFXParameters()
        } else {
            startTap(plan)
        }
    }

    func applyLiveFXParameters() {
        guard let s = settings else { return }
        fxTimePitch.pitch = s.fxPitchCents
        fxTimePitch.rate = 1.0 // Real-time tap stays 1.0x to avoid live stream drift
        fxReverb.wetDryMix = s.fxReverbWet
        fxDelay.wetDryMix = s.fxDelayWet
        for (i, gain) in s.eqBands.enumerated() where i < fxEQ.bands.count {
            fxEQ.bands[i].gain = gain
        }
        if !s.fxSpatial8DEnabled {
            fxPannerMixer.pan = 0
        }
    }

    func stopTapAndFX(waitUntilDone: Bool = false) {
        generation += 1
        stopFXEngine()
        if waitUntilDone { tapController.stopAndWait() } else { tapController.stop() }
        isTapRunning = false
        activePlan = nil
    }

    @available(macOS 14.2, *)
    private func startTap(_ plan: AudioTapPlan) {
        generation += 1
        let current = generation
        activePlan = plan
        isTapRunning = false
        silentSince = nil
        stopFXEngine()
        ringBuffer.reset()

        tapController.start(plan: plan) { [weak self] result in
            Task { @MainActor in
                guard let self, self.generation == current else { return }
                self.finishStart(result, plan: plan)
            }
        }
    }

    private func finishStart(_ result: Result<Double, Error>, plan: AudioTapPlan) {
        switch result {
        case .success(let sampleRate):
            isTapRunning = true
            // A beat-only tap standing in for blocked effects must keep explaining why.
            if effectsBlock == nil { showRunningStatus() }
            if plan.usesEffects { missingPlayerRetries = 0 }
            // If the effects engine cannot play, release the tap. Otherwise the player stays muted.
            if plan.usesEffects && !startFXEngine(sampleRate: sampleRate) {
                tapController.stop()
                isTapRunning = false
            }
        case .failure(let error):
            status = error is AudioTapError ? .waitingForPlayer : .error
            statusDetail = error.localizedDescription
            if error is AudioTapError { scheduleMissingPlayerRetry(detail: error.localizedDescription) }
        }
    }

    /// A player can report "playing" shortly before Core Audio knows about it.
    private func scheduleMissingPlayerRetry(detail: String) {
        guard missingPlayerRetries < Self.maxMissingPlayerRetries else {
            blockEffects(.playerMissing, detail: detail)
            return
        }
        missingPlayerRetries += 1
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.missingPlayerRetryDelay) { [weak self] in
            guard let self, self.generation == current else { return }
            self.activePlan = nil
            self.reconfigureTapIfNeeded()
        }
    }

    private func showRunningStatus() {
        status = isProcessingEffects ? .fxActive : .active
        statusDetail = isProcessingEffects
            ? "Processing live Audio FX and beat sync"
            : "Analyzing system audio on this Mac"
    }

    private func startFXEngine(sampleRate: Double) -> Bool {
        stopFXEngine()
        let engine = AVAudioEngine()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            status = .error
            statusDetail = "Audio FX does not support this output format"
            return false
        }

        let rb = self.ringBuffer
        let sourceNode = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let count = Int(frameCount)
            if abl.count >= 2,
               let lPtr = abl[0].mData?.assumingMemoryBound(to: Float.self),
               let rPtr = abl[1].mData?.assumingMemoryBound(to: Float.self) {
                rb.readInto(leftOut: lPtr, rightOut: rPtr, frameCount: count)
            } else if abl.count == 1,
                      let lPtr = abl[0].mData?.assumingMemoryBound(to: Float.self) {
                rb.readInto(leftOut: lPtr, rightOut: nil, frameCount: count)
            }
            return noErr
        }

        engine.attach(sourceNode)
        engine.attach(fxTimePitch)
        engine.attach(fxEQ)
        engine.attach(fxReverb)
        engine.attach(fxDelay)
        engine.attach(fxPannerMixer)

        engine.connect(sourceNode, to: fxTimePitch, format: format)
        engine.connect(fxTimePitch, to: fxEQ, format: format)
        engine.connect(fxEQ, to: fxReverb, format: format)
        engine.connect(fxReverb, to: fxDelay, format: format)
        engine.connect(fxDelay, to: fxPannerMixer, format: format)
        engine.connect(fxPannerMixer, to: engine.mainMixerNode, format: format)

        applyLiveFXParameters()

        do {
            try engine.start()
            fxEngine = engine
            fxSourceNode = sourceNode
            // The engine stops itself when the device format changes, for example when AirPods join a call.
            engineObserver = NotificationCenter.default
                .publisher(for: .AVAudioEngineConfigurationChange, object: engine)
                .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
                .sink { [weak self, weak engine] _ in
                    guard let self, let engine, self.fxEngine === engine, !engine.isRunning else { return }
                    self.reconnect()
                }
            return true
        } catch {
            status = .error
            statusDetail = "Audio FX could not start: \(error.localizedDescription)"
            return false
        }
    }

    private func stopFXEngine() {
        engineObserver = nil
        if let engine = fxEngine {
            engine.stop()
            // The effect units are reused. A node may only belong to one engine at a time.
            let nodes: [AVAudioNode?] = [fxSourceNode, fxTimePitch, fxEQ, fxReverb, fxDelay, fxPannerMixer]
            nodes.compactMap { $0 }.forEach(engine.detach)
        }
        fxEngine = nil
        fxSourceNode = nil
    }

    // MARK: - 30Hz FFT & Beat Analysis Loop (Zero Heap Allocations, Idle-Zero When Paused)

    private func startAnalysisLoop() {
        analysisTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.analyzeFrame()
            }
        }
        timer.tolerance = 0.008
        RunLoop.main.add(timer, forMode: .common)
        analysisTimer = timer
    }

    private func analyzeFrame() {
        guard let settings = settings else { return }

        if settings.audioFXEnabled && settings.fxSpatial8DEnabled {
            spatialPhase += (1.0 / 30.0) * Double(settings.fxSpatial8DSpeed) * 2.0 * .pi
            fxPannerMixer.pan = Float(sin(spatialPhase) * 0.92)
        }

        let isPlaying = musicMonitor?.isPlaying ?? false
        guard isPlaying else {
            silentSince = nil
            // Once decayed to silence, stay completely idle at 0% CPU
            guard bass > 0.001 || mids > 0.001 || highs > 0.001 || beatPulse > 0.001 else { return }
            bass *= 0.72
            mids *= 0.72
            highs *= 0.72
            energy *= 0.72
            beatPulse *= 0.68
            if bass <= 0.001 { bass = 0; mids = 0; highs = 0; energy = 0; beatPulse = 0 }
            for i in spectrum.indices {
                spectrum[i] = spectrum[i] > 0.001 ? spectrum[i] * 0.68 : 0
            }
            return
        }

        let (peak, _) = ringBuffer.copyLatestFFTWindow(into: &timeSamples)
        checkForSilence(peak: peak)

        if settings.beatSyncEnabled && isTapRunning && peak >= 0.0004, let setup = fftSetup {
            vDSP_vmul(timeSamples, 1, hannWindow, 1, &windowedBuf, 1, vDSP_Length(fftSize))

            let halfN = fftSize / 2
            realpBuf.withUnsafeMutableBufferPointer { rBuf in
                imagpBuf.withUnsafeMutableBufferPointer { iBuf in
                    var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                    windowedBuf.withUnsafeBufferPointer { wBuf in
                        wBuf.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { complexPtr in
                            vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(halfN))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, &magnitudesBuf, 1, vDSP_Length(halfN))
                }
            }

            let sens = settings.beatSensitivity
            let rawBass = bandAverage(magnitudesBuf, from: 1, to: 8) * sens
            let rawMids = bandAverage(magnitudesBuf, from: 8, to: 64) * sens
            let rawHighs = bandAverage(magnitudesBuf, from: 64, to: 220) * sens

            bass = smooth(current: bass, target: min(1.0, rawBass), attack: 0.55, release: 0.22)
            mids = smooth(current: mids, target: min(1.0, rawMids), attack: 0.50, release: 0.24)
            highs = smooth(current: highs, target: min(1.0, rawHighs), attack: 0.55, release: 0.26)
            energy = min(1.0, bass * 0.5 + mids * 0.35 + highs * 0.15)

            rollingBassAvg = rollingBassAvg * 0.94 + bass * 0.06
            if bass > rollingBassAvg * 1.26 && bass > 0.18 {
                beatPulse = min(1.0, max(beatPulse, (bass - rollingBassAvg) * 3.2))
            } else {
                beatPulse *= 0.78
            }

            // Reduce Motion: keep gentle level changes, remove flashes and jolts.
            if reduceMotion { beatPulse = 0 }

            for bar in 0..<24 {
                let lo = max(1, Int(pow(Double(halfN - 1), Double(bar) / 24.0)))
                let hi = max(lo + 1, Int(pow(Double(halfN - 1), Double(bar + 1) / 24.0)))
                let val = min(1.0, bandAverage(magnitudesBuf, from: lo, to: min(halfN, hi)) * sens * 1.15)
                spectrum[bar] = smooth(current: spectrum[bar], target: val, attack: 0.60, release: 0.26)
            }
        } else {
            let t = CACurrentMediaTime()
            let calm = 0.22 + 0.12 * sin(t * 1.4)
            bass = smooth(current: bass, target: calm, attack: 0.16, release: 0.16)
            mids = smooth(current: mids, target: 0.18 + 0.10 * cos(t * 1.1), attack: 0.16, release: 0.16)
            highs = smooth(current: highs, target: 0.14 + 0.08 * sin(t * 1.9), attack: 0.16, release: 0.16)
            energy = bass
            beatPulse *= 0.78
            for i in 0..<24 {
                let wave = 0.14 + 0.12 * abs(sin(t * 1.8 + Double(i) * 0.32))
                spectrum[i] = smooth(current: spectrum[i], target: wave, attack: 0.18, release: 0.18)
            }
        }
    }

    /// macOS delivers silence when System Audio Recording is not allowed. Only time spent playing counts.
    private func checkForSilence(peak: Float) {
        guard isTapRunning else { return }
        guard peak < 0.0002 else {
            silentSince = nil
            if status == .silentPermissionSuspected && effectsBlock == nil { showRunningStatus() }
            return
        }
        let now = CACurrentMediaTime()
        let started = silentSince ?? now
        silentSince = started
        let elapsed = now - started
        let detail = "No sound received. Allow Tunn under System Audio Recording, then press Reconnect"
        if isProcessingEffects {
            if elapsed > Self.silenceEffectsDelay { blockEffects(.silent, detail: detail) }
        } else if elapsed > Self.silenceWarningDelay && status != .silentPermissionSuspected {
            status = .silentPermissionSuspected
            statusDetail = detail
        }
    }

    private func bandAverage(_ mags: [Float], from lo: Int, to hi: Int) -> Double {
        guard hi > lo, lo >= 0, hi <= mags.count else { return 0 }
        var sum: Float = 0
        for i in lo..<hi { sum += sqrtf(max(0, mags[i])) }
        let mean = sum / Float(hi - lo)
        return Double(log1p(mean * 0.35) / 3.2)
    }

    private func smooth(current: Double, target: Double, attack: Double, release: Double) -> Double {
        let coeff = target > current ? attack : release
        return current + (target - current) * coeff
    }
}
