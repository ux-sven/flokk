import Supabase
import SwiftUI

// Registrering og nytt passord i appen (App Store 4: innlogging og registrering skal skje i appen).
//
// Begge bruker koden fra e-posten ({{ .Token }} i malene «Confirm signup» og «Reset Password» i
// Supabase), så brukeren slipper å forlate appen. Lenken i e-posten virker fortsatt: Supabase
// bekrefter adressen før den sender brukeren til /konto/bekreftet på nett.

private let minPassword = 8

/// Felles skjemafelt i samme stil som innloggingen.
private struct FieldGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 12) { content }
            .textFieldStyle(.plain)
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }
}

private func emailField(_ text: Binding<String>) -> some View {
    TextField("E-post", text: text)
        .textContentType(.emailAddress)
        .keyboardType(.emailAddress)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
}

/// Lag en ny Flokk-konto.
struct RegisterView: View {
    /// Kalles med e-postadressen når kontoen er laget og må bekreftes.
    var onCreated: (String) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var error: String?
    @State private var busy = false
    @State private var sentTo: String?
    @State private var code = ""
    @State private var resent = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let sentTo {
                        confirmation(sentTo)
                    } else {
                        form
                    }
                }
                .padding(24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Opprett konto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sentTo == nil ? "Avbryt" : "Ferdig") { dismiss() }
                }
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Du trenger en konto for å lage eller bli med i en flokk.").foregroundStyle(.secondary)
            FieldGroup {
                TextField("Navn", text: $name).textContentType(.name)
                Divider()
                emailField($email)
                Divider()
                SecureField("Passord (minst \(minPassword) tegn)", text: $password)
                    .textContentType(.newPassword)
            }
            if let error {
                Text(error).font(.callout).foregroundStyle(.red)
            }
            Button {
                Task { await register() }
            } label: {
                Text(busy ? "Oppretter …" : "Opprett konto").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .prominentButton()
            .buttonBorderShape(.capsule)
            .disabled(busy || name.isEmpty || email.isEmpty || password.isEmpty)

            Text("Ved å opprette en konto godtar du [vilkårene](\(siteURL("/vilkar").absoluteString)), blant annet at støtende innhold og trakassering ikke er lov. Les om hva vi lagrer i [personvernerklæringen](\(siteURL("/personvern").absoluteString)).")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func confirmation(_ address: String) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Label("Bekreft e-postadressen din", systemImage: "envelope.badge")
                .font(.title3.weight(.semibold))
            Text("Vi har sendt en kode til \(address). Skriv den inn her for å fullføre registreringen.")
                .foregroundStyle(.secondary)
            FieldGroup {
                TextField("Kode fra e-posten", text: $code)
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
            }
            if let error {
                Text(error).font(.callout).foregroundStyle(.red)
            }
            Button {
                Task { await verify(address) }
            } label: {
                Text(busy ? "Bekrefter …" : "Bekreft og logg inn").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .prominentButton()
            .buttonBorderShape(.capsule)
            .disabled(busy || code.isEmpty)

            Button(resent ? "Ny kode er sendt" : "Send ny kode") { Task { await resend(address) } }
                .font(.callout)
                .disabled(busy || resent)

            Text("Finner du ikke e-posten? Sjekk søppelpost. Du kan også trykke på lenken i e-posten og deretter logge inn her.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func verify(_ address: String) async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await supabase.auth.verifyOTP(
                email: address,
                token: code.trimmingCharacters(in: .whitespacesAndNewlines),
                type: .signup
            )
            // Innlogget; appen bytter skjerm av seg selv
            dismiss()
        } catch {
            self.error = "Koden er feil eller utløpt. Prøv igjen, eller be om en ny kode."
        }
    }

    private func resend(_ address: String) async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await supabase.auth.resend(
                email: address,
                type: .signup,
                emailRedirectTo: siteURL("/auth/callback?next=/konto/bekreftet")
            )
            resent = true
        } catch {
            self.error = authMessage(error, fallback: "Kunne ikke sende ny kode. Prøv igjen om litt.")
        }
    }

    private func register() async {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedName.count >= 2 else { error = "Skriv inn navnet ditt."; return }
        guard address.contains("@") else { error = "Skriv inn e-postadressen din."; return }
        guard password.count >= minPassword else { error = "Passordet må ha minst \(minPassword) tegn."; return }

        busy = true
        error = nil
        defer { busy = false }
        do {
            let response = try await supabase.auth.signUp(
                email: address,
                password: password,
                data: ["display_name": .string(trimmedName)],
                redirectTo: siteURL("/auth/callback?next=/konto/bekreftet")
            )
            // Supabase skjuler at adressen finnes ved å returnere en bruker uten identiteter
            if response.user.identities?.isEmpty == true {
                error = "Det finnes allerede en konto med denne e-postadressen. Logg inn i stedet."
                return
            }
            // «Confirm email» av: brukeren er logget inn med en gang, og appen bytter skjerm
            if response.session != nil { dismiss(); return }
            onCreated(address)
            error = nil
            sentTo = address
        } catch {
            self.error = authMessage(error, fallback: "Kunne ikke opprette kontoen. Prøv igjen.")
        }
    }
}

