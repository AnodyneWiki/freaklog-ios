import CoreData
import SwiftUI

// MARK: - FormulationsScreen

struct FormulationsScreen: View {

  var body: some View {
    List {
      if filteredFormulations.isEmpty {
        Text(formulations.isEmpty ? "No formulations" : "No Results")
          .foregroundColor(.secondary)
      }
      ForEach(filteredFormulations) { formulation in
        Button {
          sheetToShow = .edit(formulation)
        } label: {
          FormulationRow(formulation: formulation).foregroundColor(.primary)
        }
        // Swiping and then tapping delete already takes two steps, so it deletes without asking
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
          Button {
            delete(formulation)
          } label: {
            Label("Delete", systemImage: "trash")
          }
          .tint(.red)
        }
      }
    }
    .listStyle(.plain)
    .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          sheetToShow = .add
        } label: {
          Label("Add Formulation", systemImage: "plus").labelStyle(.iconOnly)
        }
      }
    }
    .sheet(item: $sheetToShow) { sheet in
      switch sheet {
      case .add:
        EditFormulationScreen(formulation: nil)
      case .edit(let formulation):
        EditFormulationScreen(formulation: formulation)
      }
    }
    .navigationTitle("Formulations")
    .alert("Couldn’t Delete Formulation", isPresented: $showsDeletionError) {
      Button("OK", role: .cancel) {}
    } message: {
      Text("The formulation is still saved. Try again.")
    }
  }

  private enum SheetOption: Identifiable {
    case add
    case edit(Formulation)

    var id: AnyHashable {
      switch self {
      case .add: "add"
      case .edit(let formulation): formulation.objectID
      }
    }
  }

  @FetchRequest(fetchRequest: PersistenceController.formulationsRequest())
  private var formulations: FetchedResults<Formulation>

  @State private var searchText = ""
  @State private var sheetToShow: SheetOption?
  @State private var showsDeletionError = false

  private var filteredFormulations: [Formulation] {
    formulations.filter { $0.matches(searchText: searchText) }
  }

  private func delete(_ formulation: Formulation) {
    do {
      let context = try PersistenceController.shared.journalEditContext()
      context.delete(try PersistenceController.journalObject(formulation, in: context))
      try PersistenceController.saveJournalChanges(in: context)
    } catch {
      showsDeletionError = true
    }
  }
}

// MARK: - FormulationRow

struct FormulationRow: View {
  @ObservedObject var formulation: Formulation

  var body: some View {
    VStack(alignment: .leading) {
      Text(formulation.nameUnwrapped).font(.headline)
      Text(formulation.componentsDescription)
        .font(.subheadline)
        .foregroundColor(.secondary)
      if !formulation.noteUnwrapped.isEmpty {
        Text(formulation.noteUnwrapped)
      }
    }
  }
}

#Preview {
  NavigationStack {
    FormulationsScreen()
  }
  .environment(\.managedObjectContext, PersistenceController.preview.viewContext)
}
