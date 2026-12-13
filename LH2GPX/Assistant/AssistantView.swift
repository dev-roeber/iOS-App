import SwiftUI

/// Chat „Frag deine Wege“ mit Vorschlägen, Glas-Eingabe und Apple-Intelligence-Antworten.
struct AssistantView: View {
    @State private var model = AssistantModel()
    @State private var input = ""
    @FocusState private var inputFocused: Bool
    @Environment(\.dismiss) private var dismiss
    var initialQuestion: String?

    var body: some View {
        NavigationStack {
            Group {
                if case .unavailable(let reason) = DaySummaryService.status {
                    ContentUnavailableView {
                        Label("Apple Intelligence nicht verfügbar", systemImage: "sparkles")
                    } description: {
                        Text(reason)
                    }
                } else {
                    conversation
                }
            }
            .background(Theme.background)
            .navigationTitle("Frag deine Wege")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .close) { dismiss() }
                }
                if !model.messages.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            model.reset()
                        } label: {
                            Label("Neues Gespräch", systemImage: "square.and.pencil")
                        }
                    }
                }
            }
        }
        .task {
            if let initialQuestion, model.messages.isEmpty {
                await model.send(initialQuestion)
            }
        }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    if model.messages.isEmpty {
                        intro
                    }
                    ForEach(model.messages) { message in
                        MessageBubble(message: message)
                            .id(message.id)
                    }
                    if model.isResponding {
                        HStack(spacing: Theme.Spacing.s) {
                            ProgressView()
                            Text("Suche in deinen Wegen …")
                                .font(.subheadline)
                                .foregroundStyle(Theme.ink2)
                        }
                        .id("thinking")
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.messages) {
                withAnimation(.smooth) { proxy.scrollTo(model.messages.last?.id, anchor: .bottom) }
            }
            .onChange(of: model.isResponding) {
                if model.isResponding { withAnimation(.smooth) { proxy.scrollTo("thinking", anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            inputBar
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Image(systemName: "sparkles")
                .font(.system(size: 34))
                .foregroundStyle(Theme.accent)
            Text("Frag einfach drauflos.")
                .font(.display(.title2, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text("Apple Intelligence sucht und rechnet direkt in deinen Tagen, Wegen und Orten. Alles bleibt auf deinem iPhone.")
                .font(.callout)
                .foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                ForEach(AssistantModel.suggestions, id: \.key) { suggestion in
                    Button {
                        Task { await model.send(String(localized: suggestion)) }
                    } label: {
                        Text(suggestion)
                            .font(.subheadline)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding(.top, Theme.Spacing.s)
        }
        .padding(.bottom, Theme.Spacing.l)
    }

    private var inputBar: some View {
        HStack(spacing: Theme.Spacing.s) {
            TextField("Frage zu deinen Wegen", text: $input)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit(send)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.s)
                .glassEffect(.regular.interactive(), in: .capsule)
            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.headline)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || model.isResponding)
            .accessibilityLabel(Text("Senden"))
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.bottom, Theme.Spacing.s)
    }

    private func send() {
        let text = input
        input = ""
        Task { await model.send(text) }
    }
}

private struct MessageBubble: View {
    let message: AssistantModel.Message

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, Theme.Spacing.s)
                    .background(Theme.accent, in: .rect(cornerRadius: 18))
            }
        case .assistant:
            Label {
                Text(message.text)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
            } icon: {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        case .error:
            Label(message.text, systemImage: "exclamationmark.bubble")
                .font(.callout)
                .foregroundStyle(Theme.ink2)
        }
    }
}
