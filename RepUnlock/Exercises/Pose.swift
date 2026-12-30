import Foundation

/// Body points the rep counters use.
enum Joint: String, CaseIterable {
    case nose, leftEye, rightEye, leftEar, rightEar
    case neck
    case leftShoulder, rightShoulder
    case leftElbow, rightElbow
    case leftWrist, rightWrist
    case leftHip, rightHip
    case leftKnee, rightKnee
    case leftAnkle, rightAnkle
}

/// A point in camera pixels. y points UP (0 = bottom of the picture).
struct Point2: Equatable {
    var x: Double
    var y: Double
}

/// One camera frame's worth of detected body points. Only confident points are included.
struct PoseFrame {
    var points: [Joint: Point2]
    var confidence: [Joint: Double]

    subscript(_ joint: Joint) -> Point2? { points[joint] }

    func score(_ joints: [Joint]) -> Double {
        joints.reduce(0) { $0 + (confidence[$1] ?? 0) }
    }
}

enum Geometry {
    /// The angle at `vertex` between the lines to `a` and `c`, in degrees (0–180).
    static func angle(_ a: Point2, _ vertex: Point2, _ c: Point2) -> Double {
        let v1 = (a.x - vertex.x, a.y - vertex.y)
        let v2 = (c.x - vertex.x, c.y - vertex.y)
        let lengths = hypot(v1.0, v1.1) * hypot(v2.0, v2.1)
        guard lengths > 0 else { return 0 }
        let cosine = (v1.0 * v2.0 + v1.1 * v2.1) / lengths
        return acos(min(1, max(-1, cosine))) * 180 / .pi
    }

    static func distance(_ a: Point2, _ b: Point2) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }

    /// How steep the line from `a` to `b` is: 0° is flat, 90° is straight up and down.
    static func tiltFromHorizontal(_ a: Point2, _ b: Point2) -> Double {
        atan2(abs(a.y - b.y), abs(a.x - b.x)) * 180 / .pi
    }

    static func midpoint(_ a: Point2, _ b: Point2) -> Point2 {
        Point2(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}

/// Median of the last few values. Smooths out camera jitter without much lag.
struct Smoother {
    private var values: [Double] = []
    let size: Int

    init(size: Int = 3) { self.size = size }

    mutating func add(_ value: Double) -> Double {
        values.append(value)
        if values.count > size { values.removeFirst() }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    mutating func reset() { values.removeAll() }
}

/// Follows a body part that should stay put (hands during push-ups, feet during squats):
/// its position is the median of recent detections, and a detection far from that is ignored.
/// If it's consistently somewhere else for a second, the part really moved and the anchor follows.
struct PointAnchor {
    private var recent: [Point2] = []
    private var rejectedInARow = 0

    mutating func update(with point: Point2?, tolerance: Double) -> Point2? {
        if let point {
            if let anchor = current, Geometry.distance(point, anchor) > tolerance {
                rejectedInARow += 1
                if rejectedInARow > 30 { recent = [point]; rejectedInARow = 0 }
            } else {
                rejectedInARow = 0
                recent.append(point)
                if recent.count > 15 { recent.removeFirst() }
            }
        }
        return current
    }

    var current: Point2? {
        guard !recent.isEmpty else { return nil }
        let xs = recent.map(\.x).sorted(), ys = recent.map(\.y).sorted()
        return Point2(x: xs[xs.count / 2], y: ys[ys.count / 2])
    }
}
