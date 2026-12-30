import SwiftUI
import UIKit

/// Full-screen camera view that counts reps and credits minutes as you go.
/// With no exercise picked, it recognizes what you're doing and follows along as you switch.
struct WorkoutView: View {
    /// nil: automatic. Otherwise only this exercise is counted.
    let exercise: Exercise?

    @EnvironmentObject private var store: BankStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @StateObject private var camera: CameraController
    @State private var announcer = RepAnnouncer()
    @State private var showGuide = false
    @AppStorage private var hasSeenGuide: Bool
    @AppStorage("showTrackingDetails") private var showDetails = false

    // Celebration state
    @State private var flash = 0.0
    @State private var bounce = false
    @State private var gain: Gain?
    @State private var startingMinutes = 0
    @State private var startingBadges: Set<String> = []
    @State private var showSummary = false
    @State private var showIntro = false
    @State private var introDone = false
    @State private var milestone: Gain?
    @State private var milestoneConfetti = 0

    private struct Gain: Identifiable, Equatable {
        let id = UUID()
        let text: String
    }

    init(exercise: Exercise? = nil) {
        self.exercise = exercise
        _camera = StateObject(wrappedValue: CameraController(exercise: exercise))
        _hasSeenGuide = AppStorage(wrappedValue: false, "hasSeenGuide.\(exercise?.rawValue ?? "auto")")
    }

    /// The exercise on screen: picked, or recognized so far.
    private var shown: Exercise? { camera.exercise ?? exercise }
    private var shownIsTimed: Bool { shown?.isTimed ?? false }
    private var sessionTotal: Int { camera.amounts.values.reduce(0, +) }

    /// Landscape on iPhone: keep the panel small so you can see yourself.
    private var isCompact: Bool { verticalSizeClass == .compact }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch camera.status {
            case .denied:
                cameraDenied
            case .failed(let message):
                cameraProblem(message)
            case .idle, .running:
                CameraPreview(camera: camera).ignoresSafeArea()
                SkeletonOverlay(pose: camera.pose, frameSize: camera.frameSize, mirrored: camera.usingFrontCamera)
                    .ignoresSafeArea()
            }

