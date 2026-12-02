import AVFoundation
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// "ASMR" writing sound: a soft paper scratch made on the fly (filtered noise, no audio files)
/// whose loudness follows how fast the pen moves. Off by default; turned on in the pen options.
@MainActor
final class WritingSound {
    static let shared = WritingSound()
    static let settingKey = "writingSound"

    private final class Level: @unchecked Sendable {
        var target: Float = 0
        var current: Float = 0
        var low: Float = 0
        var high: Float = 0
        var seed: UInt32 = 22_222
    }

    private let level = Level()
    private var engine: AVAudioEngine?
    private var stopWork: DispatchWorkItem?

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: settingKey)
    }

    /// Pen speed in points per second; 0 when the pen stops or lifts.
    func update(speed: CGFloat) {
        guard Self.isEnabled else { return }
        startIfNeeded()
        level.target = Float(min(speed / 900, 1)) * 0.55
        stopWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.level.target = 0 }
        stopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    func penLifted() {
        level.target = 0
    }

    private func startIfNeeded() {
        guard engine == nil else { return }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else { return }
        let engine = AVAudioEngine()
        let level = self.level
        let source = AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            for frame in 0..<Int(frameCount) {
                // Smooth the loudness so the sound never clicks.
                level.current += (level.target - level.current) * 0.0025
                level.seed = level.seed &* 1_664_525 &+ 1_013_904_223
                let white = Float(level.seed >> 9) / Float(1 << 23) * 2 - 1
                // Band-pass: remove rumble and hiss, keep the papery middle.
                level.low += (white - level.low) * 0.32
                level.high += (level.low - level.high) * 0.035
                let sample = (level.low - level.high) * level.current
                for buffer in buffers {
                    let pointer = buffer.mData?.assumingMemoryBound(to: Float.self)
                    pointer?[frame] = sample
                }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        do {
            if !AVAudioSession.sharedInstance().category.rawValue.contains("Record") {
                try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            }
            try engine.start()
            self.engine = engine
        } catch {
            self.engine = nil
        }
    }
}

/// Watches touches on the editor without taking part in them, to drive the writing sound.
final class TouchSpeedObserver: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private var lastPoint: CGPoint?
    private var lastTime: TimeInterval = 0
    /// Whether a finger counts as writing (finger drawing on).
    var fingerWrites = false
    var isWritingTool = true

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    private func counts(_ touch: UITouch) -> Bool {
        isWritingTool && (touch.type == .pencil || fingerWrites)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, counts(touch) else { return }
        lastPoint = touch.location(in: view)
        lastTime = touch.timestamp
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, counts(touch), let last = lastPoint else { return }
        let point = touch.location(in: view)
        let elapsed = max(touch.timestamp - lastTime, 0.001)
        let speed = hypot(point.x - last.x, point.y - last.y) / CGFloat(elapsed)
        lastPoint = point
        lastTime = touch.timestamp
        MainActor.assumeIsolated { WritingSound.shared.update(speed: speed) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        finish()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        finish()
    }

    private func finish() {
        lastPoint = nil
        MainActor.assumeIsolated { WritingSound.shared.penLifted() }
        state = .failed
    }

    override func reset() {
        lastPoint = nil
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
