import SwiftUI
import AppKit
import DictationCore

struct PracticeView: View {
    let projectID: UUID
    @EnvironmentObject private var model: AppModel
    @StateObject private var player = AudioPlayerController()
    @State private var showReference = false
    @State private var scrollToReference = false
    @State private var autoPlayAfterAdvance = false
    @State private var returnKeyMonitor: Any?
    @FocusState private var editorFocused: Bool

    private var project: AudioProject? { model.project(id: projectID) }

    var body: some View {
        Group {
            if let project, project.phase == .ready, let sentence = project.currentSentence {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            header(project)
                            sentenceCard(project: project, sentence: sentence)
                                .padding(.top, 24)
                            if showReference {
                                ReferenceAnswerCard(
                                    project: project,
                                    sentence: sentence,
                                    onHide: { withAnimation(.easeOut(duration: 0.16)) { showReference = false } }
                                )
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                            }
                        }
                        .id("practiceTop")
                        .frame(maxWidth: 920)
                        .padding(.horizontal, 34)
                        .padding(.top, 10)
                        .padding(.bottom, 34)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .onAppear {
                        prepareCurrentSentence(for: project, sentence: sentence)
                    }
                    .onChange(of: sentence.id) { _, _ in
                        withAnimation(.easeOut(duration: 0.16)) {
                            showReference = false
                        }
                        if let latest = model.project(id: projectID)?.currentSentence {
                            prepareCurrentSentence(
                                for: model.project(id: projectID) ?? project,
                                sentence: latest
                            )
                        }
                        withAnimation(.easeOut(duration: 0.14)) {
                            proxy.scrollTo("practiceTop", anchor: .top)
                        }
                        if autoPlayAfterAdvance {
                            autoPlayAfterAdvance = false
                            player.play()
                        }
                    }
                    .onChange(of: scrollToReference) { _, shouldScroll in
                        guard shouldScroll else { return }
                        scrollToReference = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                            withAnimation(.easeOut(duration: 0.22)) {
                                proxy.scrollTo("referenceAnswer", anchor: .top)
                            }
                        }
                    }
                    .onChange(of: editorFocused) { _, focused in
                        if focused {
                            installReturnKeyMonitor()
                        } else {
                            removeReturnKeyMonitor()
                        }
                    }
                    .onDisappear {
                        removeReturnKeyMonitor()
                        player.clear()
                    }
                }
            } else {
                unavailableState
            }
        }
    }

    private var unavailableState: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(ZColor.textTertiary)
            Text("Este audio aún no puede abrirse para dictado")
                .font(ZFont.sectionTitle)
                .foregroundStyle(ZColor.textPrimary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Header

    private func header(_ project: AudioProject) -> some View {
        HStack(alignment: .top, spacing: 24) {
            Text(project.title)
                .font(ZFont.ui(20, weight: .regular))
                .foregroundStyle(ZColor.textPrimary)
                .lineSpacing(3)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .padding(.top, 8)

            progressSummary(project)
                .frame(width: 188)
        }
    }

    private func progressSummary(_ project: AudioProject) -> some View {
        VStack(alignment: .trailing, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(project.submittedCount)")
                    .font(ZFont.ui(21, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ZColor.textPrimary)
                Text("/ \(project.sentences.count) frases")
                    .font(ZFont.caption)
                    .foregroundStyle(ZColor.textTertiary)
            }
            ThinProgressBar(value: project.progress, height: 5)
                .frame(width: 168)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(project.submittedCount) de \(project.sentences.count) frases completadas")
    }

    // MARK: - Practice card

    private func sentenceCard(project: AudioProject, sentence: DictationSentence) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            sentenceHeader(project: project, sentence: sentence)
            transportPanel
            dictationEditor(project: project, sentence: sentence)
            actionRow(project: project, sentence: sentence)
        }
        .glassCard(radius: ZRadius.panel, padding: 24)
    }

    private func sentenceHeader(project: AudioProject, sentence: DictationSentence) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(ZColor.accentSoft)
                Text("\(sentence.index)")
                    .font(ZFont.ui(19, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ZColor.accent)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: 48, height: 48)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(ZColor.accent.opacity(0.14), lineWidth: 1)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Frase \(sentence.index)")
                    .font(ZFont.sectionTitle)
                    .foregroundStyle(ZColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            if let latest = sentence.latestSubmission {
                if sentence.hasUnsubmittedChanges {
                    TonePill(text: "Con cambios", icon: "pencil", tone: .warning)
                } else {
                    TonePill(text: "Completada", icon: "checkmark", tone: .success)
                }
                Text("\(Int((latest.accuracy * 100).rounded()))%")
                    .font(ZFont.ui(15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(latest.isExact ? ZColor.success : ZColor.textSecondary)
            } else if !sentence.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                TonePill(text: "Borrador guardado", icon: "checkmark.circle", tone: .neutral)
            }
        }
    }

    private var transportPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                transportButton(title: "Anterior", icon: "backward.end.fill", disabled: isFirstSentence) {
                    model.moveToPreviousSentence()
                }
                .help("Frase anterior (conserva el borrador)")

                transportButton(title: "Atrás 3 s", icon: "gobackward", disabled: player.window == nil) {
                    player.seek(by: -3)
                }
                .help("Retrocede 3 segundos dentro de la frase actual")

                Button {
                    player.togglePlayPause()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text(player.isPlaying ? "Pausa" : "Reproducir")
                            .font(ZFont.ui(13, weight: .semibold))
                    }
                }
                .buttonStyle(PracticePlayButtonStyle())
                .disabled(player.window == nil)
                .help(player.isPlaying ? "Pausar esta frase" : "Reproducir esta frase")
                .accessibilityLabel(player.isPlaying ? "Pausar esta frase" : "Reproducir esta frase")

                transportButton(title: "Avanzar 3 s", icon: "goforward", disabled: player.window == nil) {
                    player.seek(by: 3)
                }
                .help("Avanza 3 segundos dentro de la frase actual")

                transportButton(title: "Siguiente", icon: "forward.end.fill", disabled: isLastSentence) {
                    autoPlayAfterAdvance = true
                    model.moveToNextSentence()
                }
                .help("Frase siguiente y reproducir (conserva el borrador)")
                .accessibilityLabel("Siguiente, reproducir")

                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Text(ZFormat.time(player.elapsed))
                    .font(ZFont.ui(10, weight: .medium).monospacedDigit())
                    .foregroundStyle(ZColor.textSecondary)
                ThinProgressBar(value: player.progress, height: 4)
                    .frame(maxWidth: .infinity)
                Text(ZFormat.time(player.duration))
                    .font(ZFont.ui(10, weight: .medium).monospacedDigit())
                    .foregroundStyle(ZColor.textSecondary)
            }

            if let error = player.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(error)
                    Spacer()
                }
                .font(ZFont.caption)
                .foregroundStyle(ZColor.error)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(
            ZColor.textPrimary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(ZColor.subtleBorder, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private func transportButton(
        title: String,
        icon: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(AppQuietButtonStyle())
        .disabled(disabled)
        .accessibilityLabel(title)
    }

    private func dictationEditor(project: AudioProject, sentence: DictationSentence) -> some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: AppScale.s(102))

            TextEditor(text: model.draftBinding(projectID: projectID, sentenceID: sentence.id))
                .font(ZFont.editorMono(19))
                .foregroundStyle(ZColor.textPrimary)
                .lineSpacing(6)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, AppScale.s(11))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .focused($editorFocused)
                .accessibilityLabel("Campo de dictado de la frase \(sentence.index)")

            Color.clear
                .frame(height: AppScale.s(9))
        }
        .frame(height: AppScale.s(230))
        .background(
            ZColor.fieldWash,
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    editorFocused ? ZColor.accent.opacity(0.58) : ZColor.subtleBorder,
                    lineWidth: editorFocused ? 1.5 : 1
                )
        }
        .animation(.easeOut(duration: 0.14), value: editorFocused)
    }

    private func actionRow(project: AudioProject, sentence: DictationSentence) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    showReference.toggle()
                }
                if showReference {
                    scrollToReference = true
                }
            } label: {
                Label(showReference ? "Ocultar texto" : "Ver texto", systemImage: showReference ? "eye.slash" : "eye")
            }
            .buttonStyle(AppQuietButtonStyle())
            .accessibilityLabel(showReference ? "Ocultar texto de referencia" : "Ver texto de referencia sin enviar")
            .help(showReference ? "Ocultar texto de referencia" : "Solo muestra el texto de referencia; no cuenta como envío")

            Spacer(minLength: 8)

            Button {
                submitCurrentAnswer()
            } label: {
                Label(
                    sentence.latestSubmission == nil ? "Enviar corrección" : "Volver a enviar",
                    systemImage: "checkmark"
                )
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .keyboardShortcut(.return, modifiers: [.command])
            .disabled(sentence.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help("Envía y compara con el texto de referencia local; espacios, puntuación y mayúsculas no cuentan")
            .accessibilityLabel(sentence.latestSubmission == nil ? "Enviar corrección" : "Volver a enviar corrección")
        }
    }

    private var isFirstSentence: Bool {
        (project?.currentSentenceIndex ?? 0) <= 0
    }

    private var isLastSentence: Bool {
        guard let project else { return true }
        return project.currentSentenceIndex >= max(0, project.sentences.count - 1)
    }

    // MARK: - Keyboard submit

    private func submitCurrentAnswer() {
        guard model.submitCurrentSentence(projectID: projectID) != nil else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            showReference = true
        }
        scrollToReference = true
    }

    private func installReturnKeyMonitor() {
        removeReturnKeyMonitor()
        returnKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let blocked: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
            guard event.keyCode == 36 || event.keyCode == 76,
                  event.modifierFlags.intersection(blocked).isEmpty else {
                return event
            }
            guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView,
                  !textView.hasMarkedText() else {
                return event
            }
            if event.isARepeat { return nil }
            submitCurrentAnswer()
            return nil
        }
    }

    private func removeReturnKeyMonitor() {
        if let returnKeyMonitor {
            NSEvent.removeMonitor(returnKeyMonitor)
            self.returnKeyMonitor = nil
        }
    }

    // MARK: - Playback source

    private func prepareCurrentSentence(for project: AudioProject, sentence: DictationSentence) {
        // Answers always start hidden, including after relaunch. Submitting or
        // Pressing "Ver texto" is the only way to reveal it.
        showReference = false
        editorFocused = false
        guard let source = playbackSource(for: project, sentence: sentence) else {
            player.clear()
            return
        }
        player.configure(url: source.url, preferredWindow: source.window)
    }

    private func playbackSource(
        for project: AudioProject,
        sentence: DictationSentence
    ) -> (url: URL, window: PlaybackWindow?)? {
        switch project.origin {
        case .legacyReadOnly:
            guard let base = project.clipBasePath,
                  let clipFile = sentence.clipFile,
                  !clipFile.isEmpty
            else { return nil }
            return (
                URL(fileURLWithPath: base, isDirectory: true).appendingPathComponent(clipFile),
                nil
            )
        case .importedAudio:
            guard let path = project.sourcePath else { return nil }
            return (
                URL(fileURLWithPath: path),
                PlaybackWindow(start: sentence.start, end: sentence.end)
            )
        }
    }
}

