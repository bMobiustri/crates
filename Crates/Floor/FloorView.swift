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
                NavigationLink(value: Route.heard) {
                    Text("How Crates knows what you've heard")
                        .font(Theme.font(15, .footnote)).foregroundStyle(Theme.muted).underline()
                        .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20).padding(.top, 10)
            }
            .padding(.bottom, 24)
        }
        .background(Theme.wall)
        .foregroundStyle(Theme.ink)
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    private func bin(_ crate: Crate) -> some View {
        NavigationLink(value: Route.crate(crate)) {
            BinView(name: crate.name, detail: crate.detail, albums: model.fronts.preview(crate.id, crate.albums))
                .frame(width: 286)
        }
        .buttonStyle(.plain)
    }

    private func recipeBin(_ store: CrateStore) -> some View {
        NavigationLink(value: Route.recipe(store.recipe.id)) {
            BinView(name: store.recipe.name, detail: store.recipe.detail, albums: model.fronts.preview(store.crateID, store.albums))
                .frame(width: 286)
        }
        .buttonStyle(.plain)
    }

    private func aisleRow(_ aisle: Aisle) -> some View {
        let stores = model.shelf.stores(in: aisle)
        // The same cover as the first bin inside.
        let first = floor.crates(in: aisle).first.flatMap { model.fronts.preview($0.id, $0.albums).first }
            ?? stores.first { !$0.albums.isEmpty }.flatMap { model.fronts.preview($0.crateID, $0.albums).first }
        let count = floor.crates(in: aisle).count + stores.count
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

    private struct Shelf: Identifiable { let id: String; var crates: [Crate] = []; var stores: [CrateStore] = [] }

    /// One shelf per heading: Apple's lists in the order they were stocked, then the handwritten crates.
    private var shelves: [Shelf] {
        var shelves: [Shelf] = []
        func place(_ heading: String, _ add: (inout Shelf) -> Void) {
            if let i = shelves.firstIndex(where: { $0.id == heading }) {
                add(&shelves[i])
            } else {
                shelves.append(Shelf(id: heading))
                add(&shelves[shelves.count - 1])
            }
        }
        for crate in model.floor.crates(in: aisle) { place(crate.section ?? "") { $0.crates.append(crate) } }
        for store in model.shelf.stores(in: aisle) {
            place((aisle == .genre ? store.recipe.genre : store.recipe.section) ?? "") { $0.stores.append(store) }
        }
        // Where both exist, the handwritten crate wins.
        return shelves.map { shelf in
            let names = Set(shelf.stores.map { AlbumMatcher.normalize($0.recipe.name) })
            return Shelf(id: shelf.id, crates: shelf.crates.filter { !names.contains(AlbumMatcher.normalize($0.name)) }, stores: shelf.stores)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(aisle.name).font(Theme.font(32, .largeTitle))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 10)
                ForEach(shelves) { shelf in
                    if !shelf.id.isEmpty { heading(shelf.id) }
                    grid {
                        ForEach(shelf.crates) { link(.crate($0), $0.name, $0.detail, model.fronts.preview($0.id, $0.albums)) }
                        ForEach(shelf.stores, id: \.recipe.id) { store in
                            link(.recipe(store.recipe.id), store.recipe.name, store.recipe.detail,
                                 model.fronts.preview(store.crateID, store.albums))
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.wall)
        .foregroundStyle(Theme.ink)
        .navigationBarTitleDisplayMode(.inline)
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
