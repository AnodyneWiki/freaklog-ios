import SwiftUI

// The toolbar buttons that end a sheet or screen. On iOS 26 they are the system's symbols (a checkmark to confirm,
// an xmark to cancel or close), which keep their title for VoiceOver; before, they show the title.

// Confirms what the screen is for, like saving or adding
struct DoneButton: View {
    var title: LocalizedStringKey = "Done"
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .confirm, action: action) {
                Label(title, systemImage: "checkmark")
            }
        } else {
            Button(title, action: action)
                .font(.headline)
        }
    }
}

// Leaves without keeping the changes
struct CancelButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .cancel, action: action) {
                Label("Cancel", systemImage: "xmark")
            }
        } else {
            Button("Cancel", action: action)
        }
    }
}

// Leaves a screen that only shows something or applies its changes right away
struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .close, action: action) {
                Label("Close", systemImage: "xmark")
            }
        } else {
            Button("Done", action: action)
        }
    }
}

extension ToolbarItemPlacement {
    // Where a close button goes: trailing, without the tint of a confirmation on iOS 26, where it's a symbol,
    // and in the place of Done before
    static var closeAction: ToolbarItemPlacement {
        if #available(iOS 26.0, *) { .topBarTrailing } else { .confirmationAction }
    }
}

#Preview {
    NavigationStack {
        Text("Content")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CancelButton {} }
                ToolbarItem(placement: .confirmationAction) { DoneButton {} }
            }
    }
}
