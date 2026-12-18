import SwiftUI

@main
struct SearchDemo: App {
    var body: some Scene {
        WindowGroup("Dripper") { SearchView() }
            .windowResizability(.contentSize)
    }
}

struct SearchView: View {
    @State private var store = SearchStore(fetch: SearchStore.menu)
    @State private var query = "latte"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Coffee menu", systemImage: "cup.and.saucer.fill")
                .font(.largeTitle.bold())
                .foregroundStyle(.brown)
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("Search drinks", text: $query)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                }
            }
            .font(.title3)
            .padding(12)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))

            if store.isSearching {
                ProgressView("Searching…")
            } else if store.failed {
                Text("Search failed. Try again.")
            } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Enter a drink name to search.")
            } else if store.results.isEmpty {
                Text("No matching drinks.")
            } else {
                ForEach(store.results, id: \.self) { drink in
                    Text(drink).font(.headline)
                }
            }
            Spacer(minLength: 0)
            Divider()
            Text("Type “c” and then “co” quickly. The slower “c” response is ignored.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(28)
        .frame(width: 420, height: 490)
        .onChange(of: query, initial: true) { store.search(query) }
        .onDisappear { store.stop() }
    }
}
