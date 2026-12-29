//
//  ProviderModal.swift
//  PawMiawNegocios
//
//  Every drawer of the business side (the owner, 29 Dec 2026; the same on Android and the web):
//  a short white header with the title and a small Cancel, the steps by name under it, the content
//  on the whole drawer, and at the bottom one big button, over a line that says what was chosen.
//  A step that can't go on yet says what is missing there instead of showing a dead button.
//  A question with nothing to fill in shows its icon, and its "no" is a quiet button under the "yes".
//  There is no ✕. Cancel closes; a swipe closes at once when nothing changed, and while something
//  did the drawer stays and Cancel asks "¿Descartar los cambios?".
//
//      .sheet(isPresented: $adding) {
//          ProviderModal(title: L("New client"), systemImage: "person.badge.plus", accent: .aqua,
//                        isDirty: !name.isEmpty, form: form, primaryTitle: L("Save"), isWorking: saving) {
//              save()
//          } content: { … fields … }
//      }
//

import SwiftUI
import UIKit

/// The colour of a question's icon (web `accent` of `ProviderModal`).
enum ModalAccent: Equatable {
    case butter, aqua, pink, lavender, mint, coral, mango, lime
    /// `--brand-sky` (#eaf4ff): the settings history's pale blue.
    case sky
    /// `--ink-soft`: a quiet, grey sheet (a death recorded, a stay ended).
    case grey
    /// `--hue-peach`: an orange category (a surgery room, a sale).
    case peach
    /// Any category hue (a room's kind, a role): `ROOM_KIND_HUE`, `ROLE_HUE`.
    case hue(Hue)
    /// `--brand-teal`: PAW Blue (a visit's "Sí vino", a sheet about the business itself).
    case blue

    var color: Color {
        switch self {
        case .butter: Theme.butter
        case .aqua: Theme.aqua
        case .pink: Theme.pink
        case .lavender: Theme.lavender
        case .mint: Hue.mint.color
        case .coral: Theme.coral
        case .sky: Theme.blueWash
        case .mango: Theme.mango
        case .lime: Theme.lime
        case .grey: Theme.inkSoft
        case .peach: Hue.peach.color
        case .hue(let hue): hue.color
        case .blue: Theme.blue
        }
    }

    var ink: Color { self == .coral ? .white : Theme.inkOnBright }
}

/// A button of a sheet's footer besides its primary action and Cancel (web
/// `ProviderModalAction intent="secondary" | "danger"`): "Archive", "Admit without the gate".
struct ModalAction: Identifiable {
    let id = UUID()
    let title: String
    var icon: String? = nil
    var variant: ButtonVariant = .outline
    var isWorking: Bool = false
    var disabled: Bool = false
    /// The words' ink (web: a secondary action written in red, "Admit without the gate").
    var tint: Color? = nil
    let action: () -> Void

    init(_ title: String, icon: String? = nil, variant: ButtonVariant = .outline, isWorking: Bool = false, disabled: Bool = false, tint: Color? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.variant = variant
        self.isWorking = isWorking
        self.disabled = disabled
        self.tint = tint
        self.action = action
    }
}

/// A drawer's steps (web `ProviderModalSteps`): one bar each, blue up to the current one, with its name
/// under it. Past three there is no room for every name: the current one is said with its number.
struct ModalSteps: View {
    let steps: [String]
    let current: Int
    /// A step in two screens (the kind of service, then the service): the second slides in as a step
    /// does, under the same bar.
    let part: Int

    init(_ steps: [String], current: Int, part: Int = 0) {
        self.steps = steps
        self.current = current
        self.part = part
    }

    /// What the drawer slides by: the step and its part.
    var stage: Int { current * 10 + part }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                ForEach(steps.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().fill(index <= current ? Theme.blue : Theme.borderSoft).frame(height: 4)
                        if steps.count <= 3 { name(steps[index], on: index == current) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if steps.count > 3, steps.indices.contains(current) {
                name("\(current + 1)/\(steps.count) · \(steps[current])", on: true)
            }
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LF("Step %d of %d", current + 1, steps.count) + (steps.indices.contains(current) ? ". " + steps[current] : ""))
    }