            // Green flash around the edge on every counted rep.
            Rectangle()
                .strokeBorder(Theme.accent, lineWidth: 6)
                .opacity(flash)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: Theme.Space.s) {
                topBar
                if showDetails && !camera.debugInfo.isEmpty {
                    Text(camera.debugInfo)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Space.s).padding(.vertical, Theme.Space.xs)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                }
                Spacer()
                if isCompact {
                    HStack { Spacer(); bottomPanel }
                } else {
                    bottomPanel
                }
            }
            .padding(isCompact ? Theme.Space.s : Theme.Space.l)

            if showIntro { introOverlay }

            if let milestone { milestoneOverlay(milestone) }
            ConfettiBurst(trigger: milestoneConfetti, count: 70, power: 0.9, origin: UnitPoint(x: 0.5, y: 0.45))
                .ignoresSafeArea()

            if showSummary {
                WorkoutSummaryView(amounts: camera.amounts,
                                   newBadges: ProgressStats(state: store.state).badges
                                       .filter { $0.earned && !startingBadges.contains($0.id) },
                                   minutesGained: store.state.creditedMinutes - startingMinutes,
                                   state: store.state) { dismiss() }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            startingMinutes = store.state.creditedMinutes
            startingBadges = Set(ProgressStats(state: store.state).badges.filter(\.earned).map(\.id))
            UIApplication.shared.isIdleTimerDisabled = true
            announcer.begin()
            // First time: show the setup guide, and only ask for the camera once it's dismissed.
            if hasSeenGuide { camera.start() } else { showGuide = true }
        }
        .onDisappear {
            camera.stop()
            announcer.end()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: camera.status) { _, status in
            guard status == .running, !introDone else { return }
            introDone = true
            playIntro()
        }
        .onChange(of: camera.amounts) { oldAmounts, newAmounts in
            for (exercise, new) in newAmounts {
                let old = oldAmounts[exercise] ?? 0
                if new > old { credit(exercise, from: old, to: new) }
            }
        }
        .onChange(of: camera.exercise) { old, new in
            // Say what was recognized, and when you switch.
            guard let new, new != old, exercise == nil else { return }
            Haptics.tap()
            announcer.say(new.displayName)
        }
        .sheet(isPresented: $showGuide, onDismiss: {
            hasSeenGuide = true
            if camera.status == .idle { camera.start() }
        }) {
            PlacementGuideView(exercise: shown)
        }
    }

    /// Adds new reps to the bank and celebrates them.
    private func credit(_ exercise: Exercise, from old: Int, to new: Int) {
        let debtBefore = store.state.outstandingDebt
        let capBefore = store.state.capReached
        store.addReps(exercise, count: new - old)
        let gain = capBefore ? "Cap reached" : debtBefore > 0 ? "Paying back debt" : "+\(minutesText(exercise)) min"
        if exercise.isTimed {
            // Plank: say the time every 10 s, celebrate each minute earned (every 30 s).
            if new / 10 > old / 10 { announcer.say(Self.spokenTime(new / 10 * 10)) }
            if new / 30 > old / 30 { celebrate(gainText: capBefore ? gain : debtBefore > 0 ? gain : "+1 min") }
            if new / 60 > old / 60 { celebrateMilestone("\(new / 60):00", label: "minute held") }
        } else {
            // The first reps of a recognized exercise arrive together; say only the latest count.
            announcer.announce(new)
            celebrate(gainText: gain)
            if new / 10 > old / 10 { celebrateMilestone("\(new / 10 * 10)", label: exercise.displayName.lowercased()) }
        }
    }

    private static func spokenTime(_ seconds: Int) -> String {
        let m = seconds / 60, s = seconds % 60
        if m == 0 { return "\(s) seconds" }
        let minutes = m == 1 ? "1 minute" : "\(m) minutes"
        return s == 0 ? minutes : "\(minutes) \(s)"
    }

    private func minutesText(_ exercise: Exercise) -> String {
        switch exercise.minutesPerRep {
        case 0.5: "½"
        case 0.25: "¼"
        case let m: m.rounded() == m ? "\(Int(m))" : "\(m)"
        }
    }

    private func celebrate(gainText: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        flash = 0.9
        withAnimation(.easeOut(duration: 0.6)) { flash = 0 }
        bounce.toggle()
        let newGain = Gain(text: gainText)
        withAnimation(.spring(duration: 0.4)) { gain = newGain }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if gain == newGain { withAnimation(.easeOut(duration: 0.3)) { gain = nil } }
        }
    }

    /// Every 10 reps (or minute of plank): a big number, confetti and a heavy thump.
    private func celebrateMilestone(_ text: String, label: String) {
        Haptics.thump()
        milestoneConfetti += 1
        let new = Gain(text: "\(text)|\(label)")
        withAnimation(Motion.pop) { milestone = new }
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            if milestone == new { withAnimation(.easeIn(duration: 0.25)) { milestone = nil } }
        }
    }

    private func milestoneOverlay(_ gain: Gain) -> some View {
        let parts = gain.text.split(separator: "|").map(String.init)
        return VStack(spacing: 0) {
            Text(parts.first ?? "")
                .font(.system(size: 120, weight: .semibold, design: .rounded).monospacedDigit())
                .tracking(-3)
                .foregroundStyle(Theme.accent)
            Text(parts.last ?? "")
                .font(Theme.titleFont)
                .foregroundStyle(.white)
        }
        .allowsHitTesting(false)
        .transition(.scale(scale: 0.3).combined(with: .opacity))
        .id(gain.id)
    }

    /// A quick "Go" the moment the camera starts.
    private func playIntro() {
        withAnimation(Motion.pop) { showIntro = true }
        Task {
            try? await Task.sleep(for: .seconds(1.3))
            withAnimation(.easeIn(duration: 0.3)) { showIntro = false }
        }
    }

    private var introOverlay: some View {
        VStack(spacing: Theme.Space.l) {
            ZStack {
                Circle().fill(Theme.chalk).frame(width: 104, height: 104)
                Image(systemName: shown?.symbolName ?? "figure.run")
                    .font(.system(size: 44, weight: .medium))
                    .foregroundStyle(Theme.background)
                    .symbolEffect(.bounce, value: showIntro)
            }
            Text("Go")
                .font(.system(size: 44, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 12)
            if exercise == nil {
                Text("Counting starts after \(ExerciseDetector.repsToRecognize) reps")
                    .font(Theme.bodyBold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Space.l)
                    .padding(.vertical, Theme.Space.s)
                    .background(.black.opacity(0.45), in: Capsule())
            }
        }
        .allowsHitTesting(false)
        .transition(.scale(scale: 0.5).combined(with: .opacity))
    }

    private func close() {
        if sessionTotal > 0 {
            camera.stop()
            withAnimation(.spring(duration: 0.4)) { showSummary = true }
        } else {
            dismiss()
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: Theme.Space.s) {
            glassButton("xmark", label: "Close") { close() }
            Spacer()
            // Tap the name to show or hide the tracking readout.
            Button { showDetails.toggle() } label: {
                HStack(spacing: Theme.Space.s) {
                    Image(systemName: shown?.symbolName ?? "viewfinder")
                        .contentTransition(.symbolEffect(.replace))
                    Text(shown?.displayName ?? "Detecting")
                        .contentTransition(.opacity)
                }
                .animation(Motion.settle, value: shown)
                .font(Theme.bodyBold)
                .padding(.horizontal, Theme.Space.l)
                .frame(height: 44)
                .floatingGlass(in: Capsule(), interactive: true)
            }
            Spacer()
            glassButton("questionmark", label: "Setup guide") { showGuide = true }
            glassButton("arrow.triangle.2.circlepath.camera", label: "Switch camera") { camera.switchCamera() }
        }
        .foregroundStyle(.white)
    }

    private func glassButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: Theme.Size.body, weight: .semibold))
                .frame(width: 44, height: 44)
                .floatingGlass(in: Circle(), interactive: true)
        }
        .accessibilityLabel(label)
    }

    // MARK: - Bottom panel

    private var bottomPanel: some View {
        VStack(spacing: isCompact ? Theme.Space.s : Theme.Space.m) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(shownIsTimed ? "Held" : "Reps")
                        .eyebrow()
                    Text(bigNumber)
                        .font(.system(size: isCompact ? 44 : 72, weight: .semibold, design: .rounded).monospacedDigit())
                        .tracking(isCompact ? -0.8 : -1.6)
                        // Gray while reps are only held, white once they're credited.
                        .foregroundStyle(shown == nil ? Theme.textSecondary : Theme.textPrimary)
                        .contentTransition(.numericText())
                        .phaseAnimator([1.0, 1.15, 1.0], trigger: bounce) { view, scale in
                            view.scaleEffect(scale)
                        } animation: { _ in .spring(duration: 0.18) }
                        .overlay {
                            ConfettiBurst(trigger: shownIsTimed ? camera.reps / 30 : sessionTotal, count: 16, power: 0.32, origin: .center)
                                .frame(width: 260, height: 260)
                        }
                }
                Spacer()
                ZStack(alignment: .trailing) {
                    if let gain {
                        Text(gain.text)
                            .font(Theme.bodyBold)
                            .foregroundStyle(.black)
                            .padding(.horizontal, Theme.Space.m)
                            .padding(.vertical, Theme.Space.s)
                            .background(Theme.accent, in: Capsule())
                            .id(gain.id)
                            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                    removal: .move(edge: .top).combined(with: .opacity)))
                    } else if !isCompact {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("Today")
                                .eyebrow()
                            Text("\(store.state.creditedMinutes) min")
                                .font(Theme.titleFont)
                                .monospacedDigit()
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
            }
            if isRecognizingFirst || camera.recognizing != nil && exercise == nil {
                recognitionMeter
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            feedbackPill
            if !isCompact, let note = statusNote {
                Text(note)
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(isCompact ? Theme.Space.m : Theme.Space.xl)
        .frame(maxWidth: isCompact ? 300 : 520)
        .floatingGlass(in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    // MARK: - Recognition

    /// Automatic workout, nothing recognized yet.
    private var isRecognizingFirst: Bool { exercise == nil && camera.exercise == nil }

    /// Before anything is recognized, the reps seen so far (they'll all count).
    private var bigNumber: String {
        if let shown { return shown.isTimed ? shown.amountText(camera.reps) : "\(camera.reps)" }
        return "\(camera.recognizing.map { $0.exercise.isTimed ? 0 : $0.have } ?? 0)"
    }

    /// Shows that the first few reps go toward recognizing the exercise, and that they count.
    private var recognitionMeter: some View {
        let r = camera.recognizing
        let need = r?.need ?? ExerciseDetector.repsToRecognize
        let have = r?.have ?? 0
        let unit = r?.exercise.isTimed == true ? "s" : ""
        let title: String = {
            guard let r else { return "Counting starts after \(need) reps" }
            let name = r.exercise.displayName
            let prefix = camera.exercise == nil ? name : "Switching to \(name.lowercased())"
            return "\(prefix) · \(have) of \(need)\(unit)"
        }()
        return HStack(spacing: Theme.Space.m) {
            HStack(spacing: need > 4 ? 4 : 6) {
                ForEach(0..<need, id: \.self) { i in
                    Capsule()
                        .fill(i < have ? Theme.accent : Theme.chalk.opacity(0.18))
                        .frame(width: need > 4 ? 8 : 14, height: 6)
                }
            }
            .animation(Motion.settle, value: have)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.captionBold)
                    .foregroundStyle(Theme.textPrimary)
                    .contentTransition(.numericText())
                Text("Your first reps count too")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .animation(Motion.settle, value: title)
    }

    private var feedbackPill: some View {
        let (symbol, tint): (String, Color) = switch camera.feedback.tone {
        case .info: ("figure.walk.motion", Theme.textPrimary)
        case .good: ("checkmark.circle.fill", Theme.accent)
        case .warning: ("exclamationmark.triangle.fill", Theme.warning)
        }
        return HStack(spacing: Theme.Space.s) {
            Image(systemName: symbol)
            Text(camera.feedback.message).lineLimit(2).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .font(isCompact ? Theme.captionBold : Theme.bodyBold)
        .foregroundStyle(tint)
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, isCompact ? Theme.Space.s : Theme.Space.m)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
        .animation(.easeOut(duration: 0.2), value: camera.feedback)
    }

    private var statusNote: String? {
        let state = store.state
        if state.capReached {
            return "Daily cap reached (\(state.dailyCap) min). Extra reps still count toward your streak."
        }
        if state.outstandingDebt > 0 {
            return "\(state.outstandingDebt) more min of reps to pay back your emergency unlock."
        }
        return nil
    }

    // MARK: - Camera problems

    private var cameraDenied: some View {
        VStack(spacing: Theme.Space.l) {
            IconBadge(symbol: "camera.fill", size: 64)
            Text("RepUnlock needs the camera to count your reps.")
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.textBody)
                .multilineTextAlignment(.center)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .frame(maxWidth: 280)
        }
        .padding(Theme.Space.xxl)
    }

    private func cameraProblem(_ message: String) -> some View {
        VStack(spacing: Theme.Space.l) {
            IconBadge(symbol: "exclamationmark.triangle.fill", tint: Theme.warning, size: 64)
            Text("Camera problem: \(message)")
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.textBody)
                .multilineTextAlignment(.center)
        }
        .padding(Theme.Space.xxl)
    }
}

