//
//  AuthViews.swift
//  PawMiawNegocios
//
//  What the signed-out screens are made of: the PAW Blue header with the doctor corgi
//  (beside the form on a wide screen), the white sheet over it, the fields, the six
//  boxes of the email code, and what is agreed to.
//

import SwiftUI

/// The header (or the panel) and the form's sheet. The screens change inside the sheet.
struct AuthScaffold<Content: View>: View {
    let screen: String
    let back: (() -> Void)?
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= 760 {
                HStack(spacing: 0) {
                    AuthPanel(short: proxy.size.height < 700)
                        .frame(width: proxy.size.width * 0.44)
                        .ignoresSafeArea()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            if let back { AuthBackButton(tint: Theme.inkStrong, action: back) }
                            form
                        }
                        .frame(maxWidth: 440)
                        .padding(32)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: proxy.size.height)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
                .background(Theme.surface.ignoresSafeArea())
                .overlay(alignment: .topTrailing) { AuthLanguageMenu(tint: Theme.inkStrong).padding(20) }
            } else {
                phone(proxy)
            }
        }
    }

    private func phone(_ proxy: GeometryProxy) -> some View {
        ScrollViewReader { reader in
            phonePage(proxy)
                // Every step opens on its logo, however far down its button was.
                .onChange(of: screen) { _, _ in reader.scrollTo("auth.top", anchor: .top) }
        }
    }

    private func phonePage(_ proxy: GeometryProxy) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                AuthHero()
                    .id("auth.top")
                    .overlay(alignment: .top) {
                        HStack {
                            if let back { AuthBackButton(tint: .white, action: back) }
                            Spacer()
                            AuthLanguageMenu(tint: .white)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                    }
                form
                    .padding(.horizontal, 24)
                    .padding(.top, 28)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                    // The sheet always reaches the bottom of the screen.
                    .frame(minHeight: max(0, proxy.size.height - AuthHero.height), alignment: .top)
                    .background(sheet.fill(Theme.surface))
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        // Blue above (a pull down), the sheet's own colour below (the home indicator, the keyboard).
        // Behind the status bar too, so no shape is cut at its edge.
        .background(alignment: .top) {
            VStack(spacing: 0) {
                AuthShapes().frame(height: AuthHero.height + proxy.safeAreaInsets.top + 60)
                Theme.surface
            }
            .ignoresSafeArea()
        }
        // The same header over the status bar: what scrolls up never shows under the clock.
        .overlay(alignment: .top) {
            AuthShapes().frame(height: AuthHero.height + proxy.safeAreaInsets.top + 60)
                .frame(height: proxy.safeAreaInsets.top, alignment: .top)
                .clipped()
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private var sheet: some Shape { UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous) }

    private var form: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(screen)
            .transition(.opacity)
    }
}

// MARK: - The header

struct AuthHero: View {
    /// The same on every step, so only the sheet changes.
    static let height: CGFloat = 262
    /// The doctor corgi's own blues (its picture's corners), so it stands on the header.
    static let sky = LinearGradient(colors: [Color(red: 4 / 255, green: 128 / 255, blue: 250 / 255), Color(red: 1 / 255, green: 92 / 255, blue: 232 / 255)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        VStack(spacing: 4) {
            AuthCorgi(size: 158)
            AuthBrand(height: 42)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height, alignment: .bottom)
    }
}

/// The PawMiaw logo and whose app this is. On blue the logo wears a white edge, like a sticker:
/// its own blue can be read, its colours stay, and the paw in the A is white.
struct AuthBrand: View {
    let height: CGFloat
    var alignment: HorizontalAlignment = .center

    var body: some View {
        VStack(alignment: alignment, spacing: 6) {
            ZStack {
                ForEach(0..<16, id: \.self) { step in
                    let angle = Double(step) / 16 * 2 * .pi
                    Image("Wordmark").renderingMode(.template).resizable().scaledToFit()
                        .foregroundStyle(.white)
                        .offset(x: cos(angle) * height * 0.07, y: sin(angle) * height * 0.07)
                }
                Image("Wordmark").resizable().scaledToFit()
            }
            .frame(height: height)
            // Room for the edge, which is drawn outside the logo's own frame.
            .padding(height * 0.12)
            .drawingGroup()
            .padding(-height * 0.12)
            Text(L("Business@brand")).font(.brandHeading(height * 0.5, relativeTo: .title2)).foregroundStyle(.white)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("PawMiaw Business"))
        .accessibilityAddTraits(.isHeader)
    }
}

/// The app's doctor corgi without its square: the picture's blue fades into the header's.
struct AuthCorgi: View {
    let size: CGFloat