    private func name(_ text: String, on: Bool) -> some View {
        Text(text).font(Theme.text(12, weight: on ? .bold : .semibold)).foregroundStyle(on ? Theme.inkStrong : Theme.inkSoft)
            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
    }
}

/// What a step still needs or already has, said at the bottom of its drawer (the client and pet
/// picker's). Whoever draws the step sets it; `ProviderModal` reads it.
struct ModalChoice: Equatable {
    /// Nothing chosen yet: said instead of the button. Nil once the step can go on.
    var hint: String? = nil
    var title: String = ""
    var detail: String? = nil
    var pets: [PickedPet] = []
}

struct ModalChoiceKey: PreferenceKey {
    static let defaultValue: ModalChoice? = nil
    static func reduce(value: inout ModalChoice?, nextValue: () -> ModalChoice?) { value = nextValue() ?? value }
}

private struct ModalSideKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

extension EnvironmentValues {
    /// The space at the sides of a drawer's content: a list in it takes it back, so its rows reach the edges.
    var modalSide: CGFloat {
        get { self[ModalSideKey.self] }
        set { self[ModalSideKey.self] = newValue }
    }
}

struct ProviderModal<Content: View>: View {
    private enum ScrollAnchor: Hashable { case top }

    let title: String
    var subtitle: String? = nil
    /// The icon and its colour: drawn by a question, where nothing else says what it is about.
    var systemImage: String = "square.and.pencil"
    var accent: ModalAccent = .aqua
    var isDirty: Bool = false
    var form: FormState? = nil
    var primaryTitle: String? = nil
    var primaryVariant: ButtonVariant = .primary
    var isWorking: Bool = false
    var cancelTitle: String = L("Cancel")
    /// A multi-step drawer's steps, under the title.
    var steps: ModalSteps? = nil
    /// Past the first step: an arrow before the title.
    var onBack: (() -> Void)? = nil
    /// More footer buttons, under the primary action ("Archive", "Without the gate").
    var secondaryActions: [ModalAction] = []
    /// The primary action's icon (a check, a save disk), when the web's has one.
    var primaryIcon: String? = nil
    var primaryDisabled: Bool = false
    /// What is still missing, said where the primary action will be. Nil once it can go on.
    var primaryHint: String? = nil
    /// Pressing the hint: to the field it is about.
    var onHint: (() -> Void)? = nil
    /// A line over the footer's buttons (a total, the vaccines' state), as the web's footer carries it.
    var footerSummary: AnyView? = nil
    /// One line under the primary action saying what it does ("Your signature goes on the new version…").
    var primaryNote: String? = nil
    /// False where the web's footer has no Cancel (a sheet whose work is done: "Done", "Invite someone else").
    var showsCancel: Bool = true
    /// What the words at the end of the header do on a page that isn't a drawer (setup's "Leave", the
    /// team welcome's "Later"); a drawer closes itself.
    var onCancel: (() -> Void)? = nil
    /// A photo before the title (a pet's drawer).
    var pebbleImageURL: String? = nil
    /// False for a question with nothing between its header and its answer: the sheet fits them.
    var showsBody: Bool = true
    var onPrimary: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    @Environment(\.modalAsPage) private var asPage
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDiscard = false
    /// A money box holds text that can't be read: nothing is saved until it can.
    @State private var unreadableAmount = false
    @State private var stepDirection: CGFloat = 1
    @State private var headerHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    /// The content is under the header: a line parts them.
    @State private var scrolled = false
    @State private var choice: ModalChoice?
    /// While someone types, a bare hint gives its room to the list.
    @State private var typing = false
    @StateObject private var fallbackForm = FormState()