/// The ending: what you did, what it earned, and a nudge for next time.
struct WorkoutSummaryView: View {
    /// What was done, per exercise: reps, or seconds held.
    let amounts: [Exercise: Int]
    var newBadges: [Badge] = []
    let minutesGained: Int
    let state: BankState
    let onDone: () -> Void

    @State private var appeared = false
    @State private var ringDrawn = false

    var body: some View {
        ZStack {
            Theme.background.opacity(0.96).ignoresSafeArea()

            VStack(spacing: Theme.Space.xxl) {
                Spacer()
                ZStack {
                    Circle()
                        .trim(from: 0, to: ringDrawn ? 1 : 0)
                        .stroke(Theme.raised, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 136, height: 136)
                    Circle().fill(Theme.accent).frame(width: 112, height: 112)
                    Image(systemName: "checkmark")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(Theme.background)
                        .symbolEffect(.bounce, value: appeared)
                }
                .scaleEffect(appeared ? 1 : 0.6)

                VStack(spacing: Theme.Space.s) {
                    Text(headline)
                        .font(Theme.titleFont)
                        .tracking(Theme.Tracking.title)
                        .foregroundStyle(Theme.textPrimary)
                        .entrance(1)
                    Text(breakdown)
                        .font(Theme.bodyFont)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.textSecondary)
                        .entrance(2)
                }

                HStack(spacing: Theme.Space.m) {
                    summaryStat(value: max(minutesGained, 0), prefix: minutesGained > 0 ? "+" : "", label: "min for each app",
                                tint: Theme.accent, delay: 0.4)
                        .entrance(3)
                    summaryStat(value: state.streak(), label: "day streak", tint: Theme.warning, delay: 0.55, symbol: "flame.fill")
                        .entrance(4)
                }

                if !newBadges.isEmpty {
                    VStack(spacing: Theme.Space.m) {
                        Text(newBadges.count > 1 ? "New badges" : "New badge")
                            .font(Theme.captionBold).foregroundStyle(Theme.warning)
                        HStack(spacing: Theme.Space.m) {
                            ForEach(Array(newBadges.prefix(3).enumerated()), id: \.element.id) { index, badge in
                                BadgeTile(badge: badge)
                                    .frame(width: 104)
                                    .rotation3DEffect(.degrees(appeared ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                                    .opacity(appeared ? 1 : 0)
                                    .animation(.spring(duration: 0.8, bounce: 0.3).delay(0.8 + Double(index) * 0.15), value: appeared)
                            }
                        }
                    }
                }

                Text(footnote)
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Theme.Space.xl)
                    .entrance(5)

                Spacer()
                Button("Done", action: onDone)
                    .buttonStyle(PrimaryButtonStyle())
                    .entrance(6)
            }
            .padding(Theme.Space.xl)

            ConfettiBurst(fireOnAppear: true, count: 120, origin: UnitPoint(x: 0.5, y: 0.3))
                .ignoresSafeArea()
        }
        .onAppear {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.spring(duration: 0.5, bounce: 0.4)) { appeared = true }
            withAnimation(.easeOut(duration: 0.9).delay(0.15)) { ringDrawn = true }
        }
    }

    /// Exercises in the order they appear in the app, skipping ones not done.
    private var done: [(Exercise, Int)] {
        Exercise.allCases.compactMap { ex in amounts[ex].flatMap { $0 > 0 ? (ex, $0) : nil } }
    }

    /// "12 push-ups · 20 squats · 0:45 plank"
    private var breakdown: String {
        done.map { ex, n in ex.isTimed ? "\(ex.amountText(n)) \(ex.displayName.lowercased())" : "\(n) \(ex.displayName.lowercased())" }
            .joined(separator: " · ")
    }

    private var headline: String {
        // Plain, like a line in a training log. The numbers below carry the excitement.
        if done.count > 1 { return "Workout logged" }
        guard let (ex, n) = done.first else { return "Workout logged" }
        if ex.isTimed { return n >= 60 ? "Solid hold" : "Hold logged" }
        return n >= 30 ? "Big set logged" : "Set logged"
    }

    private var footnote: String {
        if state.capReached { return "You've hit today's cap. Everything you do from here is just for you." }
        if state.outstandingDebt > 0 { return "\(state.outstandingDebt) more min of reps to finish paying back your emergency unlock." }
        if minutesGained == 0 { return "These reps paid back your emergency unlock." }
        return "You showed up today. Come back anytime to earn more."
    }

    private func summaryStat(value: Int, prefix: String = "", label: String, tint: Color, delay: Double,
                             symbol: String? = nil) -> some View {
        VStack(spacing: Theme.Space.xs) {
            HStack(spacing: Theme.Space.xs) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: Theme.Size.title, weight: .semibold))
                        .symbolEffect(.bounce.up, options: .repeat(2), value: appeared)
                }
                CountUpText(value: value, prefix: prefix, delay: delay)
            }
            .font(Theme.heroFont)
            .tracking(Theme.Tracking.hero)
            .foregroundStyle(tint)
            Text(label).font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.l)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(prefix)\(value) \(label)")
    }
}
