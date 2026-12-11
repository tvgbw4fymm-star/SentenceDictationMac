import SwiftUI
import DictationCore

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var managementAction: FileManagementAction?

    private var projects: [AudioProject] { model.projects }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if projects.isEmpty {
                    emptyState
                } else {
                    records
                }
            }
            .frame(maxWidth: 920)
            .padding(.horizontal, 34)
            .padding(.top, 14)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity)
        }
        .sheet(item: $managementAction) { action in
            switch action {
            case .rename(let project):
                RenameProjectSheet(project: project) { newTitle in
                    model.renameProject(id: project.id, to: newTitle)
                }
            case .delete(let project):
                DeleteProjectSheet(
                    project: project,
                    message: deleteMessage(for: project),
                    onDelete: {
                        model.deleteProject(id: project.id)
                    }
                )
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 7) {
                Text("Historial")
                    .font(ZFont.pageTitle)
                    .foregroundStyle(ZColor.textPrimary)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 8) {
                TonePill(
                    text: projects.count == 1 ? "1 audio" : "\(projects.count) audios",
                    icon: "waveform",
                    tone: projects.isEmpty ? .neutral : .accent
                )
            }
            .padding(.top, 5)
        }
        .frame(minHeight: 38, alignment: .top)
    }

    private var records: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Todos los audios")
                .font(ZFont.cardTitle)
                .foregroundStyle(ZColor.textPrimary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(projects.enumerated()), id: \.element.id) { index, project in
                    HistoryProjectRow(
                        project: project,
                        liveStage: model.liveStage(for: project.id),
                        isSelected: model.selectedProjectID == project.id,
                        action: {
                            model.selectProject(project.id)
                        },
                        onRename: {
                            managementAction = .rename(project)
                        },
                        onDelete: {
                            managementAction = .delete(project)
                        }
                    )
                    if index < projects.count - 1 {
                        Rectangle()
                            .fill(ZColor.subtleBorder)
                            .frame(height: 1)
                            .padding(.leading, 70)
                            .padding(.trailing, 14)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: ZRadius.panel, style: .continuous))
            .glassCard(radius: ZRadius.panel, padding: 0)
        }
    }

    private func deleteMessage(for project: AudioProject) -> String {
        var parts: [String] = []
        switch project.origin {
        case .importedAudio:
            parts.append("Se eliminará la copia de audio, la caché de transcripción, la frase actual, los borradores y los envíos de esta app. El archivo original importado no se eliminará.")
        case .legacyReadOnly:
            parts.append("Solo se eliminarán el historial de dictado y el progreso de la app. La carpeta de material de solo lectura y sus archivos no se modificarán.")
        }
        if project.id == model.selectedProjectID {
            if projects.count > 1 {
                parts.append("Después de eliminar, se abrirá el audio más reciente.")
            } else {
                parts.append("Es el último audio; al eliminarlo volverás a la página de dictado vacía.")
            }
        }
        parts.append("Esta acción no se puede deshacer.")
        return parts.joined(separator: "\n\n")
    }

    private var emptyState: some View {
        EmptyStateCard(
            title: "Aún no hay historial",
            importAudio: { model.promptForAudioImport() },
            importResults: { model.promptForExistingResultsImport() }
        )
    }
}

private enum FileManagementAction: Identifiable {
    case rename(AudioProject)
    case delete(AudioProject)

    var id: String {
        switch self {
        case .rename(let project): "rename-\(project.id.uuidString)"
        case .delete(let project): "delete-\(project.id.uuidString)"
        }
    }
}

