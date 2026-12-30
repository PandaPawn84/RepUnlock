import Foundation

/// The rules of the weekly friends leaderboard. Change numbers here to tweak it.
enum CompetitionRules {
    /// Minutes for every app, the Monday after you finish first.
    static let winnerBonus = 10
    /// Minutes owed, the Monday after you finish last.
    static let loserDebt = 5
    /// Stakes only apply when at least this many people are on the board (you included).
    static let minimumPlayers = 3
    /// Invites stop working after this many days.
    static let inviteDays = 7
    /// Letters and digits that can't be mistaken for each other (no 0/O, 1/I/L, 2/Z, 5/S, 8/B).
    static let codeAlphabet = Array("ACDEFGHJKMNPQRTUVWXY34679")
    static let codeLength = 6

    static func makeInviteCode() -> String {
        String((0..<codeLength).map { _ in codeAlphabet.randomElement()! })
    }

    /// Upper-cases a typed code and drops spaces and dashes. Nil if it can't be a code.
    static func normalizeCode(_ text: String) -> String? {
        let code = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard code.count == codeLength, code.allSatisfy(codeAlphabet.contains) else { return nil }
        return code
    }
}

/// Weeks run Monday to Sunday in the phone's time zone.
enum CompetitionWeek {
    static func calendar(from base: Calendar = .current) -> Calendar {
        var c = base
        c.firstWeekday = 2
        return c
    }

    /// Midnight at the start of the Monday on or before `date`.
    static func start(of date: Date, calendar base: Calendar = .current) -> Date {
        let c = calendar(from: base)
        return c.dateInterval(of: .weekOfYear, for: date)?.start ?? c.startOfDay(for: date)
    }

    static func previous(_ weekStart: Date, calendar: Calendar = .current) -> Date {
        start(of: calendar.date(byAdding: .day, value: -7, to: weekStart) ?? weekStart, calendar: calendar)
    }

    /// A stable name for the week shared between phones, like "2026-12-14".
    static func id(_ weekStart: Date, calendar: Calendar = .current) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: weekStart)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }
}

/// One person's place on a weekly leaderboard.
struct Standing: Equatable, Identifiable {
    var id: String
    var name: String
    var minutes: Int
    var isMe = false
}

enum StakesOutcome: String, Codable, Equatable {
    case won, last, neither
}

enum Leaderboard {
    /// Most minutes first. Ties share a rank and are listed by name.
    static func ranked(_ standings: [Standing]) -> [(rank: Int, standing: Standing)] {
        let sorted = standings.sorted {
            $0.minutes != $1.minutes ? $0.minutes > $1.minutes
                : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        var result: [(Int, Standing)] = []
        for (i, s) in sorted.enumerated() {
            let rank = i > 0 && sorted[i - 1].minutes == s.minutes ? result[i - 1].0 : i + 1
            result.append((rank, s))
        }
        return result
    }

    /// Who's on the board for stakes: you, plus friends who earned something that week.
    /// Friends with nothing are treated as not playing, so one inactive friend can't save you.
    static func players(_ standings: [Standing]) -> [Standing] {
        standings.filter { $0.isMe || $0.minutes > 0 }
    }

    /// Whether you finished first, last, or neither. Ties for first all win and ties for
    /// last all lose, but if everyone tied nobody wins or loses.
    static func outcome(_ standings: [Standing]) -> StakesOutcome {
        let players = players(standings)
        guard players.count >= CompetitionRules.minimumPlayers,
              let me = players.first(where: \.isMe),
              let top = players.map(\.minutes).max(),
              let bottom = players.map(\.minutes).min(),
              top != bottom else { return .neither }
        if me.minutes == top { return .won }
        if me.minutes == bottom { return .last }
        return .neither
    }

    static func bonus(for outcome: StakesOutcome) -> Int { outcome == .won ? CompetitionRules.winnerBonus : 0 }
    static func debt(for outcome: StakesOutcome) -> Int { outcome == .last ? CompetitionRules.loserDebt : 0 }
}
