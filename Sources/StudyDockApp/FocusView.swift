import SwiftUI
import StudyDockCore

struct BriefView: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    var taskID: UUID
    @State private var minutes = 0

    var body: some View {
        VStack(spacing: 0) {
            if let task = store.item(taskID) {
                let length = minutes == 0 ? task.minutes : minutes
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Label("BEFORE YOU BEGIN", systemImage: "leaf").font(.system(size: 10, weight: .bold)).tracking(1.6).foregroundStyle(DockStyle.accent)
                        Text(task.title).font(.system(size: 26, weight: .semibold, design: .rounded))
                        DockCard {
                            VStack(alignment: .leading, spacing: 14) {
                                SectionLabel("Here’s the plan")
                                ForEach(BriefBuilder.points(for: task, minutes: length)) { point in
                                    HStack(alignment: .top, spacing: 10) {
                                        Circle().fill(DockStyle.accent).frame(width: 6, height: 6).padding(.top, 7)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(point.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                                            Text(point.source).font(.system(size: 10, weight: .medium)).foregroundStyle(DockStyle.muted)
                                        }
                                    }
                                }
                            }
                        }
                        Hint("Pulled from your notes and readable files, with a suggested session plan. Check the original for the full instructions.")
                        VStack(alignment: .leading, spacing: 9) {
                            SectionLabel("How long?")
                            HStack(spacing: 7) {
                                ForEach([15, 25, 45, 60], id: \.self) { duration in
                                    Chip(title: "\(duration) min", symbol: nil, selected: length == duration) { minutes = duration }
                                }
                                Stepper("\(length) min", value: Binding(get: { length }, set: { minutes = $0 }), in: 5...180, step: 5).font(.caption).fixedSize()
                            }
                        }
                        if store.focus != nil { Hint("A focus session is already running. Finish it before starting another.") }
                    }.padding(22)
                }
                Divider()
                HStack {
                    Spacer()
                    Button("Not now") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(SecondaryButtonStyle())
                    Button {
                        store.startFocus(task, minutes: length)
                        if store.focus != nil {
                            let app = self.app
                            dismiss(); app.brief = nil; app.detail = nil
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { app.showingFocus = true }
                        }
                    } label: { Label("Focus for \(length) minutes", systemImage: "play.fill") }
                        .keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle()).disabled(store.focus != nil)
                }.padding(.horizontal, 22).padding(.vertical, 14)
            } else {
                Text("This item is no longer in your library.").padding(40)
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).padding(.bottom, 20)
            }
        }
        .dockSheet(width: 540, height: 600)
    }
}

struct FocusView: View {
    @EnvironmentObject private var store: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State private var endingEarly = false

    static func clock(_ seconds: TimeInterval) -> String {
        let count = Int(ceil(seconds))
        return count >= 3600 ? String(format: "%d:%02d:%02d", count / 3600, count % 3600 / 60, count % 60) : String(format: "%02d:%02d", count / 60, count % 60)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let session = store.focus {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = session.remaining(at: context.date)
                    let done = remaining <= 0
                    VStack(spacing: 18) {
                        Label(done ? "SESSION COMPLETE" : "ONE THING AT A TIME", systemImage: done ? "checkmark.circle" : "leaf")
                            .font(.system(size: 10, weight: .semibold)).tracking(1.6).foregroundStyle(DockStyle.accent)
                        Text(session.title).font(.system(size: 20, weight: .semibold, design: .rounded)).multilineTextAlignment(.center)
                        ZStack {
                            Circle().stroke(DockStyle.line, lineWidth: 8)
                            Circle().trim(from: 0, to: max(0, min(1, 1 - remaining / session.duration)))
                                .stroke(DockStyle.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                            VStack(spacing: 6) {
                                Text(Self.clock(remaining)).font(.system(size: 52, weight: .light, design: .rounded)).monospacedDigit()
                                Text(done ? "NICE WORK" : session.end == nil ? "PAUSED" : "STAY WITH IT").font(.system(size: 10, weight: .medium)).tracking(1.6).foregroundStyle(DockStyle.muted)
                            }
                        }
                        .frame(width: 230, height: 230).padding(.vertical, 8).accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(Self.clock(remaining)) remaining\(session.end == nil ? ", paused" : "")")
                        if done {
                            Text("Take a breath. Check your progress and note what comes next.").font(.subheadline).multilineTextAlignment(.center).foregroundStyle(DockStyle.muted)
                            HStack(spacing: 10) {
                                if let task = store.item(session.taskID), !task.completed {
                                    Button("Save, and mark the item done") { store.toggleCompleted(task.id); store.finishFocus(); if store.focus == nil { dismiss() } }
                                        .buttonStyle(SecondaryButtonStyle()).disabled(store.busy.contains(task.id))
                                }
                                Button("Save session") { store.finishFocus(); if store.focus == nil { dismiss() } }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                            }
                        } else {
                            HStack(spacing: 10) {
                                Button { endingEarly = true } label: { Label("End early", systemImage: "stop.fill") }.buttonStyle(SecondaryButtonStyle())
                                Button { store.togglePause() } label: { Label(session.end == nil ? "Resume" : "Pause", systemImage: session.end == nil ? "play.fill" : "pause.fill") }
                                    .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.space, modifiers: [])
                            }
                            Hint("You can close this window. The timer keeps running and stays visible in the menu bar.")
                        }
                    }.padding(28).frame(maxWidth: .infinity)
                }
            } else {
                Text("No focus session is running.").font(.title3).padding(40)
            }
            Divider()
            HStack { Spacer(); Button("Hide timer") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(SecondaryButtonStyle()) }
                .padding(.horizontal, 22).padding(.vertical, 12)
        }
        .dockSheet(width: 460, height: 560)
        .confirmationDialog("End this session early?", isPresented: $endingEarly, titleVisibility: .visible) {
            Button("Save my progress and end") { store.finishFocus(); if store.focus == nil { dismiss() } }
        } message: { Text("The time you’ve focused so far is kept.") }
    }
}