/// Nytt passord med kode fra e-posten.
struct ResetPasswordView: View {
    var initialEmail = ""
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var code = ""
    @State private var password = ""
    @State private var codeSent = false
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if codeSent { step2 } else { step1 }
                    if let error {
                        Text(error).font(.callout).foregroundStyle(.red)
                    }
                }
                .padding(24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Glemt passord")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } }
            }
        }
        .onAppear { if email.isEmpty { email = initialEmail } }
    }

    private var step1: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Skriv inn e-postadressen din, så sender vi deg en kode du kan bruke til å lage nytt passord.")
                .foregroundStyle(.secondary)
            FieldGroup { emailField($email) }
            Button {
                Task { await sendCode() }
            } label: {
                Text(busy ? "Sender …" : "Send kode").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .prominentButton()
            .buttonBorderShape(.capsule)
            .disabled(busy || email.isEmpty)
        }
    }

    private var step2: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Har \(email) en konto hos oss, får du snart en e-post med en kode. Skriv inn koden og et nytt passord.")
                .foregroundStyle(.secondary)
            FieldGroup {
                TextField("Kode fra e-posten", text: $code)
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
                Divider()
                SecureField("Nytt passord (minst \(minPassword) tegn)", text: $password)
                    .textContentType(.newPassword)
            }
            Button {
                Task { await setPassword() }
            } label: {
                Text(busy ? "Lagrer …" : "Lagre og logg inn").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .prominentButton()
            .buttonBorderShape(.capsule)
            .disabled(busy || code.isEmpty || password.isEmpty)

            Button("Send ny kode") { Task { await sendCode() } }
                .font(.callout)
                .disabled(busy)
        }
    }

    private func sendCode() async {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains("@") else { error = "Skriv inn e-postadressen din."; return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await supabase.auth.resetPasswordForEmail(
                address,
                redirectTo: siteURL("/auth/callback?next=/konto/nytt-passord")
            )
            email = address
            codeSent = true
        } catch {
            self.error = authMessage(error, fallback: "Kunne ikke sende koden. Prøv igjen.")
        }
    }

    private func setPassword() async {
        guard password.count >= minPassword else { error = "Passordet må ha minst \(minPassword) tegn."; return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await supabase.auth.verifyOTP(
                email: email,
                token: code.trimmingCharacters(in: .whitespacesAndNewlines),
                type: .recovery
            )
        } catch {
            self.error = "Koden er feil eller utløpt. Be om en ny kode."
            return
        }
        do {
            _ = try await supabase.auth.update(user: UserAttributes(password: password))
            // Innlogget med det nye passordet; appen bytter skjerm av seg selv
            dismiss()
        } catch {
            self.error = authMessage(error, fallback: "Kunne ikke lagre passordet. Prøv igjen.")
        }
    }
}

/// Norsk feilmelding for vanlige feil fra Supabase Auth.
private func authMessage(_ error: Error, fallback: String) -> String {
    let text = String(describing: error).lowercased()
    if text.contains("rate limit") || text.contains("over_email_send_rate_limit") || text.contains("429") {
        return "For mange forsøk. Vent litt og prøv igjen."
    }
    if text.contains("already registered") || text.contains("user_already_exists") {
        return "Det finnes allerede en konto med denne e-postadressen. Logg inn i stedet."
    }
    if text.contains("weak") || text.contains("password should") {
        return "Passordet er for svakt. Velg et lengre passord."
    }
    if text.contains("same_password") || text.contains("different from the old") {
        return "Det nye passordet må være forskjellig fra det gamle."
    }
    if text.contains("invalid") && text.contains("email") {
        return "E-postadressen ser ikke riktig ut."
    }
    return fallback
}
