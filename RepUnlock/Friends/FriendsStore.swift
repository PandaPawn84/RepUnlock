import Combine
import Foundation

struct Friend: Codable, Equatable, Identifiable {
    var id: String
    var name: String
}

struct PendingInvite: Codable, Equatable {
    var code: String
    var created: Date
}

/// How a finished week went, shown on the Friends tab during the next week.
struct WeekResult: Codable, Equatable {
    var week: String
    var outcome: StakesOutcome
    var winnerName: String
    var winnerMinutes: Int
    var players: Int
    /// The day the bonus or debt was applied.
    var settledOn: Date
}

/// Your friends, this week's leaderboard, invites, and Monday's bonus or debt.
/// Friends and invites are kept on this phone; scores and invites are shared through iCloud.
@MainActor
final class FriendsStore: ObservableObject {
    enum Status: Equatable { case starting, ready, noAccount }

    @Published private(set) var status = Status.starting
    @Published var problem: String?
    @Published private(set) var friends: [Friend] = []
    @Published private(set) var myName = ""
    /// This week's minutes for each friend, by ID.
    @Published private(set) var friendMinutes: [String: Int] = [:]
    @Published private(set) var lastWeek: WeekResult?
    @Published private(set) var pendingInvites: [PendingInvite] = []

    private let store: BankStore
    private let backend: FriendsBackend
    private var myID: String?
    private var refreshing = false
    /// What was last uploaded for each week, so unchanged totals aren't sent again.
    private var uploaded: [String: WeekScore] = [:]
    private var watcher: AnyCancellable?
    private let defaults = UserDefaults.standard

    init(store: BankStore) {
        self.store = store
        #if targetEnvironment(simulator)
        backend = DemoFriendsBackend.shared
        #else
        backend = CloudFriendsBackend()
        #endif
        myName = defaults.string(forKey: Keys.name) ?? ""
        friends = load([Friend].self, Keys.friends) ?? []
        pendingInvites = load([PendingInvite].self, Keys.invites) ?? []
        lastWeek = load(WeekResult.self, Keys.lastWeek)
        // Send this week's total a few seconds after it changes.
        watcher = store.$state
            .map { Int($0.exerciseMinutes(inWeekStarting: CompetitionWeek.start(of: .now))) }
            .removeDuplicates()
            .debounce(for: .seconds(3), scheduler: RunLoop.main)
            .sink { [weak self] _ in Task { await self?.uploadQuietly() } }
    }

    // MARK: - Leaderboard

    var thisWeek: Date { CompetitionWeek.start(of: .now) }

    var myMinutes: Int { Int(store.state.exerciseMinutes(inWeekStarting: thisWeek)) }

    var standings: [Standing] {
        [Standing(id: myID ?? "me", name: myName.isEmpty ? "You" : myName, minutes: myMinutes, isMe: true)]
            + friends.map { Standing(id: $0.id, name: $0.name, minutes: friendMinutes[$0.id] ?? 0) }
    }

    // MARK: - Refresh

