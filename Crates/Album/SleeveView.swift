import SwiftUI

/// An album's cover that turns over to show its credits.
struct SleeveView: View {
    let album: CrateAlbum
    @State private var angle = 0.0
    @State private var notes: SleeveNotes?
    @State private var credits: Credits?
    @State private var isLoading = true
    @State private var couldNotReach = false
    @State private var attempt = 0
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TurningCard(angle: angle) {
            CoverView(album: album, size: .hero)
                .overlay(alignment: .bottomTrailing) {
                    Label("Credits", systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
                        .font(Theme.font(13, .caption))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Theme.paper, in: .rect(cornerRadius: 2))
                        .padding(10)
                }
        } back: {
            SleeveBack(notes: notes, credits: credits, isLoading: isLoading, couldNotReach: couldNotReach) { attempt += 1 }
        }
        .contentShape(.rect)
        .onTapGesture { turn() }
        .accessibilityElement(children: .contain)
        // The lookup can take a while, so it starts before anyone turns the cover. Just passing by doesn't count.
        .task(id: attempt) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await load() }
        }
        .accessibilityAction(named: angle == 0 ? "Show credits" : "Show cover") { turn() }
    }

    private func load() async {
        isLoading = true
        couldNotReach = false
        if notes == nil { notes = await model.source.sleeveNotes(of: album) }
        do { credits = try await CreditsStore.shared.credits(for: album) } catch {
            couldNotReach = !Task.isCancelled
        }
        if !Task.isCancelled { isLoading = false }
    }

    private func turn() {
        let target: Double = angle == 0 ? 180 : 0
        if reduceMotion { angle = target } else { withAnimation(.snappy(duration: 0.45)) { angle = target } }
    }
}

/// Swaps front for back at the halfway point of the turn.
private struct TurningCard<Front: View, Back: View>: View, Animatable {
    var angle: Double
    @ViewBuilder var front: Front
    @ViewBuilder var back: Back

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        ZStack {
            front.opacity(angle < 90 ? 1 : 0).accessibilityHidden(angle >= 90)
            if angle >= 90 {
                back.rotation3DEffect(.degrees(180), axis: (0, 1, 0))
            }
        }
        .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.4)
    }
}

private struct SleeveBack: View {
    let notes: SleeveNotes?
    let credits: Credits?
    let isLoading: Bool
    let couldNotReach: Bool
    let retry: () -> Void

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(sections, id: \.title) { section($0) }
                        if isLoading {
                            ProgressView("Looking up the credits").frame(maxWidth: .infinity).padding(.vertical, 20)
                        } else if couldNotReach {
                            Text("Couldn't load the full credits.").foregroundStyle(Theme.muted)
                            Button("Try again", action: retry).buttonStyle(.primaryLabel)
                        } else if credits == nil {
                            Text("Nobody has written down the full credits for this one yet.").foregroundStyle(Theme.muted)
                        }
                        facts
                    }
                    .font(Theme.font(15, .callout))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                }
            }
            .background(Theme.paper)
            .foregroundStyle(Theme.ink)
            .clipped()
    }

    /// MusicBrainz's sections, plus Apple's songwriters where MusicBrainz has none.
    private var sections: [Credits.Section] {
        var all = credits?.sections ?? []
        if !isLoading, let writers = notes?.writers, !writers.isEmpty, !all.contains(where: { $0.title == "Written by" }) {
            all.append(.init(title: "Written by", people: writers.map { .init(name: $0, roles: "", tracks: "") }))
        }
        return all
    }

    private func section(_ section: Credits.Section) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(section.title).font(Theme.font(13, .caption)).foregroundStyle(Theme.accent).accessibilityAddTraits(.isHeader)
            ForEach(Array(section.people.enumerated()), id: \.offset) { _, person in
                VStack(alignment: .leading, spacing: 0) {
                    Text(person.name)
                    let more = [person.roles, person.tracks].filter { !$0.isEmpty }.joined(separator: ", ")
                    if !more.isEmpty { Text(more).font(Theme.font(13, .caption)).foregroundStyle(Theme.muted) }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var facts: some View {
        let lines = [notes?.label, notes?.released.map { "Released \($0)" }, notes?.copyright,
                     credits == nil ? nil : "Credits from MusicBrainz"].compactMap { $0 }
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(lines, id: \.self) { Text($0) }
            }
            .font(Theme.font(13, .caption)).foregroundStyle(Theme.muted)
            .padding(.top, 6)
        }
    }
}
