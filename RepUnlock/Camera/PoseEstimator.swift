import CoreVideo
import Foundation
import Vision

/// Turns Apple Vision's body-pose result into our own `PoseFrame`.
enum PoseEstimator {
    /// Points less confident than this are ignored.
    static let minimumConfidence: Float = 0.2

    private static let jointMap: [(VNHumanBodyPoseObservation.JointName, Joint)] = [
        (.nose, .nose), (.leftEye, .leftEye), (.rightEye, .rightEye),
        (.leftEar, .leftEar), (.rightEar, .rightEar), (.neck, .neck),
        (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder),
        (.leftElbow, .leftElbow), (.rightElbow, .rightElbow),
        (.leftWrist, .leftWrist), (.rightWrist, .rightWrist),
        (.leftHip, .leftHip), (.rightHip, .rightHip),
        (.leftKnee, .leftKnee), (.rightKnee, .rightKnee),
        (.leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle),
    ]

    /// Finds the clearest person in an upright frame.
    ///
    /// Vision is much better at spotting people who are standing up. For exercises where
    /// you're lying horizontal (push-ups), it also looks at the picture turned 90°, where
    /// your body appears vertical, and keeps whichever result is more confident.
    static func detect(in pixelBuffer: CVPixelBuffer, alsoTrySideways: Bool,
                       using request: VNDetectHumanBodyPoseRequest) -> PoseFrame? {
        let width = Double(CVPixelBufferGetWidth(pixelBuffer))
        let height = Double(CVPixelBufferGetHeight(pixelBuffer))

        let upright = run(request, on: pixelBuffer, orientation: .up) {
            Point2(x: $0.x * width, y: $0.y * height)
        }
        guard alsoTrySideways else { return upright }

        // With `.right`, Vision reports points in the turned picture. Map them back:
        // verified with a test image, turned (nx, ny) = original (W·(1−ny), H·nx).
        let sideways = run(request, on: pixelBuffer, orientation: .right) {
            Point2(x: (1 - $0.y) * width, y: $0.x * height)
        }
        switch (upright, sideways) {
        case let (u?, s?): return s.totalConfidence > u.totalConfidence ? s : u
        case let (u?, nil): return u
        case let (nil, s?): return s
        case (nil, nil): return nil
        }
    }

    private static func run(_ request: VNDetectHumanBodyPoseRequest, on buffer: CVPixelBuffer,
                            orientation: CGImagePropertyOrientation,
                            map: (CGPoint) -> Point2) -> PoseFrame? {
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation)
        guard (try? handler.perform([request])) != nil, let results = request.results else { return nil }
        return results
            .compactMap { frame(from: $0, map: map) }
            .max { $0.totalConfidence < $1.totalConfidence }
    }

    /// Converts to pixel units so angles aren't distorted by the picture's shape.
    private static func frame(from observation: VNHumanBodyPoseObservation, map: (CGPoint) -> Point2) -> PoseFrame? {
        guard let recognized = try? observation.recognizedPoints(.all) else { return nil }
        var points: [Joint: Point2] = [:]
        var confidence: [Joint: Double] = [:]
        for (visionName, joint) in jointMap {
            guard let point = recognized[visionName], point.confidence >= minimumConfidence else { continue }
            // Vision's coordinates are 0–1 with y pointing up, which matches Point2.
            points[joint] = map(point.location)
            confidence[joint] = Double(point.confidence)
        }
        return points.isEmpty ? nil : PoseFrame(points: points, confidence: confidence)
    }
}

extension PoseFrame {
    var totalConfidence: Double { confidence.values.reduce(0, +) }
}