    init(title: String, subtitle: String? = nil, systemImage: String = "square.and.pencil", accent: ModalAccent = .aqua, isDirty: Bool = false, form: FormState? = nil, primaryTitle: String? = nil, primaryVariant: ButtonVariant = .primary, isWorking: Bool = false, cancelTitle: String = L("Cancel"), steps: ModalSteps? = nil, onBack: (() -> Void)? = nil, secondaryActions: [ModalAction] = [], primaryIcon: String? = nil, primaryDisabled: Bool = false, primaryHint: String? = nil, onHint: (() -> Void)? = nil, footerSummary: AnyView? = nil, primaryNote: String? = nil, showsCancel: Bool = true, onCancel: (() -> Void)? = nil, pebbleImageURL: String? = nil, showsBody: Bool = true, onPrimary: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.accent = accent
        self.isDirty = isDirty
        self.form = form
        self.primaryTitle = primaryTitle
        self.primaryVariant = primaryVariant
        self.isWorking = isWorking
        self.cancelTitle = cancelTitle
        self.steps = steps
        self.onBack = onBack
        self.secondaryActions = secondaryActions
        self.primaryIcon = primaryIcon
        self.primaryDisabled = primaryDisabled
        self.primaryHint = primaryHint
        self.onHint = onHint
        self.footerSummary = footerSummary
        self.primaryNote = primaryNote
        self.showsCancel = showsCancel
        self.onCancel = onCancel
        self.pebbleImageURL = pebbleImageURL
        self.showsBody = showsBody
        self.onPrimary = onPrimary
        self.content = content
    }


    /// A question with nothing between its header and its answer (a confirm, "Discard the changes?").
    private var hasBody: Bool { showsBody && Content.self != EmptyView.self }

    var body: some View {
        VStack(spacing: 0) {
            header
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            if hasBody { scrollBody }
            footer
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
            // No body: the buttons sit right under the title; spare height goes under them.
            if !hasBody { Spacer(minLength: 0) }
        }
        // A drawer with no body is exactly its header and footer, 8 pt under the buttons.
        .modifier(FitsWithoutBody(fits: !hasBody, height: headerHeight + footerHeight))
        .background(Theme.surface.ignoresSafeArea())
        // A drawer covers the menu's strip.
        .environment(\.menuStripEdge, nil)
        // The footer runs to the bottom edge (its own 24 under the buttons), not above the home indicator's gap.
        .ignoresSafeArea(.container, edges: hasBody ? .bottom : [])
        // The drawer's header is its top: never a system bar over it, whether it was
        // presented in a NavigationStack or opened as a page (booking, a record, the checkout).
        .toolbar(.hidden, for: .navigationBar)
        .interactiveDismissDisabled(isDirty || isWorking)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
        // A refused swipe (the sheet has changes) asks, as the web does: UIKit tells the sheet's delegate.
        .background(DismissAttemptReader { if isDirty && !isWorking { confirmDiscard = true } })
        // The handle is drawn in the header, as on the web.
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(Theme.cardRadius)
        .presentationBackground(Theme.surface)
        .onChange(of: steps?.stage) { old, new in
            stepDirection = (new ?? 0) >= (old ?? 0) ? 1 : -1
        }
        // "Discard the changes?": a card in the middle over the dimmed screen, as on the web and Android.
        .discardQuestion(isPresented: $confirmDiscard) { dismiss() }
    }

