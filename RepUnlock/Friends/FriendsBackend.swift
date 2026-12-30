import CloudKit
import Foundation

/// One person's total for one week, as stored online.
struct WeekScore: Equatable {
    var player: String
    var name: String
    var week: String
    var minutes: Int
}

/// Who made or accepted an invite.
struct InvitePerson: Equatable {
    var player: String
    var name: String
    var created: Date
}

enum FriendsError: LocalizedError, Equatable {
    case noAccount
    case offline
    case inviteNotFound
    case inviteUsed
    case inviteExpired
    case ownInvite
    case other(String)

    var errorDescription: String? {
        switch self {
        case .noAccount: "Sign in to iCloud in the Settings app to compete with friends."
        case .offline: "You're offline. The leaderboard updates when you're back online."
        case .inviteNotFound: "No invite has that code. Check it with your friend."
        case .inviteUsed: "Someone already used that invite. Ask your friend for a new one."
        case .inviteExpired: "That invite has expired. Ask your friend for a new one."
        case .ownInvite: "That's your own invite. Send it to a friend instead."
        case .other(let text): text
        }
    }
}

/// Where scores and invites are kept. CloudKit on a phone, a made-up set of friends in the simulator.
protocol FriendsBackend {
    /// A stable ID for this person (their iCloud account), the same after reinstalling.
    func playerID() async throws -> String
    func save(_ score: WeekScore) async throws
    /// Scores for these people for one week, keyed by player. People with no score are left out.
    func scores(players: [String], week: String) async throws -> [String: WeekScore]
    /// Throws `inviteUsed` if the code is already taken (pick another).
    func createInvite(code: String, by person: InvitePerson) async throws
    func invite(code: String) async throws -> InvitePerson?
    /// Throws `inviteUsed` if someone else accepted first.
    func accept(code: String, as person: InvitePerson) async throws
    /// Who accepted this invite, if anyone yet.
    func acceptance(code: String) async throws -> InvitePerson?
}

// MARK: - CloudKit

/// Uses the public CloudKit database. Anyone with the app can read records; only the person
/// who made a record can change it. Everything is fetched by name, so no search indexes are needed.
///
/// Records:
/// - `Score`  "<player>_<week>": player, name, week, minutes
/// - `Invite` "invite_<code>": player, name
/// - `Accept` "accept_<code>": player, name
struct CloudFriendsBackend: FriendsBackend {
    static let containerID = "iCloud.com.adenhochberg.RepUnlock"
    private let container = CKContainer(identifier: CloudFriendsBackend.containerID)
    private var db: CKDatabase { container.publicCloudDatabase }

    func playerID() async throws -> String {
        try await translate {
            guard try await container.accountStatus() == .available else { throw FriendsError.noAccount }
            return try await container.userRecordID().recordName
        }
    }

    func save(_ score: WeekScore) async throws {
        let record = CKRecord(recordType: "Score", recordID: .init(recordName: "\(score.player)_\(score.week)"))
        record["player"] = score.player
        record["name"] = score.name
        record["week"] = score.week
        record["minutes"] = score.minutes
        try await translate {
            _ = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        }
    }

    func scores(players: [String], week: String) async throws -> [String: WeekScore] {
        guard !players.isEmpty else { return [:] }
        let ids = players.map { CKRecord.ID(recordName: "\($0)_\(week)") }
        let results = try await translate { try await db.records(for: ids) }
        var scores: [String: WeekScore] = [:]
        for case .success(let record) in results.values {
            guard let player = record["player"] as? String else { continue }
            scores[player] = WeekScore(player: player, name: record["name"] as? String ?? "",
                                       week: week, minutes: record["minutes"] as? Int ?? 0)
        }
        return scores
    }

    func createInvite(code: String, by person: InvitePerson) async throws {
        try await insert(type: "Invite", name: "invite_\(code)", person: person)
    }

    func invite(code: String) async throws -> InvitePerson? {
        try await fetchPerson("invite_\(code)")
    }

    func accept(code: String, as person: InvitePerson) async throws {
        try await insert(type: "Accept", name: "accept_\(code)", person: person)
    }

    func acceptance(code: String) async throws -> InvitePerson? {
        try await fetchPerson("accept_\(code)")
    }

