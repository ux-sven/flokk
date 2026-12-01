import SwiftUI
import UIKit

/// Lyst eller mørkt utseende, eller det samme som telefonen. Lagres på enheten.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "appearance"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Automatisk"
        case .light: "Lys"
        case .dark: "Mørk"
        }
    }

    private var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// Setter stilen på vinduene. Det følger også arkene, og «Automatisk» går tilbake til
    /// telefonens innstilling med en gang (det gjør ikke .preferredColorScheme(nil)).
    @MainActor
    func apply() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}

/// Valg av utseende på profilen.
struct AppearanceSection: View {
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

    var body: some View {
        Section {
            Picker("Utseende", selection: $appearance) {
                ForEach(AppAppearance.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } header: {
            Text("Utseende")
        } footer: {
            Text("Automatisk følger innstillingen på telefonen.")
        }
        .onChange(of: appearance) { _, value in value.apply() }
    }
}
