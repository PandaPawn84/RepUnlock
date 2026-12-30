import SwiftUI

/// The weekly leaderboard with friends: rankings, last week's result, invites.
struct FriendsView: View {
    @EnvironmentObject private var friends: FriendsStore
    @EnvironmentObject private var store: BankStore
    @EnvironmentObject private var router: AppRouter
    @State private var showingInvite = false
    @State private var joining: JoinRequest?
    @State private var editingName = false
    @State private var nameDraft = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                    header.entrance(0)
                    switch friends.status {
                    case .noAccount:
                        Banner(symbol: "icloud.slash", tint: Theme.warning) {
                            Text(FriendsError.noAccount.localizedDescription)
                        }
                    case .starting where friends.myName.isEmpty:
                        ProgressView().frame(maxWidth: .infinity)
                    case _ where friends.myName.isEmpty:
                        NameSetup { name in Task { await friends.setName(name) } }.entrance(1)
                    default:
                        content
                    }
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxxl)
            }
            .scrollIndicators(.hidden)
            .refreshable { await friends.refresh() }
            .statusBarFade()
            .appBackground()
            .toolbar(.hidden, for: .navigationBar)
            .task { await friends.refresh() }
            .sheet(isPresented: $showingInvite, onDismiss: { Task { await friends.refresh() } }) {
                InviteSheet()
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $joining) { request in
                JoinSheet(code: request.code)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
            .onChange(of: router.joinCode, initial: true) { _, code in
                guard let code else { return }
                joining = JoinRequest(code: code)
                router.joinCode = nil
            }
            .alert("Your name", isPresented: $editingName) {
                TextField("Name", text: $nameDraft)
                Button("Save") { Task { await friends.setName(nameDraft) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This is what your friends see on their leaderboard.")
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text("Friends").eyebrow()
            Text(headline).font(Theme.titleFont).tracking(Theme.Tracking.title)
                .foregroundStyle(Theme.textPrimary)
        }
    }

    private var headline: String {
        guard !friends.friends.isEmpty, !friends.myName.isEmpty else { return "Compete each week" }
        let ranked = Leaderboard.ranked(friends.standings)
        guard let mine = ranked.first(where: { $0.standing.isMe }) else { return "This week" }
        let tied = ranked.filter { $0.rank == mine.rank }.count > 1
        let place = Self.ordinal(mine.rank)
        return "\(tied ? "Tied for" : "You're") \(place) of \(ranked.count)"
    }

    static func ordinal(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        return f.string(from: n as NSNumber) ?? "\(n)"
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if let problem = friends.problem {
            Banner(symbol: "exclamationmark.icloud", tint: Theme.warning) { Text(problem) }
        }
        if let result = friends.lastWeek { lastWeekBanner(result).entrance(1) }
        board.entrance(2)
        actions.entrance(3)
        rules.entrance(4)
    }

    private func lastWeekBanner(_ result: WeekResult) -> some View {
        let today = Calendar.current.isDate(result.settledOn, inSameDayAs: .now)
        return Banner(symbol: result.outcome == .last ? "arrow.down.circle" : "trophy",
                      tint: result.outcome == .last ? Theme.warning : Theme.accent) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                switch result.outcome {
                case .won:
                    Text("You finished first last week with \(result.winnerMinutes) min")
                    if today {
                        Text("\(CompetitionRules.winnerBonus) extra minutes on every app today")
                            .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                    }
                case .last:
                    Text("You finished last of \(result.players) last week")
                    if today {
                        Text("\(CompetitionRules.loserDebt) minutes added to what you owe today")
                            .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                    }
                case .neither:
                    Text("\(result.winnerName) won last week with \(result.winnerMinutes) min")
                }
            }
        }
    }

    // MARK: - Leaderboard

    private var board: some View {
        let ranked = Leaderboard.ranked(friends.standings)
        let leader = max(ranked.first?.standing.minutes ?? 0, 1)
        return Card(padding: Theme.Space.m) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text("This week").eyebrow()
                    Spacer()
                    Text(weekLabel).font(Theme.captionFont).foregroundStyle(Theme.textSecondary).monospacedDigit()
                }
                .padding(.horizontal, Theme.Space.m)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xs)

                ForEach(ranked, id: \.standing.id) { entry in
                    row(rank: entry.rank, entry.standing, leader: leader)
                }

                if friends.friends.isEmpty {
                    Text("Invite friends and they'll show up here.")
                        .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.vertical, Theme.Space.s)
                }
            }
        }
    }

    private func row(rank: Int, _ s: Standing, leader: Int) -> some View {
        HStack(spacing: Theme.Space.m) {
            Text("\(rank)")
                .font(Theme.captionBold).monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 20, alignment: .leading)
            Monogram(name: s.name, highlighted: s.isMe)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(s.name).font(Theme.bodyFont).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    if s.isMe { Text("You").font(Theme.captionFont).foregroundStyle(Theme.textSecondary) }
                    Spacer(minLength: Theme.Space.s)
                    Text("\(s.minutes) min").font(Theme.bodyBold).monospacedDigit().foregroundStyle(Theme.textPrimary)
                }
                MiniBar(progress: Double(s.minutes) / Double(leader),
                        tint: s.isMe ? Theme.accent : Theme.chalk.opacity(0.32))
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.m)
        .background(s.isMe ? Theme.raised : .clear,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
        .contentShape(Rectangle())
        .contextMenu {
            if let friend = friends.friends.first(where: { $0.id == s.id }) {
                Button("Remove \(friend.name)", systemImage: "person.badge.minus", role: .destructive) {
                    friends.remove(friend)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Self.ordinal(rank)), \(s.isMe ? "you" : s.name), \(s.minutes) minutes")
    }

    private var weekLabel: String {
        let start = friends.thisWeek
        let end = Calendar.current.date(byAdding: .day, value: 6, to: start) ?? start
        let f = Date.FormatStyle().month(.abbreviated).day()
        let today = Calendar.current.startOfDay(for: .now)
        let left = (Calendar.current.dateComponents([.day], from: today, to: end).day ?? 0)
        let leftText = left == 0 ? "last day" : "\(left + 1) days left"
        return "\(start.formatted(f)) – \(end.formatted(f)) · \(leftText)"
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: Theme.Space.m) {
            Button { showingInvite = true } label: {
                Label("Invite a friend", systemImage: "person.badge.plus")
            }
            .buttonStyle(PrimaryButtonStyle())
            Button { joining = JoinRequest(code: "") } label: {
                Text("Enter a code")
            }
            .buttonStyle(SecondaryButtonStyle())
            if !friends.pendingInvites.isEmpty {
                let n = friends.pendingInvites.count
                Text("\(n) \(n == 1 ? "invite" : "invites") waiting for a friend to join")
                    .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("How it works").eyebrow()
            ruleLine("figure.strengthtraining.functional",
                     "Minutes from camera exercises count, even past your daily cap. Steps and runs don't")
            ruleLine("trophy",
                     "First place starts Monday with \(CompetitionRules.winnerBonus) extra minutes on every app")
            ruleLine("arrow.down.circle",
                     "Last place starts Monday owing \(CompetitionRules.loserDebt) minutes")
            ruleLine("person.3",
                     "Bonus and debt need \(CompetitionRules.minimumPlayers) or more people with exercise minutes that week")
            Button {
                nameDraft = friends.myName
                editingName = true
            } label: {
                Text("Competing as **\(friends.myName)** · Change")
                    .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
            }
            .padding(.top, Theme.Space.xs)
            #if targetEnvironment(simulator)
            Text("Simulator: invites and codes add made-up friends.")
                .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
            #endif
        }
    }

    private func ruleLine(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 28)
            Text(text).font(Theme.captionFont).foregroundStyle(Theme.textBody)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct JoinRequest: Identifiable {
    let id = UUID()
    var code: String
}

/// A circle with someone's initials.
struct Monogram: View {
    let name: String
    var highlighted = false

    private var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    var body: some View {
        Text(initials)
            .font(Theme.captionBold)
            .foregroundStyle(highlighted ? Theme.background : Theme.textPrimary)
            .frame(width: 32, height: 32)
            .background(highlighted ? Theme.accent : Theme.chalk.opacity(0.12), in: Circle())
            .accessibilityHidden(true)
    }
}

/// First run: pick the name friends will see.
private struct NameSetup: View {
    var onSave: (String) -> Void
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text("Pick a name").font(Theme.bodyBold).foregroundStyle(Theme.textPrimary)
                    Text("Friends see this name and your weekly exercise minutes. Nothing about your steps and runs, which apps you block or how long you use them.")
                        .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                TextField("Your name", text: $name)
                    .textContentType(.givenName)
                    .submitLabel(.done)
                    .focused($focused)
                    .padding(.horizontal, Theme.Space.l)
                    .frame(minHeight: 48)
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                    .onSubmit(save)
                Button("Continue", action: save)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func save() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        focused = false
        onSave(name)
    }
}

/// Shows a fresh invite code as keycaps, with a button to send it.
private struct InviteSheet: View {
    @EnvironmentObject private var friends: FriendsStore
    @State private var code: String?
    @State private var problem: String?

    var body: some View {
        VStack(spacing: Theme.Space.xl) {
            VStack(spacing: Theme.Space.s) {
                Text("Invite a friend").font(Theme.titleFont).tracking(Theme.Tracking.title)
                    .foregroundStyle(Theme.textPrimary)
                Text("When they join, you'll both see each other on your weekly leaderboard.")
                    .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if let code {
                CodeKeys(code: code)
                ShareLink(item: message(code)) {
                    Label("Send invite", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PrimaryButtonStyle())
                Text("Works for one friend · expires in \(CompetitionRules.inviteDays) days")
                    .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
            } else if let problem {
                Text(problem).font(Theme.bodyFont).foregroundStyle(Theme.textBody).multilineTextAlignment(.center)
                Button("Try again") { Task { await make() } }.buttonStyle(SecondaryButtonStyle())
            } else {
                ProgressView().frame(height: 64)
            }
        }
        .padding(Theme.Space.xl)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationBackground(Theme.surface)
        .task { await make() }
    }

    private func make() async {
        problem = nil
        do { code = try await friends.createInvite() } catch { problem = error.localizedDescription }
    }

    private func message(_ code: String) -> String {
        "Compete with me on RepUnlock this week. Open repunlock://join/\(code) or enter code \(code) on the Friends tab."
    }
}

/// The code, one character per keycap.
private struct CodeKeys: View {
    let code: String

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            ForEach(Array(code.enumerated()), id: \.offset) { _, ch in
                Text(String(ch))
                    .font(.system(size: 28, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 56)
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                    .overlay(alignment: .bottom) {
                        // A darker lip along the bottom, like a key.
                        RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 1)
                    }
            }
        }
        .textSelection(.enabled)
        .accessibilityElement()
        .accessibilityLabel("Invite code \(code.map(String.init).joined(separator: " "))")
    }
}

/// Type or paste a friend's code (or arrive here from their link).
private struct JoinSheet: View {
    @EnvironmentObject private var friends: FriendsStore
    @Environment(\.dismiss) private var dismiss
    @State var code: String
    @State private var working = false
    @State private var problem: String?
    @State private var joined: Friend?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: Theme.Space.xl) {
            VStack(spacing: Theme.Space.s) {
                Text(joined.map { "You and \($0.name) are competing" } ?? "Join a friend")
                    .font(Theme.titleFont).tracking(Theme.Tracking.title)
                    .foregroundStyle(Theme.textPrimary).multilineTextAlignment(.center)
                Text(joined == nil ? "Enter the six-character code from their invite."
                                   : "You'll both see each other on your weekly leaderboard.")
                    .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if joined == nil {
                TextField("Code", text: $code)
                    .font(.system(size: 28, weight: .semibold, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .frame(minHeight: 56)
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                    .onSubmit(join)
                if let problem {
                    Text(problem).font(Theme.captionFont).foregroundStyle(Theme.warning).multilineTextAlignment(.center)
                }
                Button(action: join) {
                    if working { ProgressView().tint(Theme.background) } else { Text("Join") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(working || CompetitionRules.normalizeCode(code) == nil || friends.myName.isEmpty)
                if friends.myName.isEmpty {
                    Text("Pick a name on the Friends tab first.")
                        .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                }
            } else {
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(Theme.Space.xl)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationBackground(Theme.surface)
        .onAppear { if code.isEmpty { focused = true } }
    }

    private func join() {
        guard !working else { return }
        working = true
        problem = nil
        Task {
            do {
                joined = try await friends.join(code: code)
                Haptics.success()
            } catch {
                problem = error.localizedDescription
            }
            working = false
        }
    }
}
