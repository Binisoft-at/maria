import Foundation

/// Fast deterministic pseudo random numbers for audio (xorshift64*).
public struct NoiseRandom: Sendable {
    private var state: UInt64

    public init(seed: UInt64 = 0x9E3779B97F4A7C15) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    @inline(__always)
    public mutating func next() -> UInt64 {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return state &* 2685821657736338717
    }

    /// Uniform in -1…1.
    @inline(__always)
    public mutating func bipolar() -> Float {
        Float(Int64(bitPattern: next()) >> 11) / Float(Int64(1) << 52)
    }

    /// Uniform in 0…1.
    @inline(__always)
    public mutating func unit() -> Float {
        Float(next() >> 40) / Float(UInt64(1) << 24)
    }
}

/// Paul Kellet's refined pink noise filter.
public struct PinkNoise: Sendable {
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0

    public init() {}

    @inline(__always)
    public mutating func process(_ white: Float) -> Float {
        b0 = 0.99886 * b0 + white * 0.0555179
        b1 = 0.99332 * b1 + white * 0.0750759
        b2 = 0.96900 * b2 + white * 0.1538520
        b3 = 0.86650 * b3 + white * 0.3104856
        b4 = 0.55000 * b4 + white * 0.5329522
        b5 = -0.7616 * b5 - white * 0.0168980
        let out = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
        b6 = white * 0.115926
        return out * 0.11
    }
}

/// Leaky integrated (brown/red) noise.
public struct BrownNoise: Sendable {
    private var last: Float = 0
    public init() {}

    @inline(__always)
    public mutating func process(_ white: Float) -> Float {
        last = (last + 0.02 * white) / 1.02
        return last * 3.5
    }
}

/// One-pole low-pass filter.
public struct OnePole: Sendable {
    private var z: Float = 0
    public var coefficient: Float

    public init(cutoff: Float, sampleRate: Float) {
        coefficient = OnePole.coefficient(cutoff: cutoff, sampleRate: sampleRate)
    }

    public static func coefficient(cutoff: Float, sampleRate: Float) -> Float {
        let x = exp(-2 * Float.pi * cutoff / sampleRate)
        return 1 - x
    }

    @inline(__always)
    public mutating func lowpass(_ input: Float) -> Float {
        z += coefficient * (input - z)
        return z
    }

    @inline(__always)
    public mutating func highpass(_ input: Float) -> Float {
        input - lowpass(input)
    }
}

/// Chamberlin state-variable filter (band-pass output).
public struct StateVariableFilter: Sendable {
    private var low: Float = 0
    private var band: Float = 0
    public var frequency: Float
    public var q: Float
    public let sampleRate: Float

    public init(frequency: Float, q: Float, sampleRate: Float) {
        self.frequency = frequency
        self.q = q
        self.sampleRate = sampleRate
    }

    @inline(__always)
    public mutating func bandpass(_ input: Float) -> Float {
        let f = 2 * sin(Float.pi * min(frequency, sampleRate / 6) / sampleRate)
        let damping = 1 / max(q, 0.5)
        low += f * band
        let high = input - low - damping * band
        band += f * high
        return band
    }
}

// MARK: - Soundscape generator

/// Renders an endless, non-repeating ambience for a `Soundscape` in real time.
/// Pure Swift so it runs (and is tested) everywhere; the app feeds it into an AVAudioSourceNode.
public final class SoundscapeGenerator {
    public let kind: Soundscape
    public let sampleRate: Float

    private var rng: NoiseRandom
    private var pinkL = PinkNoise()
    private var pinkR = PinkNoise()
    private var brownL = BrownNoise()
    private var brownR = BrownNoise()
    private var lpL: OnePole
    private var lpR: OnePole
    private var hpL: OnePole
    private var hpR: OnePole
    private var svfL: StateVariableFilter
    private var svfR: StateVariableFilter
    private var time: Double = 0

    // Ocean
    private var wavePhase: Double = 0
    private var wavePeriod: Double = 9

    // Wind
    private var windTarget: Float = 400
    private var windGust: Float = 0.5
    private var windGustTarget: Float = 0.5

    // Rain droplets
    private var dropEnvelope: Float = 0
    private var dropFilter: StateVariableFilter

