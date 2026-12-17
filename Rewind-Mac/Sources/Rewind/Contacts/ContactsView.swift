import SwiftUI
import Contacts

// Contacts directory UI. Left: searchable list backed by ContactsService's
// in-memory cache. Right: detail card with emails, phones, organization,
// and the linked-voice-profiles affordance (SpeakerContactLinkStore) so a
// diarized meeting speaker can be attached to a real person in one click.
struct ContactsView: View {
    @ObservedObject private var service = ContactsService.shared
    @ObservedObject private var linkStore = SpeakerContactLinkStore.shared
    @ObservedObject private var speakerStore = SpeakerProfileStore.shared

    @State private var searchText = ""
    @State private var selection: String?
    @State private var showingEditor = false
    @State private var editingContact: RewindContact?
    @State private var toast: String?

    var body: some View {
        RewindListDetailScaffold(listWidth: 320) {
            listPane
        } detail: {
            detailPane
        }
        .task { await service.requestAccessAndLoad() }
        .rewindSheet(isPresented: $showingEditor) {
            ContactEditorSheet(contact: editingContact) { message in
                showToast(message)
            }
        }
        .overlay(alignment: .top) {
            if let msg = toast {
                Text(msg)
                    .font(RewindType.caption)
                    .padding(.horizontal, RewindSpacing.m).padding(.vertical, RewindSpacing.s - 2)
                    .background(RewindTheme.accentPrimary.opacity(0.9))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .padding(.top, RewindSpacing.m)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private func showToast(_ message: String) {
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            withAnimation { toast = nil }
        }
    }

    // MARK: - List pane

    private var listPane: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.3)
            if !service.accessGranted {
                permissionState
            } else if filteredContacts.isEmpty {
                emptyState
            } else {
                List(selection: $selection) {
                    ForEach(filteredContacts) { contact in
                        contactRow(contact)
                            .tag(contact.id)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            RewindToolbar("Contacts") {
                Spacer()
                Text("\(service.contacts.count)")
                    .font(RewindType.caption.monospacedDigit())
                    .foregroundStyle(RewindTheme.textSecondary)
                    .padding(.horizontal, RewindSpacing.s).padding(.vertical, RewindSpacing.xs - 2)
                    .background(RewindTheme.accentPrimary.opacity(0.15))
                    .clipShape(Capsule())
                Button {
                    Task { await service.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(RewindType.caption)
                }
                .buttonStyle(.borderless)
                .help("Reload from the system address book")
                .disabled(!service.accessGranted || service.isLoading)
                Button {
                    editingContact = nil
                    showingEditor = true
                } label: {
                    Image(systemName: "plus")
                        .font(RewindType.caption)
                }
                .buttonStyle(.borderless)
                .help("New contact")
                .disabled(!service.accessGranted)
            }
            RewindSearchField(placeholder: "Search name, email, phone, org", text: $searchText)
                .padding(.horizontal, RewindSpacing.m)
                .padding(.bottom, RewindSpacing.s)
        }
    }

    private var filteredContacts: [RewindContact] {
        service.search(searchText, limit: 500)
    }

    private func contactRow(_ contact: RewindContact) -> some View {
        HStack(spacing: RewindSpacing.s) {
            avatar(contact, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(contact.fullName)
                    .font(RewindType.body)
                    .foregroundStyle(RewindTheme.textPrimary)
                    .lineLimit(1)
                if let subtitle = contact.listSubtitle {
                    Text(subtitle)
                        .font(RewindType.caption)
                        .foregroundStyle(RewindTheme.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if !linkStore.speakerProfileIds(for: contact.id).isEmpty {
                Image(systemName: "waveform")
                    .font(RewindType.caption)
                    .foregroundStyle(RewindTheme.accentCo)
                    .help("Has linked voice profiles")
            }
        }
        .padding(.vertical, RewindSpacing.xs - 2)
    }

    @ViewBuilder
    private var emptyState: some View {
        if service.isLoading {
            VStack(spacing: RewindSpacing.s) {
                Spacer()
                ProgressView()
                Text("Loading contacts")
                    .font(RewindType.caption)
                    .foregroundStyle(RewindTheme.textSecondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            RewindEmptyState(
                icon: "person.crop.rectangle.stack",
                line: searchText.isEmpty ? "No contacts found." : "No matches for '\(searchText)'.",
                voiceHint: searchText.isEmpty ? "Rewind, add a contact..." : nil,
                compact: true
            )
        }
    }

    @ViewBuilder
    private var permissionState: some View {
        if service.authorization == .notDetermined {
            RewindEmptyState(
                icon: "lock.shield",
                line: "Rewind needs permission to read your contacts.",
                ctaTitle: "Grant access",
                ctaAction: { Task { await service.requestAccessAndLoad() } },
                iconColor: RewindTheme.warnAmber
            )
        } else {
            RewindEmptyState(
                icon: "lock.shield",
                line: "Contacts access is denied. In System Settings, Privacy & Security, Contacts, turn on Rewind AI.",
                ctaTitle: "Open System Settings",
                ctaAction: {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts") {
                        NSWorkspace.shared.open(url)
                    }
                },
                iconColor: RewindTheme.warnAmber
            )
        }
    }

    // MARK: - Detail pane

    @ViewBuilder
    private var detailPane: some View {
        if let id = selection, let contact = service.contact(withIdentifier: id) {
            ScrollView {
                detailCard(contact)
                    .padding(RewindSpacing.l)
            }
        } else {
            RewindEmptyState(
                icon: "person.crop.circle",
                line: "Select a contact"
            )
        }
    }

    private func detailCard(_ contact: RewindContact) -> some View {
        VStack(alignment: .leading, spacing: RewindSpacing.l) {
            HStack(spacing: RewindSpacing.m) {
                avatar(contact, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(contact.fullName)
                        .font(RewindType.title)
                        .foregroundStyle(RewindTheme.textPrimary)
                    if let subtitle = contact.headerSubtitle {
                        Text(subtitle)
                            .font(RewindType.caption)
                            .foregroundStyle(RewindTheme.textSecondary)
                    }
                }
                Spacer()
                Button("Edit") {
                    editingContact = contact
                    showingEditor = true
                }
                .controlSize(.small)
            }

            if !contact.emails.isEmpty {
                fieldSection(title: "Email", values: contact.emails, icon: "envelope.fill")
            }
            if !contact.phones.isEmpty {
                fieldSection(title: "Phone", values: contact.phones, icon: "phone.fill")
            }

            Divider().opacity(0.3)
            voiceProfileSection(contact)
        }
        .padding(RewindSpacing.l)
        .background(
            RoundedRectangle(cornerRadius: RewindTheme.Radius.card, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: RewindTheme.Radius.card, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func fieldSection(title: String, values: [String], icon: String) -> some View {
        VStack(alignment: .leading, spacing: RewindSpacing.xs) {
            RewindSectionLabel(title)
            ForEach(values, id: \.self) { value in
                HStack(spacing: RewindSpacing.s - 2) {
                    Image(systemName: icon)
                        .font(RewindType.caption)
                        .foregroundStyle(RewindTheme.textSecondary)
                    Text(value)
                        .font(RewindType.body)
                        .foregroundStyle(RewindTheme.textPrimary)
                        .textSelection(.enabled)
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(value, forType: .string)
                        showToast("Copied")
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(RewindType.caption)
                    }
                    .buttonStyle(.borderless)
                    .help("Copy")
                }
            }
        }
    }

    // Linked voice profiles plus link suggestions. This is the bridge from
    // meeting diarization to the address book: enroll a speaker on the
    // Meetings tab, then attach that voice to a real contact here.
    private func voiceProfileSection(_ contact: RewindContact) -> some View {
        let linkedIds = linkStore.speakerProfileIds(for: contact.id)
        let linkedProfiles = linkedIds.compactMap { speakerStore.get(id: $0) }
        let suggestions = linkStore.suggestions(forContactNamed: contact.fullName)
        let unlinked = speakerStore.profiles.filter { !linkStore.isLinked(speakerProfileId: $0.id) }

        return VStack(alignment: .leading, spacing: RewindSpacing.s) {
            RewindSectionLabel("VOICE PROFILES")

            if linkedProfiles.isEmpty {
                Text("No voice profiles linked. Linking one lets meeting transcripts resolve this person's email and details automatically.")
                    .font(RewindType.caption)
                    .foregroundStyle(RewindTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(linkedProfiles) { profile in
                    HStack(spacing: RewindSpacing.s - 2) {
                        Image(systemName: "waveform")
                            .font(RewindType.caption)
                            .foregroundStyle(RewindTheme.accentCo)
                        Text(profile.name)
                            .font(RewindType.body)
                            .foregroundStyle(RewindTheme.textPrimary)
                        Text("\(profile.sampleCount) sample\(profile.sampleCount == 1 ? "" : "s")")
                            .font(RewindType.caption)
                            .foregroundStyle(RewindTheme.textTertiary)
                        Spacer()
                        Button {
                            _ = linkStore.unlink(speakerProfileId: profile.id)
                            showToast("Unlinked \(profile.name)")
                        } label: {
                            Image(systemName: "xmark.circle")
                                .font(RewindType.caption)
                                .foregroundStyle(RewindTheme.destructiveRose)
                        }
                        .buttonStyle(.borderless)
                        .help("Unlink this voice profile")
                    }
                }
            }

            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: RewindSpacing.xs) {
                    Text("Suggested matches")
                        .font(RewindType.caption)
                        .foregroundStyle(RewindTheme.textSecondary)
                    ForEach(suggestions) { s in
                        HStack(spacing: RewindSpacing.s - 2) {
                            Image(systemName: "sparkles")
                                .font(RewindType.caption)
                                .foregroundStyle(RewindTheme.warnAmber)
                            Text(s.speakerName)
                                .font(RewindType.caption)
                                .foregroundStyle(RewindTheme.textPrimary)
                            Spacer()
                            Button("Link") {
                                _ = linkStore.link(speakerProfileId: s.speakerProfileId, contactIdentifier: contact.id)
                                showToast("Linked \(s.speakerName)")
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            if !unlinked.isEmpty {
                Menu {
                    ForEach(unlinked) { profile in
                        Button(profile.name) {
                            _ = linkStore.link(speakerProfileId: profile.id, contactIdentifier: contact.id)
                            showToast("Linked \(profile.name)")
                        }
                    }
                } label: {
                    Label("Link a voice profile", systemImage: "link")
                        .font(RewindType.caption)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            } else if speakerStore.profiles.isEmpty {
                Text("No enrolled speakers yet. Record a meeting, then enroll a speaker from its transcript.")
                    .font(RewindType.caption)
                    .foregroundStyle(RewindTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Avatar

    private func avatar(_ contact: RewindContact, size: CGFloat) -> some View {
        Group {
            if let data = contact.thumbnail, let nsImage = NSImage(data: data) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Circle().fill(RewindTheme.iridescent)
                    Text(contact.initials)
                        .font(.system(size: size * 0.38, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

// Create / edit sheet. Tight inputs per the app's scale: small controls, compact
// paddings, no chunky chrome. Editing applies name and organization in
// place and appends a new email or phone if one is typed.
// Internal, not private: PaneFitSweepTests hosts it.
struct ContactEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let contact: RewindContact?
    let onDone: (String) -> Void

    @State private var givenName = ""
    @State private var familyName = ""
    @State private var organization = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var saving = false
    @State private var errorMessage: String?

    private var isEditing: Bool { contact != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: RewindSpacing.m) {
            Text(isEditing ? "Edit Contact" : "New Contact")
                .font(RewindType.title)
                .foregroundStyle(RewindTheme.textPrimary)

            HStack(spacing: RewindSpacing.s) {
                TextField("First name", text: $givenName)
                TextField("Last name", text: $familyName)
            }
            TextField("Organization", text: $organization)
            TextField(isEditing ? "Add email" : "Email", text: $email)
            TextField(isEditing ? "Add phone" : "Phone", text: $phone)

            if let errorMessage {
                Text(errorMessage)
                    .font(RewindType.caption)
                    .foregroundStyle(RewindTheme.destructiveRose)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                Button(isEditing ? "Save" : "Create") { save() }
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                    .disabled(saving || givenName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .controlSize(.small)
        .padding(RewindSpacing.l)
        // Same shape as the other sheets: the shipped width becomes the ideal
        // and RewindLayout.sheetMax caps it, so a wider ask can never outgrow the
        // 840pt window floor and clip off both edges. The floor stays 340
        // rather than RewindLayout.sheetMin because this sheet ships narrower
        // than that token, and widening a panel that reads fine today is a
        // design call, not a layout fix.
        .frame(minWidth: 340, idealWidth: 340, maxWidth: RewindLayout.sheetMax)
        .onAppear {
            if let contact {
                givenName = contact.givenName
                familyName = contact.familyName
                organization = contact.organization
            }
        }
    }

    private func save() {
        saving = true
        errorMessage = nil
        let given = givenName.trimmingCharacters(in: .whitespaces)
        let family = familyName.trimmingCharacters(in: .whitespaces)
        let org = organization.trimmingCharacters(in: .whitespaces)
        let mail = email.trimmingCharacters(in: .whitespaces)
        let tel = phone.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                if let contact {
                    _ = try await ContactsService.shared.updateContact(
                        identifier: contact.id,
                        givenName: given,
                        familyName: family,
                        organization: org,
                        addEmail: mail.isEmpty ? nil : mail,
                        addPhone: tel.isEmpty ? nil : tel
                    )
                    onDone("Saved \(given)")
                } else {
                    let created = try await ContactsService.shared.createContact(
                        givenName: given,
                        familyName: family,
                        email: mail.isEmpty ? nil : mail,
                        phone: tel.isEmpty ? nil : tel,
                        organization: org.isEmpty ? nil : org
                    )
                    onDone("Created \(created.fullName)")
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                saving = false
            }
        }
    }
}