    /// Saves a new record, failing with `inviteUsed` if one with that name already exists.
    private func insert(type: String, name: String, person: InvitePerson) async throws {
        let record = CKRecord(recordType: type, recordID: .init(recordName: name))
        record["player"] = person.player
        record["name"] = person.name
        let results = try await translate {
            try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
        }
        if case .failure(let error)? = results.saveResults[record.recordID] {
            if (error as? CKError)?.code == .serverRecordChanged { throw FriendsError.inviteUsed }
            throw Self.friendly(error)
        }
    }

    private func fetchPerson(_ name: String) async throws -> InvitePerson? {
        do {
            let record = try await db.record(for: .init(recordName: name))
            guard let player = record["player"] as? String else { return nil }
            return InvitePerson(player: player, name: record["name"] as? String ?? "",
                                created: record.creationDate ?? .now)
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        } catch {
            throw Self.friendly(error)
        }
    }

    private func translate<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch { throw Self.friendly(error) }
    }

    static func friendly(_ error: Error) -> Error {
        if error is FriendsError { return error }
        guard let ck = error as? CKError else { return FriendsError.other(error.localizedDescription) }
        switch ck.code {
        case .notAuthenticated: return FriendsError.noAccount
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return FriendsError.offline
        case .serverRecordChanged: return FriendsError.inviteUsed
        default: return FriendsError.other("iCloud couldn't update the leaderboard (\(ck.code.rawValue)). Try again later.")
        }
    }
}

// MARK: - Simulator

#if targetEnvironment(simulator)
/// Pretend friends for trying the feature in the simulator, which can't use iCloud here.
/// Invites you make are accepted by a made-up friend; scores live only while the app runs.
final class DemoFriendsBackend: FriendsBackend, @unchecked Sendable {
    static let shared = DemoFriendsBackend()
    private var scoresByID: [String: WeekScore] = [:]
    private var invites: [String: InvitePerson] = [:]
    private var accepts: [String: InvitePerson] = [:]
    private var nextFriend = 0
    private let names = ["Jordan", "Sam", "Priya", "Leo", "Maya"]
    private let lock = NSLock()

    func playerID() async throws -> String { "me" }

    func save(_ score: WeekScore) async throws {
        lock.withLock { scoresByID["\(score.player)_\(score.week)"] = score }
    }

    func scores(players: [String], week: String) async throws -> [String: WeekScore] {
        lock.withLock {
            var result: [String: WeekScore] = [:]
            for p in players { if let s = scoresByID["\(p)_\(week)"] { result[p] = s } }
            return result
        }
    }

    func createInvite(code: String, by person: InvitePerson) async throws {
        lock.withLock { invites[code] = person }
    }

    func invite(code: String) async throws -> InvitePerson? {
        if let found = lock.withLock({ invites[code] }) { return found }
        // Any code typed in the simulator joins a made-up friend.
        let person = makeFriend()
        lock.withLock { invites[code] = person }
        return person
    }

    func accept(code: String, as person: InvitePerson) async throws {
        try lock.withLock {
            if accepts[code] != nil { throw FriendsError.inviteUsed }
            accepts[code] = person
        }
    }

    /// Your own invites get accepted by a made-up friend the first time they're checked.
    func acceptance(code: String) async throws -> InvitePerson? {
        if let found = lock.withLock({ accepts[code] }) { return found }
        let person = makeFriend()
        lock.withLock { accepts[code] = person }
        return person
    }

    /// A friend with scores for this week and last week.
    private func makeFriend() -> InvitePerson {
        lock.withLock {
            let name = names[nextFriend % names.count]
            nextFriend += 1
            let player = "demo-\(name.lowercased())"
            let thisWeek = CompetitionWeek.start(of: .now)
            let lastWeek = CompetitionWeek.previous(thisWeek)
            for (week, minutes) in [(thisWeek, Int.random(in: 10...140)), (lastWeek, Int.random(in: 20...300))] {
                let weekID = CompetitionWeek.id(week)
                scoresByID["\(player)_\(weekID)"] = WeekScore(player: player, name: name, week: weekID, minutes: minutes)
            }
            return InvitePerson(player: player, name: name, created: .now)
        }
    }
}
#endif
