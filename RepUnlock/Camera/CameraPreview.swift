import AVFoundation
import SwiftUI
import UIKit

/// Shows the live camera picture. Uses "fit" so the whole frame is visible,
/// letting you check that your entire body is in view.
struct CameraPreview: UIViewRepresentable {
    let camera: CameraController

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = camera.session
        view.previewLayer.videoGravity = .resizeAspect
        camera.attach(previewLayer: view.previewLayer)
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

/// Draws the detected body on top of the camera picture, so you can see what the app sees.
struct SkeletonOverlay: View {
    let pose: PoseFrame?
    let frameSize: CGSize
    /// The front camera's preview is mirrored, so the skeleton must be too.
    let mirrored: Bool

    private static let bones: [(Joint, Joint)] = [
        (.leftShoulder, .rightShoulder), (.leftHip, .rightHip),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
        (.nose, .neck),
    ]

    var body: some View {
        Canvas { context, size in
            guard let pose, frameSize.width > 0, frameSize.height > 0 else { return }
            let scale = min(size.width / frameSize.width, size.height / frameSize.height)
            let drawnWidth = frameSize.width * scale
            let drawnHeight = frameSize.height * scale
            let originX = (size.width - drawnWidth) / 2
            let originY = (size.height - drawnHeight) / 2

            func place(_ p: Point2) -> CGPoint {
                var x = p.x * scale
                if mirrored { x = drawnWidth - x }
                return CGPoint(x: originX + x, y: originY + drawnHeight - p.y * scale)
            }

            var bones = Path()
            for (a, b) in Self.bones {
                guard let pa = pose[a], let pb = pose[b] else { continue }
                bones.move(to: place(pa))
                bones.addLine(to: place(pb))
            }
            context.stroke(bones, with: .color(.green.opacity(0.85)), style: StrokeStyle(lineWidth: 4, lineCap: .round))

            for point in pose.points.values {
                let c = place(point)
                context.fill(Path(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)), with: .color(.white))
            }
        }
        .allowsHitTesting(false)
    }
}
