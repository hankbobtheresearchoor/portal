import SwiftUI

internal struct PrivateChatThreadView: View {
    @EnvironmentObject private var chat: ChatViewModel
    @State private var showsActivity = false
    internal let root: PrivateChatThreads.Root
    internal let persona: Persona
    internal let ready: Bool
    internal let connected: Bool
    internal let waiting: Bool
    internal let error: String?
    internal let busyReplyNotice: String?
    internal let sendingBusyReply: Bool
    internal let commitment: PromptCommitment?
    @Binding internal var draft: String
    internal let close: () -> Void
    internal let profile: () -> Void
    internal let retry: () -> Void
    internal let send: () -> Void
    internal let sendBusy: (PrivateThreadBusyAction) -> Void

    private var running: Bool { ready && chat.isStreaming }
    private var canUseBusyActions: Bool { running && chat.supportsPrivateBusyReplies }

    private var replies: [ChatMessage] {
        guard ready else { return [] }
        return PrivateChatThreads.replies(in: chat.messages)
    }

    internal var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Thread").font(.headline)
                Spacer()
                if ready && root.sessionKey != nil {
                    Button {
                        showsActivity.toggle()
                    } label: {
                        Label("Session activity", systemImage: showsActivity ? "chevron.down" : "chevron.right")
                    }
                    .font(.caption)
                    .accessibilityValue(showsActivity ? "Expanded" : "Collapsed")
                    .accessibilityIdentifier("portalThreadSessionActivity")
                }
                Button("Close Thread", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("portalCloseThread")
            }
            .padding(14)
            Divider()
            if let commitment {
                VStack(alignment: .leading, spacing: 6) {
                    Label(commitment.status.label, systemImage: "flag.fill")
                        .font(.caption.bold()).foregroundStyle(Theme.accent)
                    Text(commitment.desiredResult).font(.subheadline.bold())
                    Text(commitment.nextAction).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .accessibilityIdentifier("portalThreadCommitment")
            }
            transcript
            if showsActivity, ready, let key = root.sessionKey,
               let activity = chat.privateThreadActivity(expectedKey: key) {
                Divider()
                activityPane(messages: activity.messages, tools: activity.tools, live: activity.live)
                    .frame(height: 320)
                    .background(Theme.surface.opacity(0.45))
            }
            Divider()
            if ready, chat.pendingApproval != nil { ApprovalBanner() }
            if ready, chat.pendingClarify != nil { ClarifyBanner() }
            if waiting || (ready && chat.isStreaming) {
                Label(waiting ? "Opening thread…" : PrivateChatThreads.activity(for: Array(chat.activeToolCalls.values)),
                      systemImage: "ellipsis.bubble")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("portalThreadActivity")
                    .padding(.top, 8)
            } else if let error = error ?? (ready && !connected ? "Reconnect to send a reply." : nil) {
                VStack(spacing: 6) {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                    if !ready || !connected { Button("Retry", action: retry) }
                }
                .padding(.top, 8)
            }
            composer
        }
        .background(Theme.background)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if running {
                HStack {
                    Button("Stop response", systemImage: "stop.circle") { Task { await chat.interrupt() } }
                        .disabled(sendingBusyReply || !connected)
                    if canUseBusyActions {
                        Button("Steer current reply", systemImage: "arrow.turn.up.right") { sendBusy(.steer) }
                            .disabled(sendingBusyReply || waiting || !connected ||
                                      draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("portalThreadSteer")
                    }
                }
                .font(.callout)
            }
            if sendingBusyReply || busyReplyNotice != nil {
                Text(sendingBusyReply ? "Sending…" : busyReplyNotice ?? "")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("portalThreadBusyReceipt")
            }
            PrivateChatComposer(prompt: "Reply to \(persona.name)…", identifier: "portalThreadReply",
                                draft: $draft, disabled: !ready || !connected || waiting || sendingBusyReply ||
                                    (running && !canUseBusyActions), queuesReply: canUseBusyActions,
                                send: canUseBusyActions ? { sendBusy(.queue) } : send)
        }
        .padding(14)
    }

    private func activityPane(messages: [ChatMessage], tools: [ToolCallRecord], live: Bool) -> some View {
        let completed = messages.filter { !$0.toolCalls.isEmpty || !$0.attachedRuns.isEmpty }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Label(live ? "Session is running" : "Recorded session activity",
                      systemImage: live ? "waveform.path" : "clock.arrow.circlepath")
                    .font(.subheadline.bold())
                if completed.isEmpty && tools.isEmpty {
                    Text(live ? "No tools have run yet." : "No tools or delegated work were recorded.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if !tools.isEmpty {
                    ToolTrailView(tools: tools, reasoning: nil, reasoningTokens: nil,
                                  toolTokens: nil, isStreaming: live)
                }
                ForEach(completed.reversed()) { message in
                    VStack(alignment: .leading, spacing: 8) {
                        if !message.toolCalls.isEmpty {
                            ToolTrailView(tools: message.toolCalls, reasoning: nil, reasoningTokens: nil,
                                          toolTokens: nil, isStreaming: false)
                        }
                        if !message.attachedRuns.isEmpty {
                            Text("Delegated work").font(.caption.bold()).foregroundStyle(.secondary)
                            AttachedRunCards(message: message, chat: chat)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("portalThreadSessionActivityPane")
    }

    private var transcript: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                userRow(root.text)
                Divider()
                ForEach(replies) { message in
                    if message.role == .user {
                        userRow(message.content)
                    } else if PrivateThreadRichReply.Presentation(message: message).isVisible {
                        VStack(alignment: .leading, spacing: 7) {
                            Button(action: profile) {
                                HStack(spacing: 8) {
                                    persona.bubbleAvatar(size: 26).accessibilityHidden(true)
                                    Text(persona.name).font(.subheadline.bold())
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(persona.name) Profile")
                            .accessibilityIdentifier("portalThreadProfile")
                            PrivateThreadRichReply(message: message)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .defaultScrollAnchor(.bottom)
    }

    private func userRow(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("You").font(.subheadline.bold())
            Text(verbatim: text).textSelection(.enabled)
        }
    }
}