    private var scrollBody: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 0).id(ScrollAnchor.top)
                    FormScroll(form: form ?? fallbackForm) {
                        // A step change slides, as the web's ProviderModalStage: in from 20 pt
                        // on the side it comes from, out 12 pt the other way, 220 ms.
                        VStack(alignment: .leading, spacing: 16) { content() }
                            .environment(\.modalSide, Self.side)
                            .environment(\.drawerHeadings, headings)
                            // A drawer opened from this page is a drawer again.
                            .environment(\.modalAsPage, false)
                            .onPreferenceChange(ModalChoiceKey.self) { choice = $0 }
                            .onPreferenceChange(UnreadableAmounts.self) { unreadableAmount = $0 }
                            .id(steps?.stage ?? 0)
                            .transition(.asymmetric(
                                insertion: .offset(x: 20 * stepDirection).combined(with: .opacity),
                                removal: .offset(x: -12 * stepDirection).combined(with: .opacity)
                            ))
                            .padding(.horizontal, Self.side)
                            .padding(.top, 8)
                            .padding(.bottom, 20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.22), value: steps?.stage)
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: Bool.self, of: { $0.contentOffset.y + $0.contentInsets.top > 6 }) { _, now in scrolled = now }
            .background { Rectangle().fill(Theme.surface) }
            .onChange(of: steps?.stage) { _, _ in scroll.scrollTo(ScrollAnchor.top, anchor: .top) }
        }
    }

    private static var side: CGFloat { 20 }

    private var headings: Set<String> {
        guard let steps, steps.steps.indices.contains(steps.current) else { return [title] }
        return [title, steps.steps[steps.current]]
    }

    /// "Keep it", "Not now": an answer to the question, said beside the "yes" and not as a Cancel.
    private var answersNo: Bool { showsCancel && onCancel == nil && (!hasBody || ![L("Cancel"), L("Close"), L("Back"), L("Done")].contains(cancelTitle)) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A drawer opened as a page can't be swiped away: no handle.
            if !asPage {
                Capsule().fill(Theme.borderStrong).frame(width: 40, height: 5).padding(.top, 9)
                    .frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 10) {
                titleRow
                if let steps { steps }
            }
            .padding(.horizontal, Self.side)
            .padding(.top, 8)
            .padding(.bottom, hasBody ? 12 : 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(Theme.surface.ignoresSafeArea(edges: asPage ? [.top, .horizontal] : .horizontal))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.borderSoft).frame(height: 1).ignoresSafeArea(edges: .horizontal).opacity(scrolled ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.15), value: scrolled)
    }

    @ViewBuilder private var titleRow: some View {
        if hasBody {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 10) {
                    if let onBack {
                        Button(action: onBack) {
                            Glyph("arrow-left", size: 20).foregroundStyle(Theme.blue).frame(width: 40, height: 40)
                                .background(Theme.surfaceMuted, in: Circle()).contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isWorking)
                        .accessibilityLabel(L("Back"))
                    }
                    if let url = APIConfig.assetURL(pebbleImageURL) {
                        AsyncImage(url: url) { phase in if let image = phase.image { image.resizable().scaledToFill() } else { Theme.petFace } }
                            .frame(width: 40, height: 40).clipShape(Circle()).accessibilityHidden(true)
                    }
                    Text(title).font(.brandHeading(22, relativeTo: .title2)).tracking(-0.2).foregroundStyle(Theme.inkStrong)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if showsCancel, !answersNo {
                        Button(action: cancel) {
                            // The arrow goes back; this leaves the drawer.
                            Text(cancelTitle == L("Back") ? L("Cancel") : cancelTitle).font(Theme.text(15, weight: .bold)).foregroundStyle(Theme.blue)
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isWorking)
                        .layoutPriority(1)
                    }
                }
                .frame(minHeight: 44)
                if let subtitle {
                    Text(subtitle).font(Theme.text(14)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            QuestionTitle(title: title, message: subtitle, systemImage: systemImage, accent: accent)
        }
    }

    private var hasFooter: Bool {
        if choice?.hint != nil, typing, secondaryActions.isEmpty, footerSummary == nil, !answersNo { return false }
        return (primaryTitle != nil && onPrimary != nil) || !secondaryActions.isEmpty || footerSummary != nil || choice != nil || answersNo
    }

    /// What was chosen, the main action on the whole width, then the other actions. The bar runs to the
    /// drawer's bottom edge with 24 under it instead of floating above the home indicator's gap.
    @ViewBuilder private var footer: some View {
        if hasFooter {
            VStack(alignment: .leading, spacing: 12) {
                if let footerSummary { footerSummary }
                if let choice, choice.hint == nil { ModalChoiceRow(choice: choice) }
                VStack(spacing: 8) {
                    if let hint = choice?.hint ?? primaryHint {
                        Text(hint).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                            .onTapGesture { onHint?() }
                            .accessibilityAddTraits(onHint == nil ? [] : .isButton)
                    } else {
                        primary
                        if let primaryNote, primaryTitle != nil, onPrimary != nil {
                            Text(primaryNote)
                                .font(Theme.text(13))
                                .foregroundStyle(Theme.inkSoft)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(secondaryActions) { extra in
                        PMButton(extra.title, systemImage: extra.icon, variant: extra.variant, size: .sheet, fullWidth: true, isWorking: extra.isWorking, tint: extra.tint) { extra.variant == .destructive ? extra.action() : run(extra.action) }
                            .disabled(extra.disabled || isWorking)
                    }
                    if answersNo {
                        PMButton(cancelTitle, variant: .ghost, size: .modal, fullWidth: true, tint: Theme.blue, action: cancel)
                            .disabled(isWorking)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Self.side)
            .padding(.top, 12)
            .padding(.bottom, hasBody ? (answersNo ? 16 : 24) : 8)
            .background { Rectangle().fill(Theme.surface).ignoresSafeArea(edges: .horizontal) }
            .overlay(alignment: .top) {
                if hasBody { Rectangle().fill(Theme.borderSoft).frame(height: 1).ignoresSafeArea(edges: .horizontal) }
            }
        }
    }

    private func cancel() {
        if let onCancel { onCancel() } else if isDirty { confirmDiscard = true } else { dismiss() }
    }

    private func run(_ action: () -> Void) {
        if unreadableAmount { Toast.error(Money.unreadableMessage) } else { action() }
    }

    @ViewBuilder private var primary: some View {
        if let primaryTitle, let onPrimary {
            PMButton(primaryTitle, systemImage: primaryIcon, variant: primaryVariant, size: .sheet, fullWidth: true, isWorking: isWorking) { run(onPrimary) }
                .disabled(primaryDisabled)
        }
    }

}

/// The top of a drawer that isn't a `ProviderModal` (a calendar, a page shown as a drawer): the same
/// title and quiet way out.
struct DrawerHead: View {
    let title: String
    var closeTitle: String = L("Cancel")
    var showsHandle = true
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if showsHandle { Capsule().fill(Theme.borderStrong).frame(width: 40, height: 5).padding(.top, 9) }
            HStack(spacing: 10) {
                Text(title).font(.brandHeading(22, relativeTo: .title2)).tracking(-0.2).foregroundStyle(Theme.inkStrong)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits([.isHeader, .updatesFrequently])
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Text(closeTitle).font(Theme.text(15, weight: .bold)).foregroundStyle(Theme.blue)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity)
        .background(Theme.surface.ignoresSafeArea(edges: .horizontal))
    }
}

/// Who was chosen, over the drawer's button: their faces, their names and whose they are.
private struct ModalChoiceRow: View {
    let choice: ModalChoice

    var body: some View {
        HStack(spacing: 12) {
            if !choice.pets.isEmpty {
                HStack(spacing: -9) {
                    ForEach(choice.pets.prefix(3)) { pet in
                        PetAvatar(name: pet.name, species: pet.petSpecies, photoURL: pet.photoUrl, size: 40)
                            .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 2))
                    }
                }
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(choice.title).font(Theme.text(16, weight: .bold)).foregroundStyle(Theme.inkStrong).lineLimit(2)
                if let detail = choice.detail {
                    Text(detail).font(Theme.text(13)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A question's top: its icon, what it asks and what happens.
private struct QuestionTitle: View {
    let title: String
    var message: String? = nil
    let systemImage: String
    let accent: ModalAccent

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Glyph(systemImage, size: 22).foregroundStyle(accent.ink)
                .frame(width: 44, height: 44)
                .background(accent == .coral ? AnyShapeStyle(Theme.coral) : AnyShapeStyle(Theme.wash(accent.color, 55)), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.brandHeading(22, relativeTo: .title2)).tracking(-0.2).foregroundStyle(Theme.inkStrong)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let message {
                    Text(message).font(Theme.text(15)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }
}

/// A titled part inside a modal (web `ProviderModalSection`, now a `FormBlock`): the hue chip
/// with its icon, the title in Fredoka 20, the answers, and a 2 pt dashed rule before the next
/// part. `question` gives it that question's colour and icon; an older `tint` maps to the nearest
/// hue (aqua → sky, butter → butter, pink → peach, the greys → grey), and an icon alone takes its
/// question's colour.
struct ModalSection<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String? = nil
    var tint: Color? = nil
    /// The red * after the title (a part the web marks required, "Why *").
    var required: Bool = false
    var question: FormQuestion? = nil
    @ViewBuilder let content: () -> Content

    init(title: String, subtitle: String? = nil, systemImage: String? = nil, tint: Color? = nil, required: Bool = false,
         question: FormQuestion? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.tint = tint
        self.required = required
        self.question = question
        self.content = content
    }

    private var hue: Hue {
        if let question { return question.hue }
        if let tint { return Hue.nearest(tint) }
        return FormQuestion.guess(icon: systemImage)?.hue ?? .sky
    }

    @Environment(\.inFormFlow) private var inFormFlow

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            FormBlock(question: question, hue: hue, title: title, hint: subtitle, systemImage: systemImage, required: required) {
                content()
            }
            // In a `FormFlow` the flow draws the rule between blocks; a second one would show.
            if !inFormFlow { StitchedDivider() }
        }
    }
}

/// Every plain yes/no (web `ProviderConfirmSheet`): a compact drawer with the
/// triangle, the question and what happens, the red action, and Cancel (or the
/// drawer's own words: "Keep it", "Not now") quiet under it.
/// Optionally a reason (money actions while the owner is away) or a word to
/// type before the action unlocks (`confirmWord`, web "Enter DELETE to continue").
struct ConfirmSheet: View {
    let title: String
    var message: String? = nil
    var confirmTitle: String
    var destructive: Bool = false
    /// Ask for a reason; `reasonRequired` refuses an empty one.
    var askReason: Bool = false
    var reasonRequired: Bool = false
    var reasonLabel: String = L("Reason")
    var cancelTitle: String = L("Cancel")
    /// The icon and its colour: the pink triangle unless the drawer says otherwise.
    var accent: ModalAccent = .pink
    var icon: String = "triangle-alert"
    var confirmIcon: String? = nil
    /// A word to type before the action unlocks.
    var confirmWord: String? = nil
    var confirmHint: String? = nil
    /// One line under the action saying what it does.
    var confirmNote: String? = nil
    let action: (String?) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var typed = ""
    @State private var working = false
    @StateObject private var form = FormState()

    private var typedMatches: Bool {
        guard let confirmWord else { return true }
        return typed.trimmingCharacters(in: .whitespaces).uppercased() == confirmWord.uppercased()
    }

    var body: some View {
        ProviderModal(title: title, subtitle: message, systemImage: icon, accent: accent, isDirty: !reason.isEmpty, form: form,
                      primaryTitle: confirmTitle, primaryVariant: destructive ? .destructive : .primary, isWorking: working,
                      cancelTitle: cancelTitle, primaryIcon: confirmIcon ?? (destructive ? "triangle-alert" : nil),
                      primaryDisabled: !typedMatches, primaryNote: confirmNote, showsBody: askReason || confirmWord != nil) {
            if askReason && reasonRequired {
                guard form.check([("reason", reason.nonEmpty == nil ? L("Write the reason.") : nil)]) else { return }
            }
            working = true
            Task {
                defer { working = false }
                do {
                    try await action(reason.nonEmpty)
                    dismiss()
                } catch {
                    form.apply(error, known: ["reason": "reason"])
                }
            }
        } content: {
            if askReason {
                PMTextField(reasonLabel, text: $reason, key: "reason", form: form, optional: !reasonRequired, multiline: true, required: reasonRequired)
            }
            if let confirmWord {
                VStack(alignment: .leading, spacing: 8) {
                    Text(LF("Enter %@ to continue", confirmWord)).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                    if let confirmHint { Text(confirmHint).font(Theme.text(14)).foregroundStyle(Theme.inkSoft) }
                    TextField(confirmWord, text: $typed)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .fieldChrome()
                }
            }
        }
        .modifier(ConfirmDetents(hasBody: askReason || confirmWord != nil))
    }
}

/// An immediate action, run only after the user confirms and the sheet closes.
struct QuickConfirmation: Identifiable {
    let id = UUID()
    let title: String
    var message: String? = nil
    var icon = "check"
    let action: @MainActor () -> Void
}

private struct QuickConfirmationSheet: ViewModifier {
    @Binding var pending: QuickConfirmation?
    @State private var confirmed: QuickConfirmation?

    func body(content: Content) -> some View {
        content.sheet(item: $pending, onDismiss: performConfirmed) { request in
            ConfirmSheet(title: request.title, message: request.message, confirmTitle: L("Confirm"),
                         accent: .aqua, icon: request.icon, confirmIcon: "check") { _ in
                confirmed = request
            }
        }
    }

    private func performConfirmed() {
        let action = confirmed?.action
        confirmed = nil
        action?()
    }
}

extension View {
    func quickConfirmation(_ pending: Binding<QuickConfirmation?>) -> some View {
        modifier(QuickConfirmationSheet(pending: pending))
    }
}

/// A confirm with a reason or a typed word takes room; a plain one fits itself (ProviderModal).
private struct ConfirmDetents: ViewModifier {
    let hasBody: Bool
    func body(content: Content) -> some View {
        if hasBody { content.presentationDetents([.medium, .large]) } else { content }
    }
}

/// The bottom inset a fitted sheet had last time (the home indicator's strip and the
/// floating card's margin), so the next one opens at its height straight away.
@MainActor enum SheetFit {
    static var lastInset: CGFloat = 0
}

/// A sheet with no body is as tall as its header and footer. iOS keeps a band under
/// a sheet's content (the home indicator, the floating card's margin): read at the
/// sheet's root, it is taken off the height asked for, and the content runs over it,
/// so what sits under the buttons is only their own 8 pt.
private struct FitsWithoutBody: ViewModifier {
    let fits: Bool
    let height: CGFloat
    @State private var inset: CGFloat = SheetFit.lastInset

    func body(content: Content) -> some View {
        if fits {
            GeometryReader { proxy in
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .onAppear { remember(proxy.safeAreaInsets.bottom) }
                    .onChange(of: proxy.safeAreaInsets.bottom) { _, value in remember(value) }
            }
            .presentationDetents(height > 0 ? [.height(max(height - inset, 60))] : [.medium])
        } else {
            content
        }
    }

    private func remember(_ value: CGFloat) {
        guard value > 0, abs(value - inset) > 0.5 else { return }
        inset = value
        SheetFit.lastInset = value
    }
}

private struct ModalAsPageKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// A `ProviderModal` shown as a pushed page (a booking, a record or the checkout opened
    /// from another screen): its header runs under the status bar and has no grab handle.
    var modalAsPage: Bool {
        get { self[ModalAsPageKey.self] }
        set { self[ModalAsPageKey.self] = newValue }
    }
}

/// "¿Descartar los cambios?" (web `ProviderConfirmModal` for discarding): a card in the middle of
/// the screen over everything, which goes dim and soft behind it (the owner, 15 Dec 2026: centred,
/// so it has all the attention, on iOS, Android and the web). The red "Discard" with a quiet
/// "Keep editing" under it. Keep editing, or a tap outside it, closes the card;
/// Discard closes the card and the sheet under it.
struct DiscardChangesDialog: View {
    let onKeep: () -> Void
    let onDiscard: () -> Void
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous) }

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).opacity(0.85)
                .overlay(Theme.inkStrong.opacity(0.28))
                .ignoresSafeArea()
                .opacity(shown ? 1 : 0)
                .onTapGesture { leave(onKeep) }
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                QuestionTitle(title: L("Discard the changes?"), message: L("What you wrote here won't be saved."), systemImage: "eraser", accent: .pink)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 20)
                VStack(spacing: 8) {
                    PMButton(L("Discard"), variant: .destructive, size: .sheet, fullWidth: true) { leave(onDiscard) }
                    PMButton(L("Keep editing"), variant: .ghost, size: .modal, fullWidth: true, tint: Theme.blue) { leave(onKeep) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .background(Theme.surface)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
            .shadow(color: Theme.navy.opacity(0.22), radius: 30, y: 14)
            .frame(maxWidth: 440)
            .padding(.horizontal, 20)
            .scaleEffect(shown || reduceMotion ? 1 : 0.94)
            .opacity(shown ? 1 : 0)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { leave(onKeep) }
        }
        .presentationBackground(.clear)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.78)) { shown = true }
        }
    }

    private func leave(_ then: @escaping () -> Void) {
        withAnimation(.easeOut(duration: 0.16)) { shown = false } completion: { then() }
    }
}

