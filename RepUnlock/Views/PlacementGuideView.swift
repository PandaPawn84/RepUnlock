import SwiftUI

/// How to set up the phone so the camera can count each exercise.
/// With no exercise, the general version for automatic workouts.
struct PlacementGuideView: View {
    let exercise: Exercise?
    @Environment(\.dismiss) private var dismiss
    @State private var shown = false

    private struct Step: Identifiable {
        let id = UUID()
        let symbol: String
        let text: String
    }

    private var steps: [Step] {
        guard let exercise else {
            return [
                Step(symbol: "iphone", text: "Stand your phone up 6–10 feet (2–3 m) away. Landscape is best for floor exercises, portrait for standing ones."),
                Step(symbol: "figure.stand", text: "Get your **whole body** on screen, head to feet. The green skeleton shows what the app sees."),
                Step(symbol: "figure.run", text: "**Just start.** Counting starts after **3 reps** (2 for pull-ups and burpees, 8 seconds of plank). Those first reps count too."),
                Step(symbol: "arrow.triangle.swap", text: "Switch exercises whenever you like. Pause a few seconds between them so the change is clear."),
                Step(symbol: "arrow.left.and.right", text: "Side-on works best for push-ups, sit-ups, burpees, lunges and plank. Face the camera for jumping jacks and pull-ups."),
            ]
        }
        return switch exercise {
        case .pushup:
            [
                Step(symbol: "iphone.landscape", text: "Turn your phone sideways (landscape) and lean it against something on the floor."),
                Step(symbol: "arrow.left.and.right", text: "Put it 5–7 feet (1.5–2 m) to your **side**, so the camera sees you from the side."),
                Step(symbol: "figure.stand", text: "Your **whole body**, head to feet, must be on screen. The green skeleton shows what the app sees."),
                Step(symbol: "arrow.down.and.line.horizontal.and.arrow.up", text: "Start at the top with straight arms. Go down until your elbows reach 90°, then push all the way back up."),
                Step(symbol: "ruler", text: "Keep your body in a straight line. Sagging hips or half reps don't count."),
            ]
        case .pullup:
            [
                Step(symbol: "iphone", text: "Stand the phone upright (portrait) on the floor or a shelf, **in front of the bar**, 6–10 feet (2–3 m) away."),
                Step(symbol: "person.fill.viewfinder", text: "**Face the camera.** Your hands on the bar and your whole body hanging below must be on screen."),
                Step(symbol: "arrow.down.to.line", text: "Start from a dead hang with both arms fully straight."),
                Step(symbol: "arrow.up.to.line", text: "Pull until your chin is over the bar, then lower all the way back to a dead hang."),
                Step(symbol: "hand.raised.fill", text: "Keep your hands on the bar. If your hands move, the rep is thrown out."),
            ]
        case .squat:
            [
                Step(symbol: "iphone", text: "Stand the phone upright (portrait) against something at about knee height, 6–8 feet (2–2.5 m) away."),
                Step(symbol: "person.fill.viewfinder", text: "Face the camera or stand sideways. Either works. Your **whole body**, head to feet, must be on screen."),
                Step(symbol: "figure.stand", text: "Start standing tall and hold still for a second so the app can measure you."),
                Step(symbol: "arrow.down.to.line", text: "Squat until your hips are level with your knees, then stand all the way back up."),
                Step(symbol: "chevron.up", text: "Keep your chest up. Folding over toward the floor doesn't count."),
            ]
        case .jumpingJack:
            [
                Step(symbol: "iphone", text: "Stand the phone upright (portrait) against something at about knee height, 6–8 feet (2–2.5 m) away."),
                Step(symbol: "person.fill.viewfinder", text: "**Face the camera.** Your whole body, including your hands above your head, must be on screen."),
                Step(symbol: "figure.stand", text: "Start with your feet together and your arms down by your sides."),
                Step(symbol: "arrow.up.left.and.arrow.down.right", text: "Jump your feet wide and bring your hands up over your head, then jump back in."),
                Step(symbol: "hand.raised.fill", text: "Both arms and legs have to open. Arms only or legs only doesn't count."),
            ]
        case .lunge:
            [
                Step(symbol: "iphone", text: "Stand the phone upright (portrait) at about knee height, 6–8 feet (2–2.5 m) away."),
                Step(symbol: "arrow.left.and.right", text: "Stand **sideways** to the camera with your **whole body** on screen."),
                Step(symbol: "figure.step.training", text: "Take a big step forward and keep both feet planted there. Hold still a second so the app can measure you."),
                Step(symbol: "arrow.down.to.line", text: "Drop your back knee toward the floor until your front thigh is about level, then push back up."),
                Step(symbol: "arrow.triangle.swap", text: "Switch legs whenever you like: step, pause standing tall, then keep going."),
            ]
        case .situp:
            [
                Step(symbol: "iphone.landscape", text: "Turn your phone sideways (landscape) and lean it against something on the floor."),
                Step(symbol: "arrow.left.and.right", text: "Put it 5–7 feet (1.5–2 m) to your **side**, so the camera sees you from the side."),
                Step(symbol: "bed.double.fill", text: "Lie on your back with your knees bent. Your head, hips and feet must be on screen."),
                Step(symbol: "arrow.up.to.line", text: "Sit all the way up until your chest is nearly upright, then lie all the way back down."),
                Step(symbol: "hand.raised.fill", text: "Half sit-ups and crunches don't count. Your shoulders need to come right up."),
            ]
        case .burpee:
            [
                Step(symbol: "iphone.landscape", text: "Turn your phone sideways (landscape) and stand it up 7–10 feet (2–3 m) to your **side**."),
                Step(symbol: "figure.stand", text: "Your **whole body**, standing and lying down, must fit on screen. Check both before you start."),
                Step(symbol: "arrow.down.to.line", text: "From standing, drop your hands to the floor and jump your feet back into a plank."),
                Step(symbol: "arrow.up.to.line", text: "Jump your feet back in and stand all the way up. That's one."),
                Step(symbol: "bolt.fill", text: "A jump at the top is great but optional. Going all the way down and all the way up is what counts."),
            ]
        case .plank:
            [
                Step(symbol: "iphone.landscape", text: "Turn your phone sideways (landscape) and lean it against something on the floor."),
                Step(symbol: "arrow.left.and.right", text: "Put it 5–7 feet (1.5–2 m) to your **side**, so the camera sees you from the side."),
                Step(symbol: "figure.pilates", text: "Get into a plank on your forearms or hands. Your **whole body** must be on screen."),
                Step(symbol: "ruler", text: "Keep a straight line from shoulders to ankles. The clock pauses if your hips sag or pike up."),
                Step(symbol: "timer", text: "Every 30 seconds held earns a minute. You'll hear the time every 10 seconds."),
            ]
        }
    }