    // Night crickets
    private var cricketTimer: Double = 0.6
    private var cricketPulse: Int = 0
    private var cricketPulseTime: Double = 0
    private var cricketPhase: Double = 0
    private var cricketFreq: Double = 4600
    private var cricketPan: Float = 0.5

    // Drone
    private var dronePhases: [Double] = [0, 0, 0, 0, 0, 0]
    private let droneFrequencies: [Double] = [98.0, 98.4, 146.83, 147.2, 196.0, 293.66]
    private let droneGains: [Float] = [0.30, 0.30, 0.18, 0.18, 0.10, 0.05]

    // Bowls
    private var bowlVoices: [(samples: [Float], position: Int, gain: Float, pan: Float)] = []
    private var bowlCountdown: Double = 3
    private var bowlBank: [[Float]] = []

    public init(kind: Soundscape, sampleRate: Double = 44_100, seed: UInt64 = UInt64(Date().timeIntervalSince1970 * 1000)) {
        self.kind = kind
        self.sampleRate = Float(sampleRate)
        self.rng = NoiseRandom(seed: seed)
        let sr = Float(sampleRate)
        let cutoff: Float
        switch kind {
        case .rain: cutoff = 6000
        case .ocean: cutoff = 900
        case .wind: cutoff = 2500
        case .night: cutoff = 700
        default: cutoff = 3000
        }
        lpL = OnePole(cutoff: cutoff, sampleRate: sr)
        lpR = OnePole(cutoff: cutoff, sampleRate: sr)
        hpL = OnePole(cutoff: kind == .rain ? 350 : 40, sampleRate: sr)
        hpR = OnePole(cutoff: kind == .rain ? 350 : 40, sampleRate: sr)
        svfL = StateVariableFilter(frequency: 400, q: 1.2, sampleRate: sr)
        svfR = StateVariableFilter(frequency: 430, q: 1.2, sampleRate: sr)
        dropFilter = StateVariableFilter(frequency: 3000, q: 6, sampleRate: sr)
        if kind == .bowls {
            bowlBank = [196.0, 261.63, 293.66, 392.0].map {
                BellSynth.render(fundamental: $0, duration: 9, sampleRate: sampleRate, brightness: 0.6)
            }
        }
        wavePeriod = 8 + Double(rng.unit()) * 5
    }