private struct PracticePlayButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(ZColor.onPlayFill)
            .frame(minWidth: 96, minHeight: 38)
            .padding(.horizontal, 5)
            .background(ZColor.playFill, in: Capsule())
            .overlay(Capsule().strokeBorder(ZColor.onPlayFill.opacity(0.18), lineWidth: 1))
            .glassEffect(.regular.tint(ZColor.playFill.opacity(0.14)).interactive(), in: .capsule)
            .opacity(isEnabled ? 1 : 0.38)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

// MARK: - Reference / comparison

private struct ReferenceAnswerCard: View {
    @EnvironmentObject private var model: AppModel
    let project: AudioProject
    let sentence: DictationSentence
    let onHide: () -> Void

    private var latest: SubmissionRecord? { sentence.latestSubmission }
    private var comparison: AnswerComparison? {
        guard let latest else { return nil }
        return AnswerComparator.compare(user: latest.userText, reference: latest.referenceText)
    }
    private var cloudSuggestion: CloudSuggestion? {
        project.cloudReview.suggestion(forSentenceScriptID: sentence.scriptID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            referenceText
            if let latest, let comparison {
                comparisonSummary(latest: latest, comparison: comparison)
            }
            if cloudSuggestion != nil || showCloudStatus {
                Divider().overlay(ZColor.subtleBorder)
                cloudSection
            }
        }
        .glassCard(radius: ZRadius.panel, padding: 24)
        .id("referenceAnswer")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 9) {
            Image(systemName: "text.book.closed")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(ZColor.accent)
            Text("Texto de referencia")
                .font(ZFont.cardTitle)
                .foregroundStyle(ZColor.textPrimary)
            if latest == nil {
                TonePill(text: "Vista previa · sin enviar", icon: "eye", tone: .warning)
            } else {
                TonePill(text: "Completada \(sentence.submissions.count) veces", icon: "checkmark", tone: .success)
            }
            Spacer()
            Button(action: onHide) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(AppIconButtonStyle(size: 28))
            .help("Ocultar texto")
            .accessibilityLabel("Ocultar texto de referencia")
        }
    }

    @ViewBuilder
    private var referenceText: some View {
        if let latest, let comparison, !comparison.isExact {
            AnnotatedReferenceText(
                text: latest.referenceText,
                matched: comparison.referenceMatched
            )
        } else if let latest {
            Text(latest.referenceText)
                .font(ZFont.spanish(22))
                .foregroundStyle(ZColor.textPrimary)
                .lineSpacing(7)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        } else {
            Text(sentence.text)
                .font(ZFont.spanish(22))
                .foregroundStyle(ZColor.textPrimary)
                .lineSpacing(7)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    private func comparisonSummary(latest: SubmissionRecord, comparison: AnswerComparison) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 9) {
                Text(comparison.isExact ? "Coincidencia exacta" : "\(Int((latest.accuracy * 100).rounded()))% de coincidencia")
                    .font(ZFont.ui(14, weight: .semibold))
                    .foregroundStyle(comparison.isExact ? ZColor.success : ZColor.warning)
                if comparison.isExact {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(ZColor.success)
                }
                Spacer()
                Text("\(comparison.wordDistance) diferencias · \(comparison.referenceTokens.count) palabras")
                    .font(ZFont.caption.monospacedDigit())
                    .foregroundStyle(ZColor.textTertiary)
            }

            DisclosureGroup {
                Text(latest.userText.isEmpty ? "vacío" : latest.userText)
                    .font(ZFont.spanish(16))
                    .foregroundStyle(ZColor.textSecondary)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .padding(.top, 7)
            } label: {
                Text("Ver envío (\(ZFormat.dateTime(latest.submittedAt)))")
                    .font(ZFont.caption)
                    .foregroundStyle(ZColor.textTertiary)
            }
            .tint(ZColor.textTertiary)

        }
        .padding(.top, 2)
    }

    private var showCloudStatus: Bool {
        guard model.cloudReviewEnabled else { return false }
        switch project.cloudReview.phase {
        case .completed, .failed, .skippedNoKey, .running:
            return true
        default:
            return false
        }
    }

    @ViewBuilder
    private var cloudSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "cloud")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ZColor.accent)
                Text("Revisión en la nube")
                    .font(ZFont.callout.weight(.semibold))
                    .foregroundStyle(ZColor.textPrimary)
                if cloudSuggestion != nil {
                    TonePill(text: "ID verificado", icon: "checkmark.seal", tone: .success)
                }
                Spacer()
            }

            switch project.cloudReview.phase {
            case .running:
                HStack(spacing: 7) {
                    ProgressView().controlSize(.mini)
                    Text(project.cloudReview.message ?? "Revisando el texto en segundo plano…")
                        .font(ZFont.caption)
                        .foregroundStyle(ZColor.textSecondary)
                }
            case .failed:
                Text(project.cloudReview.message ?? "Falló la revisión en la nube; el resultado local no se ve afectado.")
                    .font(ZFont.caption)
                    .foregroundStyle(ZColor.warning)
                    .fixedSize(horizontal: false, vertical: true)
            case .skippedNoKey:
                Text(project.cloudReview.message ?? "No hay clave de DeepSeek configurada; se usa solo la transcripción local.")
                    .font(ZFont.caption)
                    .foregroundStyle(ZColor.textTertiary)
            case .completed:
                if let suggestion = cloudSuggestion {
                    suggestionView(suggestion)
                } else {
                    Text(project.cloudReview.message ?? "Revisión completada; no hay cambios propuestos.")
                        .font(ZFont.caption)
                        .foregroundStyle(ZColor.textTertiary)
                }
                if latest == nil, sentence.text != sentence.originalText {
                    Button("Restaurar texto local") {
                        model.restoreOriginalReference(projectID: project.id, sentenceID: sentence.id)
                    }
                    .buttonStyle(.plain)
                    .font(ZFont.caption.weight(.medium))
                    .foregroundStyle(ZColor.accent)
                }
            case .notRequested, .skippedDisabled:
                EmptyView()
            }
        }
        .padding(14)
        .background(ZColor.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ZColor.accent.opacity(0.14), lineWidth: 1)
        }
    }

    @ViewBuilder
    private func suggestionView(_ suggestion: CloudSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Transcripción local original")
                .font(ZFont.ui(10, weight: .medium))
                .foregroundStyle(ZColor.textTertiary)
            Text(sentence.originalText)
                .font(ZFont.spanish(15))
                .foregroundStyle(ZColor.textSecondary)
                .lineSpacing(3)
                .textSelection(.enabled)

            if let corrected = suggestion.correctedText {
                Text("Texto sugerido")
                    .font(ZFont.ui(10, weight: .medium))
                    .foregroundStyle(ZColor.textTertiary)
                    .padding(.top, 2)
                Text(corrected)
                    .font(ZFont.spanish(17))
                    .foregroundStyle(ZColor.textPrimary)
                    .lineSpacing(4)
                    .textSelection(.enabled)

                if latest == nil, suggestion.splitAfterUnitID == nil, sentence.text != corrected {
                    Button("Usar el texto sugerido como referencia") {
                        model.adoptCloudTextSuggestion(projectID: project.id, suggestionID: suggestion.id)
                    }
                    .buttonStyle(.plain)
                    .font(ZFont.caption.weight(.semibold))
                    .foregroundStyle(ZColor.accent)
                    .padding(.top, 2)
                }
            }

            if let splitID = suggestion.splitAfterUnitID,
               let unit = sentence.units.first(where: { $0.id == splitID }) {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "scissors")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.top, 2)
                    Text("Sugerencia de corte: dividir después de «\(unit.text.trimmingCharacters(in: .whitespacesAndNewlines))».")
                        .font(ZFont.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(ZColor.textSecondary)
            }

            if let note = suggestion.note, !note.isEmpty {
                Text(note)
                    .font(ZFont.caption)
                    .foregroundStyle(ZColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct AnnotatedReferenceText: View {
    let text: String
    let matched: [Bool]

    var body: some View {
        Text(attributedText)
            .font(ZFont.spanish(22))
            .lineSpacing(7)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    private var attributedText: AttributedString {
        let attributed = NSMutableAttributedString(string: text)
        let pattern = #"[\p{L}\p{M}\p{N}]+(?:['’\-][\p{L}\p{M}\p{N}]+)*"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return AttributedString(attributed)
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, range: range)
        guard matches.count == matched.count else {
            return AttributedString(attributed)
        }
        let highlight = NSColor(ZColor.warning).withAlphaComponent(0.18)
        for (index, match) in matches.enumerated() where !matched[index] {
            attributed.addAttribute(.backgroundColor, value: highlight, range: match.range)
            attributed.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: match.range)
        }
        return AttributedString(attributed)
    }
}