    private let tips: [(String, String)] = [
        ("sun.max.fill", "Use good lighting. Avoid a bright window behind you."),
        ("speaker.wave.2.fill", "Counts are said out loud, so you don't need to watch the screen."),
        ("arrow.triangle.2.circlepath.camera.fill", "The back camera gives a sharper, wider view."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                    hero.entrance(0)
                    VStack(alignment: .leading, spacing: Theme.Space.l) {
                        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                            stepRow(number: index + 1, step: step)
                                .entrance(index + 1)
                        }
                    }
                    Card(padding: Theme.Space.l) {
                        VStack(alignment: .leading, spacing: Theme.Space.m) {
                            Text("Tips").eyebrow()
                            ForEach(tips, id: \.1) { symbol, text in
                                HStack(alignment: .top, spacing: Theme.Space.m) {
                                    Image(systemName: symbol).foregroundStyle(Theme.textSecondary).frame(width: 24)
                                    Text(text).font(Theme.captionFont).foregroundStyle(Theme.textBody)
                                }
                            }
                        }
                    }
                }
                .padding(Theme.Space.xl)
            }
            .scrollIndicators(.hidden)

            Button("Got it") { dismiss() }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, Theme.Space.xl)
                .padding(.bottom, Theme.Space.l)
        }
        .appBackground()
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.visible)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            IconBadge(symbol: exercise?.symbolName ?? "figure.mixed.cardio", size: 72)
                // A few reps' worth of bounce when the guide opens, then it rests.
                .symbolEffect(.bounce.down, options: .repeat(3), value: shown)
                .onAppear { shown = true }
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text("Setup").eyebrow()
                Text(exercise?.displayName ?? "Any exercise").font(Theme.titleFont).tracking(Theme.Tracking.title).foregroundStyle(Theme.textPrimary)
                Text(exercise.map { "\($0.rateText) · \($0.isTimed ? "only good form counts" : "only clean reps count")" }
                     ?? "Recognized automatically · only clean reps count")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.top, Theme.Space.l)
    }

    private func stepRow(number: Int, step: Step) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            Text("\(number)")
                .font(Theme.captionBold)
                .foregroundStyle(Theme.background)
                .frame(width: 28, height: 28)
                .background(Theme.chalk, in: Circle())
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Image(systemName: step.symbol)
                    .font(.system(size: Theme.Size.body, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                Text(.init(step.text))
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.textBody)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
