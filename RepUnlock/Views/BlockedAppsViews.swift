import FamilyControls
import ManagedSettings
import SwiftUI

/// Apple's app picker, wrapped with Cancel and Save.
/// New picks are blocked right away. Anything unticked stays blocked until tomorrow.
struct BlockedAppsPicker: View {
    @EnvironmentObject private var store: BankStore
    @Environment(\.dismiss) private var dismiss
    @State private var selection = FamilyActivitySelection()

    var body: some View {
        NavigationStack {
            FamilyActivityPicker(selection: $selection)
                .navigationTitle("Apps to block")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            store.setBlockedItems(Self.ids(from: selection))
                            dismiss()
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    Text("Unticked apps stay blocked until tomorrow.")
                        .font(Theme.captionFont)
                        .foregroundStyle(.secondary)
                        .padding(8)
                }
        }
        .tint(Theme.accent)
        .onAppear { selection = Self.selection(from: store.state) }
    }

    /// The current block list, minus anything already set to come off tomorrow.
    static func selection(from state: BankState) -> FamilyActivitySelection {
        var selection = FamilyActivitySelection()
        for item in state.blockedAppIDs.filter({ !state.pendingRemovals.contains($0) }).blockedItems {
            switch item {
            case .app(let token): selection.applicationTokens.insert(token)
            case .category(let token): selection.categoryTokens.insert(token)
            case .web(let token): selection.webDomainTokens.insert(token)
            }
        }
        return selection
    }

    static func ids(from selection: FamilyActivitySelection) -> [String] {
        selection.applicationTokens.map { BlockedItem.app($0).id }
            + selection.categoryTokens.map { BlockedItem.category($0).id }
            + selection.webDomainTokens.map { BlockedItem.web($0).id }
    }
}

/// One blocked app (or category, or website): icon, name, minutes left and a bar.
struct BlockedItemRow: View {
    let id: String
    let state: BankState

    var body: some View {
        let left = state.remainingMinutes(forApp: id)
        let locked = left == 0 && !state.isEmergencyActive(at: .now)
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.m) {
                itemLabel
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                if locked {
                    Label("Locked", systemImage: "lock.fill")
                        .font(Theme.captionBold)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    Text("\(left) min")
                        .font(Theme.bodyBold)
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                }
            }
            MiniBar(progress: state.creditedMinutes > 0 ? Double(left) / Double(state.creditedMinutes) : 0)
            if state.pendingRemovals.contains(id) {
                Text("Unblocks tomorrow").font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var itemLabel: some View {
        switch BlockedItem(id: id) {
        case .app(let token): Label(token)
        case .category(let token): Label(token)
        case .web(let token): Label(token)
        case nil: Label("Unknown app", systemImage: "questionmark.app")
        }
    }
}

/// Shown until Screen Time access is granted.
struct ScreenTimeAccessPrompt: View {
    @EnvironmentObject private var screenTime: ScreenTimeController

    var body: some View {
        EmptyStateView(symbol: "hourglass",
                       title: "Connect Screen Time",
                       message: "RepUnlock needs Screen Time access to lock apps. Your usage stays on your phone, and Apple doesn't even let RepUnlock see which apps you pick.") {
            VStack(spacing: Theme.Space.s) {
                Button {
                    Task { await screenTime.requestAccess() }
                } label: {
                    Text("Turn on Screen Time access")
                }
                .buttonStyle(PrimaryButtonStyle())
                if let error = screenTime.lastError {
                    Text(error).font(Theme.captionFont).foregroundStyle(Theme.danger)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }
}