    /// Fills two channel buffers with `frames` samples.
    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        let dt = 1.0 / Double(sampleRate)
        for i in 0..<frames {
            var l: Float = 0
            var r: Float = 0
            switch kind {
            case .silence:
                break
            case .pinkNoise:
                l = pinkL.process(rng.bipolar()) * 0.5
                r = pinkR.process(rng.bipolar()) * 0.5
            case .brownNoise:
                l = brownL.process(rng.bipolar()) * 0.55
                r = brownR.process(rng.bipolar()) * 0.55
            case .rain:
                (l, r) = rainSample()
            case .ocean:
                (l, r) = oceanSample(dt: dt)
            case .wind:
                (l, r) = windSample(dt: dt)
            case .night:
                (l, r) = nightSample(dt: dt)
            case .drone:
                (l, r) = droneSample(dt: dt)
            case .bowls:
                let d = droneSample(dt: dt)
                let b = bowlSample(dt: dt)
                l = d.0 * 0.45 + b.0
                r = d.1 * 0.45 + b.1
            }
            left[i] = softClip(l)
            right[i] = softClip(r)
            time += dt
        }
    }

    /// Convenience for tests and offline rendering.
    public func render(frames: Int) -> (left: [Float], right: [Float]) {
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        left.withUnsafeMutableBufferPointer { lp in
            right.withUnsafeMutableBufferPointer { rp in
                render(left: lp.baseAddress!, right: rp.baseAddress!, frames: frames)
            }
        }
        return (left, right)
    }

    @inline(__always)
    private func softClip(_ x: Float) -> Float {
        if x > 1 { return 1 }
        if x < -1 { return -1 }
        return x - (x * x * x) / 3 * 0.15
    }

    private func rainSample() -> (Float, Float) {
        // Bed: high-passed pink noise
        var l = hpL.highpass(pinkL.process(rng.bipolar())) * 0.55
        var r = hpR.highpass(pinkR.process(rng.bipolar())) * 0.55
        l = lpL.lowpass(l)
        r = lpR.lowpass(r)
        // Droplets
        if rng.unit() < 28 / sampleRate {
            dropEnvelope = 0.25 + rng.unit() * 0.5
            dropFilter.frequency = 1800 + rng.unit() * 4500
            cricketPan = rng.unit()
        }
        if dropEnvelope > 0.0005 {
            let drop = dropFilter.bandpass(rng.bipolar()) * dropEnvelope
            dropEnvelope *= 0.9965
            l += drop * (1 - cricketPan) * 0.9
            r += drop * cricketPan * 0.9
        }
        // Distant rumble
        let rumble = brownL.process(rng.bipolar()) * 0.12
        return (l + rumble, r + rumble)
    }

    private func oceanSample(dt: Double) -> (Float, Float) {
        wavePhase += dt / wavePeriod
        if wavePhase >= 1 {
            wavePhase -= 1
            wavePeriod = 7 + Double(rng.unit()) * 6
        }
        // Asymmetric swell: quick build, long wash-out.
        let p = wavePhase
        let swell: Double = p < 0.35 ? pow(p / 0.35, 2) : pow(1 - (p - 0.35) / 0.65, 1.6)
        let env = Float(0.18 + 0.82 * swell)
        let cutoff = 250 + 1600 * Float(swell)
        lpL.coefficient = OnePole.coefficient(cutoff: cutoff, sampleRate: sampleRate)
        lpR.coefficient = OnePole.coefficient(cutoff: cutoff * 1.05, sampleRate: sampleRate)
        let nL = pinkL.process(rng.bipolar()) * 0.6 + brownL.process(rng.bipolar()) * 0.5
        let nR = pinkR.process(rng.bipolar()) * 0.6 + brownR.process(rng.bipolar()) * 0.5
        return (lpL.lowpass(nL) * env * 1.2, lpR.lowpass(nR) * env * 1.2)
    }

    private func windSample(dt: Double) -> (Float, Float) {
        if rng.unit() < 0.4 / sampleRate { windTarget = 250 + rng.unit() * 700 }
        if rng.unit() < 0.25 / sampleRate { windGustTarget = 0.25 + rng.unit() * 0.75 }
        svfL.frequency += (windTarget - svfL.frequency) * 0.00002
        svfR.frequency += (windTarget * 1.08 - svfR.frequency) * 0.00002
        windGust += (windGustTarget - windGust) * 0.00003
        let l = svfL.bandpass(pinkL.process(rng.bipolar())) * 1.6 * windGust
        let r = svfR.bandpass(pinkR.process(rng.bipolar())) * 1.6 * windGust
        let bed = brownL.process(rng.bipolar()) * 0.15
        return (lpL.lowpass(l) + bed, lpR.lowpass(r) + bed)
    }

    private func nightSample(dt: Double) -> (Float, Float) {
        let bedL = lpL.lowpass(brownL.process(rng.bipolar())) * 0.35
        let bedR = lpR.lowpass(brownR.process(rng.bipolar())) * 0.35
        var chirp: Float = 0
        cricketTimer -= dt
        if cricketTimer <= 0 && cricketPulse == 0 {
            cricketPulse = 3 + Int(rng.unit() * 2)
            cricketPulseTime = 0
            cricketFreq = 4300 + Double(rng.unit()) * 700
            cricketPan = 0.15 + rng.unit() * 0.7
            cricketTimer = 0.55 + Double(rng.unit()) * 0.9
        }
        if cricketPulse > 0 {
            cricketPulseTime += dt
            let pulseLength = 0.018
            let pulseGap = 0.035
            let inPulse = cricketPulseTime < pulseLength
            if inPulse {
                cricketPhase += 2 * Double.pi * cricketFreq * dt
                let env = Float(sin(Double.pi * cricketPulseTime / pulseLength))
                chirp = Float(sin(cricketPhase)) * env * 0.05
            }
            if cricketPulseTime >= pulseLength + pulseGap {
                cricketPulse -= 1
                cricketPulseTime = 0
            }
        }
        return (bedL + chirp * (1 - cricketPan), bedR + chirp * cricketPan)
    }

    private func droneSample(dt: Double) -> (Float, Float) {
        var l: Float = 0
        var r: Float = 0
        let breath = Float(0.75 + 0.25 * sin(2 * Double.pi * time / 14))
        for i in 0..<dronePhases.count {
            dronePhases[i] += 2 * Double.pi * droneFrequencies[i] * dt
            if dronePhases[i] > 2 * Double.pi { dronePhases[i] -= 2 * Double.pi }
            let v = Float(sin(dronePhases[i])) * droneGains[i]
            if i % 2 == 0 { l += v; r += v * 0.6 } else { r += v; l += v * 0.6 }
        }
        let air = lpL.lowpass(pinkL.process(rng.bipolar())) * 0.04
        return ((l * 0.35 + air) * breath, (r * 0.35 + air) * breath)
    }

    private func bowlSample(dt: Double) -> (Float, Float) {
        bowlCountdown -= dt
        if bowlCountdown <= 0, !bowlBank.isEmpty {
            let pick = Int(rng.unit() * Float(bowlBank.count)) % bowlBank.count
            bowlVoices.append((samples: bowlBank[pick], position: 0, gain: 0.18 + rng.unit() * 0.12, pan: 0.2 + rng.unit() * 0.6))
            bowlCountdown = 9 + Double(rng.unit()) * 14
        }
        var l: Float = 0
        var r: Float = 0
        var i = 0
        while i < bowlVoices.count {
            let voice = bowlVoices[i]
            if voice.position >= voice.samples.count {
                bowlVoices.remove(at: i)
                continue
            }
            let s = voice.samples[voice.position] * voice.gain
            l += s * (1 - voice.pan)
            r += s * voice.pan
            bowlVoices[i].position += 1
            i += 1
        }
        return (l, r)
    }
}

