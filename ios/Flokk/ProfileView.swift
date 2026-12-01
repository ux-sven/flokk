import Supabase
import StoreKit
import SwiftUI

struct ProfileView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(PushManager.self) private var push
    @State private var name = ""
    /// Navnet slik det er lagret; feltet sammenlignes med dette for å vite om noe er endret.
    @State private var savedName = ""
    @FocusState private var editingName: Bool
    /// Speiler fokuset, så verktøylinjen bytter knapper med en gang feltet får fokus
    @State private var nameFocused = false
    @State private var saved = false
    @State private var error: String?
    @State private var busy = false
    @State private var confirmDelete = false
    @State private var deleteText = ""
    @State private var deleteError: String?
    @State private var plan: MyPlan?
    @State private var upgrading = false
    @State private var managing = false
    @State private var showingBlocked = false

    private var cleanName: String { name.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private var nameChanged: Bool { cleanName != savedName }
    private var isEditing: Bool { nameFocused || nameChanged }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        AvatarView(name: savedName.isEmpty ? "?" : savedName, size: 56)
                        VStack(alignment: .leading) {
                            Text(savedName.isEmpty ? "Uten navn" : savedName).font(.headline)
                            Text(auth.email ?? "").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    TextField("Visningsnavn", text: $name)
                        .textContentType(.name)
                        .focused($editingName)
                        .onChange(of: editingName) { _, focused in nameFocused = focused }
                        .submitLabel(.done)
                        .onSubmit { Task { await save() } }
                        .onChange(of: name) { if nameChanged { saved = false; error = nil } }
                } header: {
                    Text("Visningsnavn")
                } footer: {
                    if let error { Text(error).foregroundStyle(.red) }
                    else if saved { Label("Lagret", systemImage: "checkmark").foregroundStyle(.green) }
                    else { Text("Dette er navnet de andre i flokkene dine ser.") }
                }
                if let plan { PlanSection(plan: plan, upgrading: $upgrading, managing: $managing) }
                Section {
                    switch push.status {
                    case .authorized, .provisional, .ephemeral:
                        if push.registered {
                            Label("Varsler er på for denne telefonen", systemImage: "bell.badge.fill")
                        } else {
                            Label("Varsler er tillatt, men telefonen er ikke registrert ennå", systemImage: "bell.slash")
                        }
                    default:
                        PushPrompt()
                    }
                } header: {
                    Text("Varsler")
                } footer: {
                    if let e = push.lastError { Text(e) }
                }
                AppearanceSection()
                Section {
                    Link(destination: siteURL("/personvern")) {
                        Label("Personvernerklæring", systemImage: "hand.raised")
                    }
                }
                Section {
                    Button("Logg ut", role: .destructive) { Task { await auth.signOut() } }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await load() }
            .toolbar {
                if isEditing {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Avbryt") {
                            name = savedName
                            error = nil
                            editingName = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(busy ? "Lagrer …" : "Lagre") { Task { await save() } }
                            .disabled(busy || cleanName.isEmpty)
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button { showingBlocked = true } label: {
                                Label("Blokkerte brukere", systemImage: "hand.raised.slash")
                            }
                            Divider()
                            Button(role: .destructive) { confirmDelete = true } label: {
                                Label("Slett kontoen …", systemImage: "trash")
                            }
                        } label: {
                            Label("Flere valg", systemImage: "ellipsis")
                        }
                    }
                }
            }
            .alert("Slette kontoen?", isPresented: $confirmDelete) {
                TextField("SLETT", text: $deleteText).textInputAutocapitalization(.characters)
                Button("Slett for godt", role: .destructive) { Task { await deleteAccount() } }
                Button("Avbryt", role: .cancel) { deleteText = "" }
            } message: {
                Text("Profilen, medlemskapene, stemmene og meldingene dine slettes for godt. Er du eier av en flokk med andre medlemmer, må du overføre eierskapet først. Dette kan ikke angres. Skriv SLETT for å bekrefte.")
            }
            .alert("Kontoen ble ikke slettet", isPresented: Binding(
                get: { deleteError != nil },
                set: { if !$0 { deleteError = nil } }
            )) {
                Button("OK", role: .cancel) { deleteError = nil }
            } message: {
                Text(deleteError ?? "")
            }
            .navigationTitle("Min profil")
            .navigationDestination(isPresented: $showingBlocked) {
                Form { BlockedUsersSection() }
                    .navigationTitle("Blokkerte brukere")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .task(id: PlusStore.shared.version) { await load() }
            .sheet(isPresented: $upgrading) { PlusView() }
            .manageSubscriptionsSheet(isPresented: $managing)
        }
    }

    private func deleteAccount() async {
        defer { deleteText = "" }
        guard deleteText.trimmingCharacters(in: .whitespaces).uppercased() == "SLETT" else {
            deleteError = "Du må skrive SLETT for å slette kontoen."
            return
        }
        do {
            try await supabase.rpc("delete_account").execute()
            await auth.signOutAfterDeletion()
        } catch let e as PostgrestError where e.message.hasPrefix("Overfør eierskapet") {
            deleteError = e.message + "."
        } catch {
            deleteError = "Kunne ikke slette kontoen. Prøv igjen."
        }
    }

    private func load() async {
        guard let uid = auth.userId else { return }
        struct Row: Decodable { let displayName: String }
        if let r: Row = try? await supabase.from("profiles").select("display_name").eq("id", value: uid).single().decoded() {
            // Ikke overskriv det brukeren holder på å skrive
            if !isEditing { name = r.displayName }
            savedName = r.displayName
        }
        // nil hvis migrasjon 15 ikke er kjørt
        plan = try? await supabase.rpc("my_plan").decoded()
    }

    private func save() async {
        guard let uid = auth.userId else { return }
        let clean = cleanName
        guard !clean.isEmpty, clean.count <= 50 else {
            error = "Navnet må være 1–50 tegn."
            return
        }
        guard clean != savedName else {
            name = clean
            editingName = false
            return
        }
        busy = true
        defer { busy = false }
        do {
            try await supabase.from("profiles").update(["display_name": clean]).eq("id", value: uid).execute()
            savedName = clean
            name = clean
            error = nil
            editingName = false
            saved = true
        } catch {
            self.error = "Kunne ikke lagre navnet."
        }
    }
}