    var body: some View {
        Image("BusinessMark").resizable().scaledToFit()
            .frame(width: size, height: size)
            .mask {
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .padding(size * 0.035)
                    .blur(radius: size * 0.03)
            }
            .accessibilityHidden(true)
    }
}

/// The brand's pebbles and a paw, faint on the blue.
struct AuthShapes: View {
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack {
                AuthHero.sky
                // White over the blue: a warm colour see-through on it turns grey. The warm ones are solid, and small.
                Circle().fill(.white.opacity(0.08)).frame(width: 230).position(x: w * 0.03, y: h * 0.12)
                Circle().fill(.white.opacity(0.07)).frame(width: 150).position(x: w * 0.99, y: h * 0.7)
                Glyph("paw-print", size: 84).foregroundStyle(.white.opacity(0.1)).rotationEffect(.degrees(-20)).position(x: w * 0.12, y: h * 0.66)
                Circle().fill(Theme.lime).frame(width: 12).position(x: w * 0.8, y: h * 0.42)
                Circle().fill(Theme.mango).frame(width: 8).position(x: w * 0.86, y: h * 0.52)
                Circle().fill(Theme.aqua).frame(width: 10).position(x: w * 0.2, y: h * 0.36)
            }
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

/// A wide screen's left side: who it is for and what it does.
private struct AuthPanel: View {
    let short: Bool