// MARK: - Bells and chimes

public enum BellSynth {
    /// Singing-bowl strike: inharmonic partials with slow beating and long exponential decay.
    public static func render(fundamental: Double = 220, duration: Double = 7, sampleRate: Double = 44_100, brightness: Double = 1) -> [Float] {
        let length = duration * sampleRate
        let count = length.isFinite && length > 0 ? Int(length) : 0
        var out = [Float](repeating: 0, count: count)
        guard count > 0 else { return out }
        // Ratios measured on Himalayan bowls (approx.).
        let partials: [(ratio: Double, gain: Double, decay: Double, beat: Double)] = [
            (1.0, 1.0, duration * 0.55, 0.6),
            (2.76, 0.55 * brightness, duration * 0.35, 1.1),
            (5.40, 0.28 * brightness, duration * 0.2, 1.7),
            (8.93, 0.12 * brightness, duration * 0.12, 2.3),
            (13.34, 0.05 * brightness, duration * 0.07, 3.1),
        ]
        // v(t) = Σ gain · e^(−t/decay) · (sin 2πft + 0.6 · sin 2π(f+beat)t) / 1.6 – two slightly detuned components
        // give a gentle shimmer. The sines advance by rotation and the envelopes by one multiplication per sample
        // instead of three sin/exp calls per partial: the bowls soundscape renders four 9 s strikes when it starts,
        // the watch renders its bells on first use.
        var oscillators: [BowlPartial] = partials.map { p in
            let f = fundamental * p.ratio
            return BowlPartial(gain: p.gain / 1.6,
                               decayStep: exp(-1 / (max(p.decay, 0.01) * sampleRate)),
                               main: Phasor(frequency: f, sampleRate: sampleRate),
                               beat: Phasor(frequency: f + p.beat, sampleRate: sampleRate))
        }
        let attack = 0.006 * sampleRate
        for i in 0..<count {
            var v = 0.0
            for k in oscillators.indices {
                v += oscillators[k].next()
            }
            let a = Double(i) < attack ? Double(i) / attack : 1
            out[i] = Float(v * a)
        }
        normalize(&out, peak: 0.8)
        fadeTail(&out, sampleRate: sampleRate)
        return out
    }

    /// sin(2πf·i/sampleRate) for i = 0, 1, 2 … by rotating a unit vector (exact to ~1e-10 over minutes of audio).
    struct Phasor {
        private var sine = 0.0
        private var cosine = 1.0
        private let stepSine: Double
        private let stepCosine: Double