private struct HistoryProjectRow: View {
    let project: AudioProject
    let liveStage: PipelineStageUpdate?
    let isSelected: Bool
    let action: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var submittedCount: Int { project.submittedCount }
    private var totalCount: Int { project.sentences.count }
    private var draftCount: Int {
        project.sentences.reduce(into: 0) { count, sentence in
            if !sentence.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                count += 1
            }
        }
    }
    private var isComplete: Bool {
        totalCount > 0 && submittedCount == totalCount
    }

    private var phasePill: (text: String, icon: String, tone: TonePill.Tone)? {
        switch project.phase {
        case .processing:
            return ("Procesando", "ellipsis", .warning)
        case .failed:
            return ("Reintentar", "exclamationmark", .error)
        case .cancelled:
            return ("Cancelado", "pause", .warning)
        case .ready:
            return isComplete ? ("Completado", "checkmark", .success) : nil
        }
    }

    private var statusLine: String {
        switch project.phase {
        case .ready:
            var text = "\(submittedCount) / \(totalCount) frases completadas · frase actual \(min(project.currentSentenceIndex + 1, max(1, totalCount)))"
            if draftCount > 0 {
                text += " · \(draftCount) borradores"
            }
            return text
        case .processing:
            return "Procesando el audio en local…"
        case .failed:
            return "Proceso local incompleto; ábrelo para reintentar"
        case .cancelled:
            return "Proceso cancelado; ábrelo para reintentar"
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            Button(action: action) {
                HStack(spacing: 14) {
                    IllustrationIcon(name: .music, fallbackSize: 16)
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Text(project.title)
                                .font(ZFont.ui(15, weight: .semibold))
                                .foregroundStyle(ZColor.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if isSelected {
                                TonePill(text: "Actual", icon: "waveform", tone: .accent)
                            }
                            if let phasePill {
                                TonePill(text: phasePill.text, icon: phasePill.icon, tone: phasePill.tone)
                            }
                            Spacer(minLength: 8)
                            if project.phase == .ready {
                                Text("\(Int((project.progress * 100).rounded()))%")
                                    .font(ZFont.ui(12, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(isComplete ? ZColor.success : ZColor.textTertiary)
                            }
                        }

                        if project.phase == .ready {
                            HStack(spacing: 9) {
                                ThinProgressBar(value: project.progress, height: 4)
                                    .frame(maxWidth: 260)
                                Text(statusLine)
                                    .font(ZFont.ui(10, weight: .regular))
                                    .foregroundStyle(ZColor.textTertiary)
                                    .lineLimit(1)
                            }
                        } else {
                            HStack(spacing: 7) {
                                if project.phase == .processing {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(ZColor.warning)
                                } else {
                                    Image(systemName: "exclamationmark.circle")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(ZColor.warning)
                                }
                                Text(statusLine)
                                    .font(ZFont.ui(10, weight: .regular))
                                    .foregroundStyle(project.phase == .processing ? ZColor.warning : ZColor.textTertiary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ZColor.textTertiary.opacity(0.8))
                }
                .padding(.vertical, 12)
                .padding(.leading, 12)
                .padding(.trailing, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)

            Menu {
                Button {
                    onRename()
                } label: {
                    Label("Renombrar…", systemImage: "pencil")
                }
                Divider()
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label(project.phase == .processing ? "Eliminar… (cancela el proceso)" : "Eliminar…", systemImage: "trash")
                }
                .disabled(project.phase == .processing)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ZColor.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(ZColor.textPrimary.opacity(hovering ? 0.09 : 0.055), in: Circle())
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.trailing, 7)
            .help("Renombrar o eliminar audio")
            .accessibilityLabel("Gestionar \(project.title)")
        }
        .background {
            Rectangle()
                .fill(isSelected ? ZColor.selectionWash : (hovering ? ZColor.hoverWash : Color.clear))
        }
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
        .contextMenu {
            Button("Renombrar…", systemImage: "pencil", action: onRename)
            Button("Eliminar…", systemImage: "trash", role: .destructive, action: onDelete)
                .disabled(project.phase == .processing)
        }
    }

    private var accessibilityLabel: String {
        var label = "\(project.title), \(statusLine)"
        if project.phase == .ready {
            label += ", progreso \(Int((project.progress * 100).rounded()))%"
        }
        return label
    }
}

private struct RenameProjectSheet: View {
    let project: AudioProject
    let onSave: (String) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @FocusState private var nameFieldFocused: Bool

    init(project: AudioProject, onSave: @escaping (String) -> Bool) {
        self.project = project
        self.onSave = onSave
        _name = State(initialValue: project.title)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isValid: Bool {
        !trimmedName.isEmpty && trimmedName.count <= 120
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(ZColor.accentSoft)
                    Image(systemName: "pencil")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ZColor.accent)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Renombrar audio")
                        .font(ZFont.sectionTitle)
                        .foregroundStyle(ZColor.textPrimary)
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 7) {
                Text("Nombre visible")
                    .font(ZFont.eyebrow)
                    .foregroundStyle(ZColor.textTertiary)
                    .textCase(.uppercase)
                    .tracking(0.7)

                TextField("Nombre del audio", text: $name)
                    .textFieldStyle(.plain)
                    .font(ZFont.ui(15, weight: .medium))
                    .foregroundStyle(ZColor.textPrimary)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(
                        ZColor.fieldWash,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                nameFieldFocused ? ZColor.accent.opacity(0.55) : ZColor.subtleBorder,
                                lineWidth: nameFieldFocused ? 1.5 : 1
                            )
                    }
                    .focused($nameFieldFocused)
                    .onSubmit(save)

                HStack(spacing: 8) {
                    Spacer()
                    Text("\(trimmedName.count)/120")
                        .monospacedDigit()
                        .foregroundStyle(isValid ? ZColor.textTertiary : ZColor.error)
                        .font(ZFont.ui(10, weight: .regular))
                }
            }

            Divider().overlay(ZColor.subtleBorder)

            HStack(spacing: 9) {
                Spacer()
                Button("Cancelar") {
                    dismiss()
                }
                .buttonStyle(AppQuietButtonStyle())
                .keyboardShortcut(.cancelAction)

                Button("Renombrar") {
                    save()
                }
                .buttonStyle(AppPrimaryButtonStyle())
                .disabled(!isValid)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 470)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            DispatchQueue.main.async {
                nameFieldFocused = true
            }
        }
    }

    private func save() {
        guard isValid else { return }
        if onSave(trimmedName) {
            dismiss()
        }
    }
}

