//
//  ClashQuestion.swift
//  PawMiawNegocios
//
//  A booking that lands on something else (a double booking, a time outside the hours, someone's
//  day off): asked in a small sheet as soon as it is pressed, with two answers — change it, which
//  goes back to the field to change, or book it anyway. Every form that books, moves or gives away
//  a visit asks this way; the form itself only says the clash, beside what causes it (`ClashNotice`).
//

import SwiftUI

struct ClashQuestion: Identifiable {
    let id = UUID()
    var title: String = L("Double booking")
    /// Who or what is taken, and by what ("Ricardo is already with Luna (9:00 – 9:30)").
    let message: String
    var changeTitle: String = L("Change the time")
    var anywayTitle: String = L("Book anyway")
    /// Back in the form: scroll to what to change and mark it.
    var change: @MainActor () -> Void = {}
    let anyway: @MainActor () -> Void
}

private struct ClashQuestionSheet: ViewModifier {
    @Binding var question: ClashQuestion?
    /// The one on screen: `question` is already empty when the sheet has gone.
    @State private var asked: ClashQuestion?
    @State private var anyway = false

    func body(content: Content) -> some View {
        content.sheet(item: $question, onDismiss: answer) { current in
            ConfirmSheet(title: current.title, message: current.message, confirmTitle: current.anywayTitle, cancelTitle: current.changeTitle) { _ in
                anyway = true
            }
            .onAppear { asked = current; anyway = false }
        }
    }

    private func answer() {
        guard let asked else { return }
        self.asked = nil
        if anyway { asked.anyway() } else { asked.change() }
    }
}

extension View {
    /// Asks about a clash over this form. Closing the sheet any other way is "change it".
    func clashQuestion(_ question: Binding<ClashQuestion?>) -> some View {
        modifier(ClashQuestionSheet(question: question))
    }
}

/// The clash said in the form, beside what causes it (the time, the person). Nothing to tick: the save asks.
struct ClashNotice: View {
    var title: String = L("Double booking")
    let message: String

    var body: some View {
        FormNotice(tone: .danger, title: title, message: message)
    }
}