        init(frequency: Double, sampleRate: Double) {
            let step = 2 * Double.pi * frequency / sampleRate
            stepSine = sin(step)
            stepCosine = cos(step)
        }

        /// The current value; then one sample on.
        mutating func next() -> Double {
            let value = sine
            let s = sine * stepCosine + cosine * stepSine
            cosine = cosine * stepCosine - sine * stepSine
            sine = s
            return value
        }
    }

    /// One partial of a bowl strike: two detuned sines under an exponential decay.
    struct BowlPartial {
        let gain: Double
        let decayStep: Double
        var envelope = 1.0
        var main: Phasor
        var beat: Phasor

        init(gain: Double, decayStep: Double, main: Phasor, beat: Phasor) {
            self.gain = gain
            self.decayStep = decayStep
            self.main = main
            self.beat = beat
        }

        mutating func next() -> Double {
            let value = gain * envelope * (main.next() + 0.6 * beat.next())
            envelope *= decayStep
            return value
        }
    }

    /// Short soft chime for breathing phase changes.
    public static func chime(frequency: Double, duration: Double = 1.1, sampleRate: Double = 44_100) -> [Float] {
        let count = Int(duration * sampleRate)
        var out = [Float](repeating: 0, count: count)
        let attack = 0.02 * sampleRate
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let env = exp(-t / (duration * 0.3))
            let v = sin(2 * .pi * frequency * t) + 0.25 * sin(2 * .pi * frequency * 2.01 * t) + 0.08 * sin(2 * .pi * frequency * 3.0 * t)
            let a = Double(i) < attack ? Double(i) / attack : 1
            out[i] = Float(v * env * a)
        }
        normalize(&out, peak: 0.5)
        fadeTail(&out, sampleRate: sampleRate)
        return out
    }

    public static func sound(_ bell: BellSound, sampleRate: Double = 44_100) -> [Float] {
        switch bell {
        case .strike: return render(fundamental: 220, duration: 7, sampleRate: sampleRate)
        case .soft: return render(fundamental: 330, duration: 5, sampleRate: sampleRate, brightness: 0.5)
        case .closing:
            // Three strikes, descending into stillness.
            let one = render(fundamental: 196, duration: 8, sampleRate: sampleRate)
            let gap = Int(2.2 * sampleRate)
            var out = [Float](repeating: 0, count: one.count + gap * 2)
            for (k, gain) in [(0, Float(1)), (1, Float(0.8)), (2, Float(0.65))] {
                let offset = k * gap
                for i in 0..<one.count where offset + i < out.count {
                    out[offset + i] += one[i] * gain
                }
            }
            normalize(&out, peak: 0.8)
            return out
        }
    }

    static func normalize(_ samples: inout [Float], peak: Float) {
        var maxValue: Float = 0
        for s in samples { maxValue = max(maxValue, abs(s)) }
        guard maxValue > 0 else { return }
        let gain = peak / maxValue
        for i in samples.indices { samples[i] *= gain }
    }

    static func fadeTail(_ samples: inout [Float], sampleRate: Double) {
        let fade = min(samples.count, Int(0.05 * sampleRate))
        guard fade > 0 else { return }
        for k in 0..<fade {
            let i = samples.count - fade + k
            samples[i] *= Float(fade - k) / Float(fade)
        }
    }
}

/// Minimal PCM WAV encoder so bells can be played with any system audio player.
public enum WAV {
    public static func encode(_ samples: [Float], sampleRate: Int = 44_100) -> Data {
        var data = Data()
        let byteRate = sampleRate * 2
        let dataSize = samples.count * 2
        func append<T: FixedWidthInteger>(_ value: T) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + dataSize))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))  // PCM
        append(UInt16(1))  // mono
        append(UInt32(sampleRate))
        append(UInt32(byteRate))
        append(UInt16(2))  // block align
        append(UInt16(16)) // bits
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(dataSize))
        data.reserveCapacity(data.count + dataSize)
        for s in samples {
            let clamped = max(-1, min(1, s))
            append(Int16(clamped * Float(Int16.max)))
        }
        return data
    }
}
