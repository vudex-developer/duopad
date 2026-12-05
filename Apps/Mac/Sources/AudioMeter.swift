import Foundation
import CoreAudio
import DuoPadKit

/// Measures how loud the Mac's sound output is, for the meter on the phone.
///
/// It listens through a Core Audio process tap of everything the Mac plays
/// (macOS asks for the System Audio Recording permission the first time).
/// Samples never leave this class: only `AudioLevels` come out.
///
/// A running tap keeps the Mac from going to sleep, so the tap exists only
/// while some other app is playing sound. Twice a second the meter asks
/// Core Audio whether any other process has output running; the tap is
/// built when one does and taken down a few seconds after the last stops.
final class AudioMeter: @unchecked Sendable {
    enum State: Equatable {
        case off
        /// Started, but nothing is playing, so there is no tap.
        case idle
        /// Running, but nothing other than silence has arrived yet. That is
        /// also what a refused permission looks like.
        case waiting
        case live
        case failed
    }

    /// Both are called on the main queue.
    var onLevels: ((AudioLevels) -> Void)?
    var onState: ((State) -> Void)?

    private static let ringSize = 2048
    private static let interval = 0.05
    private static let watchInterval = 0.5
    /// How long after playback ends the tap is kept, to bridge short gaps.
    private static let linger = 3.0

    /// Everything below is touched only on `queue`, except the ring, which
    /// the IO block and the analysis share under `lock`.
    private let queue = DispatchQueue(label: "app.duopad.audiometer")
    private let ioQueue = DispatchQueue(label: "app.duopad.audiometer.io", qos: .userInteractive)
    private let lock = NSLock()
    private var ring = [Float](repeating: 0, count: AudioMeter.ringSize)
    private var writeIndex = 0
    private var heardSound = false

    private var wanted = false
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var sampleRate = 48_000.0
    private var timer: DispatchSourceTimer?
    private var watchTimer: DispatchSourceTimer?
    private var built = false
    private var buildFailed = false
    private var lastPlayback = Date.distantPast
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var state = State.off

    func start() {
        queue.async {
            guard !self.wanted else { return }
            self.wanted = true
            self.buildFailed = false
            self.watchDefaultOutput()
            self.publish(.idle)
            let watch = DispatchSource.makeTimerSource(queue: self.queue)
            watch.schedule(deadline: .now(), repeating: Self.watchInterval)
            watch.setEventHandler { [weak self] in self?.watch() }
            watch.resume()
            self.watchTimer = watch
        }
    }

    func stop() {
        queue.async {
            guard self.wanted else { return }
            self.wanted = false
            self.watchTimer?.cancel()
            self.watchTimer = nil
            self.unwatchDefaultOutput()
            self.tearDown()
            self.publish(.off)
        }
    }

    // MARK: Playback watch

    private func watch() {
        guard wanted else { return }
        if Self.anotherProcessIsPlaying() {
            lastPlayback = Date()
            if !built, !buildFailed { build() }
        } else {
            // A new playback gets a fresh try after a failure.
            buildFailed = false
            if built, Date().timeIntervalSince(lastPlayback) > Self.linger {
                log("nothing is playing, tap removed")
                tearDown()
                publish(.idle)
            }
        }
    }