private struct DeleteProjectSheet: View {
    let project: AudioProject
    let message: String
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(ZColor.errorSoft)
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ZColor.error)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 4) {
                    Text("¿Eliminar audio?")
                        .font(ZFont.sectionTitle)
                        .foregroundStyle(ZColor.textPrimary)
                    Text("「\(project.title)」")
                        .font(ZFont.callout.weight(.medium))
                        .foregroundStyle(ZColor.textPrimary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Text(project.sourceFileName)
                        .font(ZFont.ui(10, weight: .regular))
                        .foregroundStyle(ZColor.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }

            Text(message)
                .font(ZFont.callout)
                .foregroundStyle(ZColor.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ZColor.errorSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(ZColor.error.opacity(0.16), lineWidth: 1)
                }

            HStack(spacing: 9) {
                Spacer()
                Button("Cancelar") {
                    dismiss()
                }
                .buttonStyle(AppQuietButtonStyle())
                .keyboardShortcut(.cancelAction)

                Button("Eliminar") {
                    onDelete()
                    dismiss()
                }
                .buttonStyle(DeleteActionButtonStyle())
            }
        }
        .padding(24)
        .frame(width: 470)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct DeleteActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(ZFont.ui(13, weight: .semibold))
            .foregroundStyle(ZColor.onAccent)
            .padding(.horizontal, 16)
            .frame(minHeight: 34)
            .background(ZColor.error, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
            .glassEffect(.regular.tint(ZColor.error.opacity(0.28)).interactive(), in: .capsule)
            .opacity(isEnabled ? 1 : 0.42)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}
