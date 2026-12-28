import SwiftUI

/// Home: a few crates up front, then the aisles.
struct FloorView: View {
    @Environment(AppModel.self) private var model
    private var floor: FloorStore { model.floor }

    var body: some View {
        let today = model.shelf.today()
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("The Floor").font(Theme.font(38, .largeTitle))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 10)

                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        // Apple's lists and the handwritten crates take turns.
                        ForEach(0..<max(floor.featured.count, today.count), id: \.self) { i in
                            if i < floor.featured.count { bin(floor.featured[i]) }
                            if i < today.count { recipeBin(today[i]) }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, 6)
                }
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
                .scrollClipDisabled() // Otherwise the bins' shadows end in a hard line.

                if floor.couldNotStock {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Couldn't reach Apple Music to fill the aisles.").foregroundStyle(Theme.muted)
                        Button("Try again") { Task { await floor.restockIfNeeded() } }.buttonStyle(.primaryLabel)
                    }
                    .font(Theme.font(16, .body)).padding(20)
                }

                Text("The Aisles").font(Theme.font(24, .title2))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 6)
                ForEach(Aisle.allCases) { aisleRow($0) }
            }
            .padding(.bottom, 24)
        }
        .background(Theme.wall)
        .foregroundStyle(Theme.ink)
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    private func bin(_ crate: Crate) -> some View {
        NavigationLink(value: Route.crate(crate)) {
            BinView(name: crate.fullName, detail: crate.fullDetail, albums: crate.albums)
                .frame(width: 286)
        }
        .buttonStyle(.plain)
    }

    private func recipeBin(_ store: CrateStore) -> some View {
        NavigationLink(value: Route.recipe(store.recipe.id)) {
            BinView(name: store.recipe.name, detail: store.recipe.detail, albums: store.albums)
                .frame(width: 286)
        }
        .buttonStyle(.plain)
    }

    private func aisleRow(_ aisle: Aisle) -> some View {
        let shelf = model.shelf.stores
        let first = aisle == .themes ? shelf.lazy.compactMap(\.albums.first).first : floor.crates(in: aisle).first?.albums.first
        let count = aisle == .themes ? shelf.count : floor.crates(in: aisle).count
        return NavigationLink(value: Route.aisle(aisle)) {
            HStack(spacing: 14) {
                Group {
                    if let first { CoverView(album: first, size: .thumb) } else { Theme.line }
                }
                .frame(width: 48, height: 48)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(aisle.name).font(Theme.font(19, .headline))
                    Text(count == 0 ? (floor.isStocking ? "Filling" : "Nothing here yet") : count == 1 ? "1 crate" : "\(count) crates")
                        .font(Theme.font(14, .footnote)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 8)
            .contentShape(.rect)
            .overlay(alignment: .top) { Theme.line.frame(height: 1) }
            .padding(.horizontal, 20)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .disabled(count == 0)
    }
}

/// Every crate of one kind.
struct AisleView: View {
    let aisle: Aisle
    @Environment(AppModel.self) private var model

    private struct Group: Identifiable { let id: String; var crates: [Crate] }

    /// Sections in the order they were stocked.
    private var groups: [Group] {
        var groups: [Group] = []
        for crate in model.floor.crates(in: aisle) {
            if groups.last?.id == crate.section ?? "" {
                groups[groups.count - 1].crates.append(crate)
            } else {
                groups.append(Group(id: crate.section ?? "", crates: [crate]))
            }
        }
        return groups
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(aisle.name).font(Theme.font(32, .largeTitle))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 10)
                if aisle == .themes {
                    ForEach(shelves) { shelf in
                        heading(shelf.id)
                        grid {
                            ForEach(shelf.stores, id: \.recipe.id) { store in
                                link(.recipe(store.recipe.id), store.recipe.name, store.recipe.detail, store.albums)
                            }
                        }
                    }
                }
                ForEach(groups) { group in
                    if !group.id.isEmpty { heading(group.id) }
                    grid { ForEach(group.crates) { link(.crate($0), $0.name, $0.detail, $0.albums) } }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.wall)
        .foregroundStyle(Theme.ink)
        .navigationBarTitleDisplayMode(.inline)
    }

    private struct Shelf: Identifiable { let id: String; var stores: [CrateStore] }

    private var shelves: [Shelf] {
        var shelves: [Shelf] = []
        for store in model.shelf.stores {
            if let i = shelves.firstIndex(where: { $0.id == store.recipe.section }) {
                shelves[i].stores.append(store)
            } else {
                shelves.append(Shelf(id: store.recipe.section, stores: [store]))
            }
        }
        return shelves
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(Theme.font(22, .title2)).accessibilityAddTraits(.isHeader)
            .padding(.top, 18).padding(.bottom, 4)
    }

    private func grid(@ViewBuilder _ content: () -> some View) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), alignment: .top)],
                  spacing: 18, content: content)
    }

    private func link(_ route: Route, _ name: String, _ detail: String, _ albums: [CrateAlbum]) -> some View {
        NavigationLink(value: route) { BinView(name: name, detail: detail, albums: albums, isSmall: true) }
            .buttonStyle(.plain)
    }
}
