import SwiftUI

struct RunJournal: View {
    @Environment(TaskSession.self) private var session

    @State private var readyFor: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                if session.busy && session.approval == nil {
                    ProgressView()
                }
                Text(session.phase.rawValue)
                    .font(.headline)
                    .accessibilityIdentifier("task.phase")
                Spacer()
                if !session.steps.isEmpty {
                    Text("\(session.results.count)/\(session.steps.count) 步")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            if session.usedSystemModel {
                Label("本机模型规划 · 请核对内容", systemImage: "cpu")
                    .font(.footnote)
            } else if session.usedModel {
                Label("本次计划来自模型，请核对内容。", systemImage: "network")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let prompt = session.approval {
                review(prompt).id(prompt.id)
                    .task(id: prompt.id) {
                        // Prevent a repeated tap confirming a subsequent step.
                        try? await Task.sleep(for: .milliseconds(350))
                        if !Task.isCancelled { readyFor = prompt.id }
                    }
            }
            if let issue = session.issue {
                Label(issue, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("task.error")
            }
            if session.phase == .stopped || session.phase == .failed, !session.results.isEmpty {
                Text("已完成的步骤仍然有效。重新运行会从第一步开始。")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if !session.steps.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    // A disappearing ForEach may outlive a cleared session.
                    // Capture values for this render instead of stale indices.
                    let outputs = session.results
                    ForEach(Array(session.steps.enumerated()), id: \.offset) { index, action in
                        step(index, action: action, output: outputs.indices.contains(index) ? outputs[index] : nil)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
            }
        }
    }

    private func review(_ prompt: TaskSession.Approval) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(prompt.title, systemImage: "hand.raised.fill")
                .font(.headline)
            Text(prompt.detail)
                .font(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("task.review")
            ViewThatFits {
                HStack { reviewButtons(prompt) }
                VStack { reviewButtons(prompt) }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Palette.accent.opacity(0.5)))
    }

    @ViewBuilder private func reviewButtons(_ prompt: TaskSession.Approval) -> some View {
        Button("取消", role: .cancel, action: session.stop)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("task.decline")
        Button(prompt.button) { session.confirm(prompt.id) }
            .buttonStyle(.borderedProminent)
            .disabled(readyFor != prompt.id)
            .accessibilityIdentifier("task.confirm")
    }

    private func step(_ index: Int, action: PocketAction, output: String?) -> some View {
        let done = output != nil
        let active = !done && index == session.results.count && session.busy
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(index + 1).circle")
                .font(.title3)
                .foregroundStyle(done || active ? Palette.accent : .secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(action.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(done || active ? .primary : .secondary)
                if let output {
                    Text(output)
                        .font(.body)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("task.result.\(index)")
                } else if !session.busy {
                    Text("未完成").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
