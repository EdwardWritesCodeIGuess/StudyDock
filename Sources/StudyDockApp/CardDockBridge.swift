import SwiftUI
import StudyDockCore

/// Opens CardDock, the separate flashcard app. Returns false when it isn't installed.
@MainActor
enum CardDockOpener {
    static var isInstalled: Bool { NSWorkspace.shared.urlForApplication(toOpen: URL(string: "carddock://")!) != nil }

    /// `quietly` doesn't bring CardDock forward, for answers CardDock asked for in the background.
    @discardableResult
    static func open(_ url: URL, quietly: Bool = false) -> Bool {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "carddock://")!) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = !quietly
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
        return true
    }

    /// Opens this item's deck in CardDock, or offers to make one from its notes and files. What's
    /// coming up goes along, so CardDock's deck suggestions stay current.
    static func study(_ task: Schoolwork, app: AppState, upcoming: [Schoolwork] = []) {
        let theme = UserDefaults.standard.string(forKey: "theme")
        if !open(CardDockLink.study(task, theme: theme, upcoming: upcoming)) { app.cardDockMissing = true }
    }
}

struct CardPickRequest: Identifiable {
    let id = UUID()
    var deck: UUID
    var name: String
    var subject: String
}

/// CardDock asked which StudyDock item a deck is for. Quizzes and tests in the same class come first.
struct CardPickView: View {
    let request: CardPickRequest
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    private var items: [Schoolwork] {
        let today = Calendar.current.startOfDay(for: Date())
        return store.active.sorted { a, b in
            func rank(_ task: Schoolwork) -> Int {
                let sameClass = ClassName.same(task.subject, request.subject)
                let assessment = task.kind == .quiz || task.kind == .test
                return (task.due < today ? 4 : 0) + (sameClass ? 0 : 2) + (assessment ? 0 : 1)
            }
            return rank(a) != rank(b) ? rank(a) < rank(b) : a.due < b.due
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.on.rectangle.angled").foregroundStyle(DockStyle.accent)
                    Text("From CardDock").font(.caption.weight(.semibold)).foregroundStyle(DockStyle.muted)
                }
                Text("What is “\(request.name)” for?").font(.system(size: 22, weight: .semibold, design: .rounded))
                Hint("Pick the quiz, test, or assignment you're studying for. CardDock then shows a countdown and how many cards to study each day.")
            }.padding(22)
            ScrollView {
                VStack(spacing: 8) {
                    if items.isEmpty {
                        Hint("Nothing is coming up. Add the quiz or test here first, then link the deck again from CardDock.").padding(.top, 8)
                    }
                    ForEach(items) { task in
                        Button { choose(task) } label: {
                            HStack(spacing: 12) {
                                KindBadge(kind: task.kind)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(task.title).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                                    Text([task.subject, DueText.string(task.due)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(DockStyle.muted)
                                }
                                Spacer()
                                Text("Link").font(.caption.weight(.semibold)).foregroundStyle(DockStyle.accent)
                            }
                            .padding(12).background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(DockStyle.line, lineWidth: 0.8))
                        }.buttonStyle(ResponsiveButtonStyle(radius: 12))
                    }
                }.padding(.horizontal, 22).padding(.bottom, 16)
            }
            Divider()
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(SecondaryButtonStyle()) }
                .padding(.horizontal, 22).padding(.vertical, 14)
        }
        .dockSheet(width: 560, height: 560)
    }

    private func choose(_ task: Schoolwork) {
        let theme = UserDefaults.standard.string(forKey: "theme")
        if CardDockOpener.open(CardDockLink.link(deck: request.deck, to: task, theme: theme, upcoming: store.active)) {
            app.flash("Linked to “\(task.title)” in CardDock")
        } else { app.cardDockMissing = true }
        dismiss()
    }
}
