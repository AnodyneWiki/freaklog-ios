import SwiftUI

struct EditCustomSubstanceView: View {
  @ObservedObject var customSubstance: CustomSubstance
  @Environment(\.dismiss) private var dismiss
  @State private var isShowingSaveError = false
  @State private var isShowingConfirmation = false
  @State private var units = ""
  @State private var name = ""
  @State private var description = ""

  init(customSubstance: CustomSubstance) {
    self.customSubstance = customSubstance
    _name = State(initialValue: customSubstance.nameUnwrapped)
    _units = State(initialValue: customSubstance.unitsUnwrapped)
    _description = State(initialValue: customSubstance.explanationUnwrapped)
  }

  private var hasChanges: Bool {
    name != customSubstance.nameUnwrapped || units != customSubstance.unitsUnwrapped
      || description != customSubstance.explanationUnwrapped
  }

  private var trimmedName: String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // Renaming onto another substance's name would merge their ingestions and data
  private var isNameTaken: Bool {
    guard trimmedName != customSubstance.nameUnwrapped else { return false }
    return SubstanceRepo.shared.getSubstance(name: trimmedName) != nil
      || PersistenceController.shared.getCustomSubstance(name: trimmedName) != nil
  }

  var body: some View {
    List {
      Section {
        TextField("Name", text: $name)
      } header: {
        Text("Name")
      } footer: {
        if isNameTaken {
          Text("Another substance is already called \(trimmedName). The name is kept as \(customSubstance.nameUnwrapped).")
            .foregroundColor(.red)
        } else {
          Text("Renaming also renames your ingestions, units and data of this substance.")
        }
      }
      Section("Description") {
        TextField("Description", text: $description)
      }
      Section("Units") {
        TextField("Units", text: $units)
      }
      Section {
        NavigationLink("Categories") {
          EditCategoriesScreen(substanceName: customSubstance.nameUnwrapped)
        }
      }
      Section {
        CustomRoaRouteList(substanceName: customSubstance.nameUnwrapped, customSubstance: customSubstance)
      } header: {
        Text("Routes (Dose & Duration)")
      } footer: {
        Text("Add dose ranges and timing data per administration route.")
      }
    }
    .scrollDismissesKeyboard(.interactively)
    .confirmationDialog(
      "Are you sure you want to delete this substance?",
      isPresented: $isShowingConfirmation
    ) {
      Button("Delete Substance", role: .destructive) {
        dismiss()
        let name = customSubstance.nameUnwrapped
        PersistenceController.shared.viewContext.delete(customSubstance)
        // Its display name and categories go too, unless they belong to a PsychonautWiki substance of that name
        if SubstanceRepo.shared.getSubstance(name: name) == nil {
          PersistenceController.shared.setSubstanceOverride(for: name, displayName: nil, categories: nil)
        }
        PersistenceController.shared.saveViewContext()
      }
      Button("Cancel", role: .cancel) {}
    }
    .interactiveDismissDisabled(hasChanges)
    .navigationBarBackButtonHidden(hasChanges)
    .alert("Couldn't save substance changes", isPresented: $isShowingSaveError) {
      Button("OK", role: .cancel) {}
    }
    .toolbar {
      if hasChanges {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { save() }
            .disabled(units.isEmpty)
        }
      }
      ToolbarItem {
        Button {
          isShowingConfirmation.toggle()
        } label: {
          Label("Delete", systemImage: "trash")
        }
        .foregroundColor(.red)
      }
    }
    .navigationTitle(customSubstance.nameUnwrapped)
  }

  private func save() {
    let oldName = customSubstance.nameUnwrapped
    let newName = trimmedName.isEmpty || isNameTaken ? oldName : trimmedName
    do {
      let context = try PersistenceController.shared.journalEditContext()
      let updated = try PersistenceController.journalObject(customSubstance, in: context)
      updated.name = newName
      updated.units = units
      updated.explanation = description
      if newName != oldName {
        try PersistenceController.renameSubstance(from: oldName, to: newName, in: context)
      }
      try context.save()
      dismiss()
    } catch {
      isShowingSaveError = true
    }
  }
}