private struct DiscardQuestion: ViewModifier {
    @Binding var isPresented: Bool
    let onDiscard: () -> Void
    /// Follows `isPresented` without UIKit's slide up: the card shows itself, faded and grown in place.
    @State private var covering = false
    @State private var confirmedDiscard = false

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, value in quietly { covering = value } }
            .fullScreenCover(isPresented: $covering, onDismiss: {
                if confirmedDiscard {
                    confirmedDiscard = false
                    onDiscard()
                }
            }) {
                DiscardChangesDialog(
                    onKeep: { quietly { isPresented = false } },
                    onDiscard: {
                        confirmedDiscard = true
                        quietly { isPresented = false }
                    }
                )
            }
    }

    private func quietly(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}

extension View {
    /// "Discard the changes?" in the middle of the screen while `isPresented`; Discard runs `onDiscard`.
    func discardQuestion(isPresented: Binding<Bool>, onDiscard: @escaping () -> Void) -> some View {
        modifier(DiscardQuestion(isPresented: isPresented, onDiscard: onDiscard))
    }
}

/// Hears a swipe down that UIKit refused (`interactiveDismissDisabled`):
/// UIKit calls the presentation controller's delegate's
/// `presentationControllerDidAttemptToDismiss`. SwiftUI leaves that delegate
/// empty, so this one stands there for the life of the sheet.
private struct DismissAttemptReader: UIViewControllerRepresentable {
    let onAttempt: () -> Void

