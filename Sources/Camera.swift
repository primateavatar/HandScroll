import AVFoundation
import Vision
import ImageIO
import CoreImage
import QuartzCore

struct HandFrame {
    let hands: [Hand]
    let aspect: Double
    let time: Double
    let generation: Int
    let preview: CGImage?
}

private typealias Name = VNHumanHandPoseObservation.JointName
private let mapping: [(Name, Joint)] = [
    (.wrist,.wrist), (.thumbCMC,.thumbBase), (.thumbMP,.thumbMP), (.thumbIP,.thumbIP), (.thumbTip,.thumb),
    (.indexMCP,.indexBase), (.indexPIP,.indexPIP), (.indexDIP,.indexDIP), (.indexTip,.index),
    (.middleMCP,.middleBase), (.middlePIP,.middlePIP), (.middleDIP,.middleDIP), (.middleTip,.middle),
    (.ringMCP,.ringBase), (.ringPIP,.ringPIP), (.ringDIP,.ringDIP), (.ringTip,.ring),
    (.littleMCP,.littleBase), (.littlePIP,.littlePIP), (.littleDIP,.littleDIP), (.littleTip,.little)
]

// The preview is requested only by the calibration editor, never by the
// desktop pointer or the regular HUD. No frames are saved or transmitted.
final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "local.handscroll.capture", qos: .userInitiated)
    private let request = VNDetectHumanHandPoseRequest()
    private var previewEnabled = false
    private lazy var context = CIContext(options:[.cacheIntermediates:false])
    func setPreview(_ enabled:Bool) {
        queue.async { self.previewEnabled = enabled }
    }
    private func preview(_ buffer:CVPixelBuffer) -> CGImage? {
        guard previewEnabled else { return nil }
        // Use the very same sample and orientation as Vision. Mirror once,
        // matching the 1-x transform used for the hand landmarks below.
        let image = CIImage(cvPixelBuffer:buffer).oriented(.upMirrored)
        return context.createCGImage(image,from:image.extent)
    }
    private var session: AVCaptureSession?
    private var generation = 0
    private var cadence = TrackingCadence()
    private let delivery = DispatchSemaphore(value:1)
    private var failures = 0
    var onFrame: ((HandFrame) -> Void)?
    var onError: ((Int,String) -> Void)?

    override init() {
        super.init()
        // Detect both candidates even in One hand mode. Asking Vision for a
        // single result can discard the pinching hand in favour of a resting one.
        request.maximumHandCount = 2
    }

    private func report(_ message: String) {
        let id = generation
        DispatchQueue.main.async { [weak self] in self?.onError?(id, message) }
    }

    func stop() {
        queue.async {
            self.session?.stopRunning()
            self.session = nil
        }
    }

    func start(_ id: Int) {
        queue.async {
            self.session?.stopRunning()
            self.session = nil
            self.generation = id
            self.failures = 0
            self.cadence = TrackingCadence()
            guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
                self.report("Allow camera access to track hands.")
                return
            }
            let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified)
                ?? AVCaptureDevice.default(for: .video)
            guard let device = camera else {
                self.report("No camera found. Connect a camera and retry.")
                return
            }
            do {
                let capture = AVCaptureSession()
                let input = try AVCaptureDeviceInput(device: device)
                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: self.queue)
                guard capture.canAddInput(input) else {
                    self.report("Camera unavailable. Close other camera apps and retry.")
                    return
                }
                capture.addInput(input)
                if capture.canSetSessionPreset(.hd1280x720) { capture.sessionPreset = .hd1280x720 }
                else if capture.canSetSessionPreset(.medium) { capture.sessionPreset = .medium }
                guard capture.canAddOutput(output) else {
                    self.report("Cannot receive video from this camera.")
                    return
                }
                capture.addOutput(output)
                if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = false
                }
                self.session = capture
                capture.startRunning()
                if !capture.isRunning { self.report("Camera did not start. Try again.") }
            } catch {
                self.report(error.localizedDescription)
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let t = CACurrentMediaTime()
        guard session?.outputs.first === output, cadence.shouldProcess(at:t,preview:previewEnabled),
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              delivery.wait(timeout:.now()) == .success else { return }
        autoreleasepool {
            let aspect = Double(CVPixelBufferGetWidth(buffer)) / Double(CVPixelBufferGetHeight(buffer))
            let handler = VNImageRequestHandler(cvPixelBuffer:buffer, orientation:.up, options:[:])
            do {
                try handler.perform([request])
                failures = 0
                let hands: [Hand] = (request.results ?? []).compactMap { observation in
                    guard let raw = try? observation.recognizedPoints(.all) else { return nil }
                    var joints = [Joint:Point]()
                    for (name, joint) in mapping {
                        guard let p = raw[name], p.confidence >= 0.30, p.x >= 0, p.x <= 1, p.y >= 0, p.y <= 1 else { continue }
                        joints[joint] = Point((1 - Double(p.x)) * aspect, Double(p.y))
                    }
                    guard var hand = Hand.read(joints) else { return nil }
                    switch observation.chirality {
                    case .left: hand.side = .left
                    case .right: hand.side = .right
                    default: break
                    }
                    return hand
                }
                cadence.detected(!hands.isEmpty,at:t)
                let frame = HandFrame(hands:hands, aspect:aspect, time:t, generation:generation, preview:preview(buffer))
                // Never queue a backlog of stale inputs or preview images.
                DispatchQueue.main.async { [weak self, delivery] in
                    delivery.signal()
                    self?.onFrame?(frame)
                }
            } catch {
                delivery.signal()
                failures += 1
                if failures == 20 { report("Hand detection stopped. Please retry.") }
            }
        }
    }
}