    private var points: [(icon: String, text: String)] {
        [("calendar-days", L("Your whole day, for the whole team")),
         ("stethoscope", L("Every patient's record in one place")),
         ("hand-coins", L("Charges, stock and the cash register"))]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: short ? 14 : 22) {
            Spacer(minLength: 0)
            AuthCorgi(size: short ? 150 : 250)
            AuthBrand(height: short ? 42 : 56, alignment: .leading)
            if !short {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(points, id: \.icon) { point in
                        HStack(spacing: 12) {
                            Glyph(point.icon, size: 20)
                                .frame(width: 40, height: 40)
                                .background(.white.opacity(0.16), in: Circle())
                            Text(point.text).font(Theme.text(17, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(.white)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 44)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background { AuthShapes() }
    }
}

private struct AuthBackButton: View {
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Glyph("arrow-left", size: 20).foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(tint.opacity(0.14), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Back"))
    }
}

/// Spanish or English before there is an account to say it.
private struct AuthLanguageMenu: View {
    let tint: Color
    @ObservedObject private var localization = LocalizationManager.shared

    var body: some View {
        Menu {
            ForEach(AppLanguage.allCases) { language in
                Button { localization.setLanguage(language) } label: {
                    if language == localization.currentLanguage { GlyphLabel(language.displayName, icon: "check") } else { Text(language.displayName) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Glyph("globe", size: 16)
                Text(localization.currentLanguage.rawValue.uppercased()).font(Theme.text(14, weight: .bold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(tint.opacity(0.14), in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityLabel("\(L("Language")): \(localization.currentLanguage.displayName)")
    }
}

// MARK: - The form's parts

struct AuthTitle: View {
    let title: String
    var text: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.brandHeading(28, relativeTo: .title)).foregroundStyle(Theme.inkStrong)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let text {
                Text(text).font(Theme.text(16)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A field with its icon; a password can be shown.
struct AuthField: View {
    enum Kind { case name, email, password }

    let label: String
    let icon: String
    let kind: Kind
    @Binding var text: String
    let key: String
    let form: FormState
    var prompt = ""
    var hint: String? = nil
    var submit: SubmitLabel = .next
    let onSubmit: () -> Void
    @State private var shown = false
    private enum Password: Hashable { case hidden, shown }
    @FocusState private var typing: Password?

    private var isPassword: Bool { kind == .password }

    /// The password in plain words, only while it is shown: unseen, that field is empty, so
    /// nothing that reads the screen (an accessibility tool, a test) finds it there.
    private var readable: Binding<String> {
        Binding(get: { shown ? text : "" }, set: { if shown { text = $0 } })
    }

    /// The keyboard stays with whichever is seen.
    private func toggle() {
        let wasTyping = typing != nil
        shown.toggle()
        guard wasTyping else { return }
        let next: Password = shown ? .shown : .hidden
        Task { typing = next }
    }

    private var content: UITextContentType {
        switch kind {
        case .name: .name
        case .email: .username
        // Never `.newPassword`: with it only the last letter typed stayed (the family app doesn't use it either).
        case .password: .password
        }
    }

    var body: some View {
        // Every sign-in and sign-up field is needed: the name above the box carries the red *.
        FormField(label: label, key: key, hint: hint, form: form, required: true) {
            HStack(spacing: 10) {
                Glyph(icon, size: 18).foregroundStyle(Theme.inkSoft).accessibilityHidden(true)
                Group {
                    if isPassword {
                        // Both stay, one seen: taking the hidden one away made iOS think the sign-in
                        // was done, and ask to save a password that wasn't one yet.
                        ZStack {
                            SecureField(prompt, text: $text)
                                .textContentType(content)
                                .focused($typing, equals: .hidden)
                                .disabled(shown).opacity(shown ? 0 : 1).accessibilityHidden(shown)
                            TextField(prompt, text: readable)
                                .focused($typing, equals: .shown)
                                .disabled(!shown).opacity(shown ? 1 : 0).accessibilityHidden(!shown)
                        }
                    } else {
                        TextField(prompt, text: $text).textContentType(content)
                    }
                }
                .keyboardType(kind == .email ? .emailAddress : .default)
                .textInputAutocapitalization(kind == .name ? .words : .never)
                .autocorrectionDisabled()
                .submitLabel(submit)
                .onSubmit(onSubmit)
                .accessibilityLabel(label)
                .frame(minHeight: 36)
                if isPassword {
                    Button { toggle() } label: {
                        Glyph(shown ? "eye-off" : "eye", size: 18).foregroundStyle(Theme.inkSoft)
                            .frame(width: 44, height: 36).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, -12)
                    .accessibilityLabel(shown ? L("Hide password") : L("Show password"))
                }
            }
            .fieldChrome(invalid: form.error(key) != nil)
        }
        .onChange(of: text) { _, _ in form.clear(key) }
    }
}

/// The email's six digits, one box each, over one real field (so the code can be pasted or
/// filled from the keyboard, and VoiceOver reads a single field).
struct AuthCodeField: View {
    @Binding var code: String
    let form: FormState
    let onComplete: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let error = form.error("code")
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                HStack(spacing: 8) {
                    ForEach(0..<6, id: \.self) { index in box(index, invalid: error != nil) }
                }
                .accessibilityHidden(true)
                TextField("", text: Binding(get: { code }, set: { typed in
                    let digits = String(typed.filter { $0.isASCII && $0.isNumber }.prefix(6))
                    guard digits != code else { return }
                    code = digits
                    form.clear("code")
                    if digits.count == 6 { onComplete() }
                }))
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($focused)
                .foregroundStyle(.clear)
                .tint(.clear)
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(Rectangle())
                .accessibilityLabel(L("Six-digit email code"))
            }
            if let error { Text(error).font(Theme.text(12, weight: .medium)).foregroundStyle(Theme.coral) }
        }
        .id("code")
        .onAppear { focused = true }
        // A wrong code empties the boxes: ready for the next one once the check is over.
        .onChange(of: isEnabled) { _, enabled in if enabled && form.error("code") != nil { focused = true } }
    }

    private func box(_ index: Int, invalid: Bool) -> some View {
        let digits = Array(code)
        let current = focused && index == min(digits.count, 5)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Text(index < digits.count ? String(digits[index]) : "")
            .font(.brandHeading(26, relativeTo: .title)).foregroundStyle(Theme.inkStrong)
            .frame(maxWidth: 60, minHeight: 60)
            .frame(maxWidth: .infinity)
            .background(Theme.inputFill, in: shape)
            .overlay(shape.strokeBorder(invalid ? Theme.coral : current ? Theme.blue : Theme.borderSoft, lineWidth: Theme.borderWidth))
            .animation(.easeOut(duration: 0.15), value: current)
    }
}

/// "New here? Create your account": the way to the other screen.
struct AuthSwitch: View {
    let text: String
    let action: String
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
            PMButton(action, variant: .link, action: onTap)
        }
        .frame(maxWidth: .infinity)
    }
}

/// What is agreed to, in one line (owner, 29 Nov 2026): the age and the news emails are in the
/// documents it links to.
struct AuthTerms: View {
    var body: some View {
        let terms = APIConfig.webOrigin.appendingPathComponent("terms").absoluteString
        let privacy = APIConfig.webOrigin.appendingPathComponent("privacy").absoluteString
        Text(.init(LF("By continuing, you accept the [Terms](%@) and [Privacy](%@).", terms, privacy)))
            .font(Theme.text(12))
            .foregroundStyle(Theme.inkSoft)
            .tint(Theme.blueText)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }
}