    func makeUIViewController(context: Context) -> Reader { Reader(onAttempt: onAttempt) }
    func updateUIViewController(_ reader: Reader, context: Context) {
        reader.onAttempt = onAttempt
        reader.install()
    }

    final class Reader: UIViewController {
        var onAttempt: () -> Void

        init(onAttempt: @escaping () -> Void) {
            self.onAttempt = onAttempt
            super.init(nibName: nil, bundle: nil)
            view.isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        /// The sheet's own controller: the nearest ancestor UIKit presented.
        private var sheetController: UIPresentationController? {
            var current: UIViewController? = self
            while let node = current {
                if node.presentingViewController != nil, node.parent == nil { return node.presentationController }
                current = node.parent
            }
            return presentationController
        }

        func install() {
            guard let controller = sheetController else { return }
            if let existing = objc_getAssociatedObject(controller, &Reader.proxyKey) as? Proxy {
                existing.attempted = { [weak self] in self?.onAttempt() }
                if controller.delegate !== existing { existing.original = controller.delegate; controller.delegate = existing }
                return
            }
            let next = Proxy(original: controller.delegate) { [weak self] in self?.onAttempt() }
            objc_setAssociatedObject(controller, &Reader.proxyKey, next, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            controller.delegate = next
        }

        nonisolated(unsafe) static var proxyKey: UInt8 = 0
    }

    final class Proxy: NSObject, UIAdaptivePresentationControllerDelegate {
        weak var original: UIAdaptivePresentationControllerDelegate?
        var attempted: () -> Void

        init(original: UIAdaptivePresentationControllerDelegate?, attempted: @escaping () -> Void) {
            self.original = original
            self.attempted = attempted
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            attempted()
            original?.presentationControllerDidAttemptToDismiss?(presentationController)
        }

        override func responds(to aSelector: Selector!) -> Bool {
            super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
        }

        override func forwardingTarget(for aSelector: Selector!) -> Any? {
            original?.responds(to: aSelector) == true ? original : super.forwardingTarget(for: aSelector)
        }
    }
}
