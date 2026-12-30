import Foundation

/// Saves the detected body points from each workout (never any video or pictures) to the app's
/// Documents folder, so counting can be tuned on a Mac using real reps.
/// Keeps only the most recent few workouts. Only in Debug builds; the builds friends get
/// (TestFlight, App Store) record nothing and delete recordings left by an earlier Debug build.
final class PoseRecorder {
    static let folderName = "PoseRecordings"
    private static let keep = 10

    private var handle: FileHandle?
    private let encoder = JSONEncoder()

    private struct Line: Encodable {
        var t: Double
        var w: Double
        var h: Double
        /// joint name → [x, y, confidence], in pixels with y pointing up.
        var p: [String: [Double]]
        var reps: Int
        var msg: String
        /// The exercise being counted, for automatic workouts.
        var ex: String?
    }

    init(label: String) {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let folder = docs.appendingPathComponent(Self.folderName, isDirectory: true)
        #if DEBUG
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)

        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = folder.appendingPathComponent("\(label)-\(stamp).jsonl")
        fm.createFile(atPath: url.path, contents: nil)
        handle = try? FileHandle(forWritingTo: url)

        // Delete old recordings.
        if let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            for old in files.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).dropFirst(Self.keep) {
                try? fm.removeItem(at: old)
            }
        }
        #else
        try? fm.removeItem(at: folder)
        #endif
    }

    /// Call on the video queue.
    func record(_ frame: PoseFrame?, time: Double, width: Double, height: Double, reps: Int, feedback: RepFeedback, exercise: String? = nil) {
        guard let handle else { return }
        var points: [String: [Double]] = [:]
        for (joint, point) in frame?.points ?? [:] {
            points[joint.rawValue] = [point.x.rounded(), point.y.rounded(), ((frame?.confidence[joint] ?? 0) * 100).rounded() / 100]
        }
        let line = Line(t: time, w: width, h: height, p: points, reps: reps, msg: feedback.message, ex: exercise)
        guard var data = try? encoder.encode(line) else { return }
        data.append(0x0A)
        try? handle.write(contentsOf: data)
    }

    func close() {
        try? handle?.close()
        handle = nil
    }

    deinit { close() }
}