    /// Checks invites, sends your totals, fetches friends' totals, and settles last week once.
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        store.refresh()
        do {
            let id = try await backend.playerID()
            myID = id
            status = .ready
            guard !myName.isEmpty else { return }
            try await checkInvites()
            let previous = CompetitionWeek.previous(thisWeek)
            try await upload(week: previous)
            try await upload(week: thisWeek)
            let scores = try await backend.scores(players: friends.map(\.id), week: CompetitionWeek.id(thisWeek))
            friendMinutes = scores.mapValues(\.minutes)
            renameFriends(from: scores)
            try await settle(previous)
            problem = nil
        } catch FriendsError.noAccount {
            status = .noAccount
        } catch {
            problem = error.localizedDescription
        }
    }

    private func uploadQuietly() async {
        guard myID != nil else { return }
        try? await upload(week: thisWeek)
    }

    private func upload(week: Date) async throws {
        guard let myID, !myName.isEmpty else { return }
        let score = WeekScore(player: myID, name: myName, week: CompetitionWeek.id(week),
                              minutes: Int(store.state.exerciseMinutes(inWeekStarting: week)))
        guard uploaded[score.week] != score else { return }
        try await backend.save(score)
        uploaded[score.week] = score
    }

    /// Friends who changed their name show the new one.
    private func renameFriends(from scores: [String: WeekScore]) {
        var changed = false
        for i in friends.indices {
            if let name = scores[friends[i].id]?.name, !name.isEmpty, name != friends[i].name {
                friends[i].name = name
                changed = true
            }
        }
        if changed { save(friends, Keys.friends) }
    }

    /// The first refresh of a new week applies last week's result: bonus for first, debt for last.
    private func settle(_ week: Date) async throws {
        if let settled = store.state.lastSettledWeek, settled >= week { return }
        let weekID = CompetitionWeek.id(week)
        let scores = try await backend.scores(players: friends.map(\.id), week: weekID)
        let me = Standing(id: myID ?? "me", name: myName, minutes: Int(store.state.exerciseMinutes(inWeekStarting: week)), isMe: true)
        let all = [me] + friends.map { Standing(id: $0.id, name: scores[$0.id]?.name ?? $0.name, minutes: scores[$0.id]?.minutes ?? 0) }
        let outcome = Leaderboard.outcome(all)
        guard store.applyWeeklyStakes(week: week, bonus: Leaderboard.bonus(for: outcome),
                                      debt: Leaderboard.debt(for: outcome)) else { return }
        let players = Leaderboard.players(all)
        guard players.count > 1, let winner = Leaderboard.ranked(players).first?.standing, winner.minutes > 0 else { return }
        lastWeek = WeekResult(week: weekID, outcome: outcome, winnerName: winner.isMe ? myName : winner.name,
                              winnerMinutes: winner.minutes, players: players.count, settledOn: store.state.day)
        save(lastWeek, Keys.lastWeek)
    }

    // MARK: - Name

    func setName(_ name: String) async {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
        guard !trimmed.isEmpty else { return }
        myName = trimmed
        defaults.set(trimmed, forKey: Keys.name)
        await refresh()
    }

    // MARK: - Invites

    /// Makes a one-time invite code and remembers it until a friend accepts it.
    func createInvite() async throws -> String {
        let id = try await backend.playerID()
        myID = id
        for _ in 0..<5 {
            let code = CompetitionRules.makeInviteCode()
            do {
                try await backend.createInvite(code: code, by: InvitePerson(player: id, name: myName, created: .now))
                pendingInvites.append(PendingInvite(code: code, created: .now))
                save(pendingInvites, Keys.invites)
                return code
            } catch FriendsError.inviteUsed {
                continue
            }
        }
        throw FriendsError.other("Couldn't make an invite. Try again.")
    }

    /// Adds anyone who accepted one of your invites, and forgets invites that expired.
    private func checkInvites() async throws {
        let cutoff = Date.now.addingTimeInterval(-Double(CompetitionRules.inviteDays) * 86_400)
        var still: [PendingInvite] = []
        for invite in pendingInvites where invite.created > cutoff {
            if let person = try await backend.acceptance(code: invite.code) {
                add(Friend(id: person.player, name: person.name))
            } else {
                still.append(invite)
            }
        }
        if still != pendingInvites {
            pendingInvites = still
            save(pendingInvites, Keys.invites)
        }
    }

    /// Joins a friend's leaderboard with the code from their invite. Returns the friend.
    func join(code text: String) async throws -> Friend {
        guard let code = CompetitionRules.normalizeCode(text) else { throw FriendsError.inviteNotFound }
        let id = try await backend.playerID()
        myID = id
        guard let inviter = try await backend.invite(code: code) else { throw FriendsError.inviteNotFound }
        if inviter.player == id { throw FriendsError.ownInvite }
        let friend = Friend(id: inviter.player, name: inviter.name)
        if friends.contains(where: { $0.id == friend.id }) { return friend }
        if inviter.created < Date.now.addingTimeInterval(-Double(CompetitionRules.inviteDays) * 86_400) {
            throw FriendsError.inviteExpired
        }
        try await backend.accept(code: code, as: InvitePerson(player: id, name: myName, created: .now))
        add(friend)
        await refresh()
        return friend
    }

    func remove(_ friend: Friend) {
        friends.removeAll { $0.id == friend.id }
        friendMinutes[friend.id] = nil
        save(friends, Keys.friends)
    }

    private func add(_ friend: Friend) {
        guard friend.id != myID, !friends.contains(where: { $0.id == friend.id }) else { return }
        friends.append(friend)
        save(friends, Keys.friends)
    }

    // MARK: - Saving

    private enum Keys {
        static let name = "friends.name"
        static let friends = "friends.list.v1"
        static let invites = "friends.invites.v1"
        static let lastWeek = "friends.lastWeek.v1"
    }

    private func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