    /// Whether any process other than this one has audio output running.
    private static func anotherProcessIsPlaying() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return false }
        let own = getpid()

        for process in processes.prefix(Int(size) / MemoryLayout<AudioObjectID>.size) {
            var running: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningAddress = Self.address(kAudioProcessPropertyIsRunningOutput)
            guard AudioObjectGetPropertyData(process, &runningAddress, 0, nil, &runningSize, &running) == noErr,
                  running != 0 else { continue }
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddress = Self.address(kAudioProcessPropertyPID)
            if AudioObjectGetPropertyData(process, &pidAddress, 0, nil, &pidSize, &pid) == noErr, pid == own { continue }
            return true
        }
        return false
    }

    // MARK: Tap

    private func build() {
        tearDown()
        guard let outputUID = Self.defaultOutputUID() else {
            log("no default output device")
            buildFailed = true
            publish(.failed)
            return
        }

        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.name = "VU:DECK meter"
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var tap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr, tap != kAudioObjectUnknown else {
            log("could not create the tap: \(status)")
            buildFailed = true
            publish(.failed)
            return
        }
        tapID = tap

        guard let format = Self.tapFormat(tap),
              format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32, format.mSampleRate > 0 else {
            log("unexpected tap format")
            tearDown()
            buildFailed = true
            publish(.failed)
            return
        }
        sampleRate = format.mSampleRate
        let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        let channels = max(1, Int(format.mChannelsPerFrame))

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "VU:DECK meter",
            kAudioAggregateDeviceUIDKey: "app.duopad.meter." + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
        guard status == noErr, device != kAudioObjectUnknown else {
            log("could not create the aggregate device: \(status)")
            tearDown()
            buildFailed = true
            publish(.failed)
            return
        }
        aggregateID = device

        var proc: AudioDeviceIOProcID?
        status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, ioQueue) { [weak self] _, input, _, _, _ in
            self?.take(input, interleaved: interleaved, channels: channels)
        }
        guard status == noErr, let proc else {
            log("could not create the IO proc: \(status)")
            tearDown()
            buildFailed = true
            publish(.failed)
            return
        }
        procID = proc

        status = AudioDeviceStart(device, proc)
        guard status == noErr else {
            log("could not start the device: \(status)")
            tearDown()
            buildFailed = true
            publish(.failed)
            return
        }

        lock.lock()
        for i in ring.indices { ring[i] = 0 }
        writeIndex = 0
        heardSound = false
        lock.unlock()

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + Self.interval, repeating: Self.interval)
        timer.setEventHandler { [weak self] in self?.analyze() }
        timer.resume()
        self.timer = timer
        built = true
        log("running at \(Int(sampleRate)) Hz, \(channels) ch, \(interleaved ? "interleaved" : "planar")")
        publish(.waiting)
    }

    private func tearDown() {
        built = false
        timer?.cancel()
        timer = nil
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    // MARK: Samples

    /// Runs for every block of audio, so it only mixes to mono into the ring.
    private func take(_ input: UnsafePointer<AudioBufferList>, interleaved: Bool, channels: Int) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = buffers.first, let firstData = first.mData else { return }
        let size = Self.ringSize

        lock.lock()
        defer { lock.unlock() }
        if interleaved {
            let stride = max(1, Int(first.mNumberChannels))
            let frames = Int(first.mDataByteSize) / (MemoryLayout<Float>.size * stride)
            let samples = firstData.assumingMemoryBound(to: Float.self)
            let scale = 1 / Float(stride)
            for frame in 0..<frames {
                var sum: Float = 0
                for channel in 0..<stride { sum += samples[frame * stride + channel] }
                let value = sum * scale
                if value != 0 { heardSound = true }
                ring[writeIndex] = value
                writeIndex = (writeIndex + 1) % size
            }
        } else {
            let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            let used = min(buffers.count, max(1, channels))
            let scale = 1 / Float(used)
            for frame in 0..<frames {
                var sum: Float = 0
                for index in 0..<used {
                    if let data = buffers[index].mData,
                       Int(buffers[index].mDataByteSize) >= (frame + 1) * MemoryLayout<Float>.size {
                        sum += data.assumingMemoryBound(to: Float.self)[frame]
                    }
                }
                let value = sum * scale
                if value != 0 { heardSound = true }
                ring[writeIndex] = value
                writeIndex = (writeIndex + 1) % size
            }
        }
    }

    private func analyze() {
        let size = Self.ringSize
        var block = [Float](repeating: 0, count: size)
        lock.lock()
        let start = writeIndex
        for i in 0..<size { block[i] = ring[(start + i) % size] }
        let heard = heardSound
        lock.unlock()

        let levels = SpectrumAnalyzer.analyze(samples: block, sampleRate: sampleRate)
        if heard { publish(.live) }
        DispatchQueue.main.async { self.onLevels?(levels) }
    }

    // MARK: Output device

    private func watchDefaultOutput() {
        guard deviceListener == nil else { return }
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.wanted else { return }
            guard self.built else { return }
            self.log("output device changed, rebuilding")
            self.build()
        }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener)
        deviceListener = listener
    }

    private func unwatchDefaultOutput() {
        guard let listener = deviceListener else { return }
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener)
        deviceListener = nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultOutputUID() -> String? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }

        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address = Self.address(kAudioDevicePropertyDeviceUID)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }

    private static func tapFormat(_ tap: AudioObjectID) -> AudioStreamBasicDescription? {
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = address(kAudioTapPropertyFormat)
        guard AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format) == noErr else { return nil }
        return format
    }

    // MARK: Reporting

    private func publish(_ next: State) {
        guard next != state else { return }
        state = next
        DispatchQueue.main.async { self.onState?(next) }
    }

    private func log(_ line: String) {
        #if DEBUG
        FileHandle.standardError.write(Data(("[DuoPad] meter: " + line + "\n").utf8))
        #endif
    }
}
