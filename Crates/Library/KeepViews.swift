import SwiftUI

/// The two things you can do with an album or song, for menus.
struct KeepButtons: View {
    let item: Keepsake
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Save to Library", systemImage: "plus") { Task { await model.keeper.save(item) } }
        Button("Add to Playlist", systemImage: "text.badge.plus") { model.keeper.choosing = item }
    }
}

/// The three dots beside a song.
struct SongMenu: View {
    let track: AlbumTrack
    let album: CrateAlbum

    var body: some View {
        Menu {
            KeepButtons(item: .song(track, on: album))
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .frame(width: 44, height: 46)
                .contentShape(.rect)
        }
        .accessibilityLabel("More for \(track.title)")
    }
}

extension View {
    /// Shows the playlist chooser and what was saved, on whichever screen is in front.
    func keeping(_ keeper: Keeper, isOn: Bool) -> some View {
        overlay(alignment: .bottom) {
            ZStack {
                if isOn, let notice = keeper.notice {
                    Text(notice)
                        .font(Theme.font(16, .callout))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .background(Theme.paper, in: .rect(cornerRadius: 3))
                        .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
                        .padding(20)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: keeper.notice)
            .allowsHitTesting(false)
        }
        .onChange(of: keeper.notice) { _, notice in
            if isOn, let notice { AccessibilityNotification.Announcement(notice).post() }
        }
        .sheet(item: Binding(get: { isOn ? keeper.choosing : nil }, set: { if isOn { keeper.choosing = $0 } })) {
            PlaylistChooser(item: $0, keeper: keeper)
        }
    }
}

/// Your playlists, to add an album or song to one.
struct PlaylistChooser: View {
    let item: Keepsake
    let keeper: Keeper
    @Environment(\.dismiss) private var dismiss
    @State private var playlists: [PlaylistName]?
    @State private var problem: String?
    @State private var isNaming = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("Add to a playlist").font(Theme.font(28, .title)).accessibilityAddTraits(.isHeader)
                    Text(item.title).font(Theme.font(17, .body)).foregroundStyle(Theme.muted).lineLimit(2)
                        .padding(.top, 2).padding(.bottom, 16)
                    if let problem {
                        Text(problem).foregroundStyle(Theme.accent).padding(.bottom, 14)
                    }
                    row("New playlist", "plus") {
                        newName = ""
                        isNaming = true
                    }
                    if let playlists {
                        ForEach(playlists) { playlist in
                            row(playlist.name, "music.note.list") { add { await keeper.add(item, to: playlist) } }
                        }
                    } else if problem == nil {
                        ProgressView("Getting your playlists").frame(maxWidth: .infinity).padding(24)
                    }
                }
                .font(Theme.font(17, .body))
                .padding(.horizontal, 20).padding(.bottom, 20)
            }
            .disabled(keeper.isBusy)
            .overlay { if keeper.isBusy { ProgressView().controlSize(.large) } }
            .background(Theme.wall)
            .foregroundStyle(Theme.ink)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .tint(Theme.ink)
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.wall)
        .alert("New playlist", isPresented: $isNaming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { add { await keeper.add(item, toNewPlaylist: name) } }
            }
        }
        .task {
            do { playlists = try await keeper.playlists() } catch {
                if !Task.isCancelled { problem = "Couldn't get your playlists. \(error.localizedDescription)" }
            }
        }
    }

    private func add(_ work: @escaping () async -> String?) {
        problem = nil
        Task { problem = await work() }
    }

    private func row(_ name: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: 26).accessibilityHidden(true)
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 50)
            .contentShape(.rect)
            .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        }
        .buttonStyle(.plain)
    }
}
