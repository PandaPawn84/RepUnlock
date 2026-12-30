import AVFoundation
import UIKit
import Vision

/// Runs the camera, finds the body pose in each frame, and feeds it to the exercise detector,
/// which works out what you're doing and counts it. Pass an exercise to count only that one.
/// Video stays on the phone and is never saved.
final class CameraController: NSObject, ObservableObject {
    enum Status: Equatable {
        case idle, running, denied
        case failed(String)
    }

    @Published private(set) var status = Status.idle {
        didSet {
            switch status {
            case .denied: feedback = RepFeedback("Camera access needed", .warning)
            case .failed: feedback = RepFeedback("Camera unavailable", .warning)
            case .running: if oldValue != .running { feedback = RepFeedback("Get into position") }
            case .idle: break
            }
        }
    }
    /// Amount for the exercise on screen: reps, or seconds held.
    @Published private(set) var reps = 0
    /// What you're doing, once it's been recognized.
    @Published private(set) var exercise: Exercise?
    /// Everything credited this workout, per exercise.
    @Published private(set) var amounts: [Exercise: Int] = [:]
    /// An exercise being recognized, with its progress. Its reps are credited once it is.
    @Published private(set) var recognizing: ExerciseDetector.Recognition?
    @Published private(set) var feedback = RepFeedback("Starting camera…")
    /// Latest pose and picture size, for drawing the skeleton on screen.
    @Published private(set) var pose: PoseFrame?
    @Published private(set) var frameSize = CGSize(width: 1, height: 1)
    @Published private(set) var usingFrontCamera = true
    /// Technical readout of what the counter sees, for tuning.
    @Published private(set) var debugInfo = ""

    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "RepUnlock.camera.session")
    private let videoQueue = DispatchQueue(label: "RepUnlock.camera.video", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let poseRequest = VNDetectHumanBodyPoseRequest()
    /// Only touched on `videoQueue`.
    private let detector: ExerciseDetector
    /// Only touched on `videoQueue`.
    private let recorder: PoseRecorder

    // Rotation handling (main thread only).
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var device: AVCaptureDevice?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservations: [NSKeyValueObservation] = []

    init(exercise: Exercise? = nil) {
        detector = ExerciseDetector(candidates: exercise.map { [$0] } ?? Exercise.allCases)
        recorder = PoseRecorder(label: exercise?.rawValue ?? "auto")
        self.exercise = exercise
        super.init()
    }

    // MARK: - Start and stop

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndRun(front: usingFrontCamera)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { self.configureAndRun(front: self.usingFrontCamera) } else { self.status = .denied }
                }
            }
        default:
            status = .denied
        }
    }

    func stop() {
        sessionQueue.async { self.session.stopRunning() }
        videoQueue.async { self.recorder.close() }
    }

    func switchCamera() {
        usingFrontCamera.toggle()
        configureAndRun(front: usingFrontCamera)
    }

    /// Called by the preview view once it exists, so the picture can be kept upright.
    func attach(previewLayer: AVCaptureVideoPreviewLayer) {
        self.previewLayer = previewLayer
        setUpRotation()
    }

    private func configureAndRun(front: Bool) {
        sessionQueue.async {
            do {
                let device = try self.configureSession(front: front)
                if !self.session.isRunning { self.session.startRunning() }
                DispatchQueue.main.async {
                    self.device = device
                    self.setUpRotation()
                    self.status = .running
                }
            } catch {
                DispatchQueue.main.async { self.status = .failed(error.localizedDescription) }
            }
        }
    }

    private struct CameraError: LocalizedError {
        var errorDescription: String?
    }

    /// Runs on `sessionQueue`.
    private func configureSession(front: Bool) throws -> AVCaptureDevice {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        for input in session.inputs { session.removeInput(input) }

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: front ? .front : .back) else {
            throw CameraError(errorDescription: "No camera found.")
        }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError(errorDescription: "Couldn't use the camera.") }
        session.addInput(input)

        if !session.outputs.contains(videoOutput) {
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
            guard session.canAddOutput(videoOutput) else { throw CameraError(errorDescription: "Couldn't read camera frames.") }
            session.addOutput(videoOutput)
        }
        return device
    }

    // MARK: - Keeping the picture upright

    /// Rotates frames to match gravity, so the rep counters always see you the right way up,
    /// whether the phone is portrait or landscape.
    private func setUpRotation() {
        guard let device, let previewLayer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        rotationObservations = [
            coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.applyRotation() }
            },
            coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.applyRotation() }
            },
        ]
    }

    private func applyRotation() {
        guard let coordinator = rotationCoordinator else { return }
        let previewAngle = coordinator.videoRotationAngleForHorizonLevelPreview
        if let connection = previewLayer?.connection, connection.isVideoRotationAngleSupported(previewAngle) {
            connection.videoRotationAngle = previewAngle
        }
        let captureAngle = coordinator.videoRotationAngleForHorizonLevelCapture
        if let connection = videoOutput.connection(with: .video), connection.isVideoRotationAngleSupported(captureAngle) {
            connection.videoRotationAngle = captureAngle
        }
    }
}

// MARK: - Frame processing

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    /// Runs on `videoQueue` for every camera frame.
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        let width = Double(CVPixelBufferGetWidth(pixelBuffer))
        let height = Double(CVPixelBufferGetHeight(pixelBuffer))

        // Frames are already rotated upright, so no extra orientation is needed.
        let frame = PoseEstimator.detect(in: pixelBuffer, alsoTrySideways: detector.wantsSideways, using: poseRequest)

        let feedback = detector.process(frame, at: time)
        let count = detector.currentAmount
        let current = detector.current
        let amounts = detector.amounts
        let debug = detector.debugInfo
        let recognizing = detector.recognizing
        recorder.record(frame, time: time, width: width, height: height, reps: count, feedback: feedback,
                        exercise: current?.rawValue)

        DispatchQueue.main.async {
            self.pose = frame
            self.frameSize = CGSize(width: width, height: height)
            if self.feedback != feedback { self.feedback = feedback }
            if self.amounts != amounts { self.amounts = amounts }
            if self.exercise != current { self.exercise = current }
            if self.reps != count { self.reps = count }
            if self.recognizing != recognizing { self.recognizing = recognizing }
            if self.debugInfo != debug { self.debugInfo = debug }
        }
    }
}
