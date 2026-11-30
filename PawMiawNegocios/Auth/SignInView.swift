//
//  SignInView.swift
//  PawMiawNegocios
//
//  The signed-out screens: sign in, a new account, the code its email gets, and a link for a
//  new password. One PawMiaw account serves this app and the family app. What they are made
//  of is in AuthViews.swift; Apple and Google in SocialSignIn.swift.
//

import SwiftUI

struct SignInView: View {
    private enum Screen: Equatable {
        case signIn, signUp, verify, forgot, sent
    }

    private enum Field: Hashable { case name, email, password }

    @EnvironmentObject private var session: SessionStore
    @StateObject private var form = FormState()
    @State private var screen: Screen = .signIn
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var working = false
    @State private var resending = false
    @State private var socialWorking: SessionStore.SocialProvider?
    @State private var apple = AppleSignIn()
    /// When another code can be asked for.
    @State private var resendAt: Date?
    /// A refused sign-in may be an email never confirmed: the server doesn't say which.
    @State private var refused = false
    /// Where the code screen goes back to.
    @State private var verifyFrom: Screen = .signUp
    @FocusState private var focus: Field?

    private var mail: String { email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    var body: some View {
        FormScroll(form: form) {
            AuthScaffold(screen: "\(screen)", back: back) {
                switch screen {
                case .signIn: signInForm
                case .signUp: signUpForm
                case .verify: verifyForm
                case .forgot: forgotForm
                case .sent: sentNote
                }
            }
        }
        .disabled(working)
        .background(Theme.surface.ignoresSafeArea())
    }

    private var back: (() -> Void)? {
        switch screen {
        case .signIn: nil
        case .signUp, .forgot, .sent: { go(.signIn) }
        case .verify: { go(verifyFrom) }
        }
    }

    private func go(_ next: Screen) {
        focus = nil
        form.errors = [:]
        refused = false
        code = ""
        guard screen == .signIn || screen == .signUp, next != .verify, !password.isEmpty else {
            withAnimation(.easeInOut(duration: 0.28)) { screen = next }
            return
        }
        // Emptied first, then left: a password field that goes away with words in it makes iOS
        // offer to save them, even a password just refused. (The code's screen still needs it.)
        password = ""
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(.easeInOut(duration: 0.28)) { screen = next }
        }
    }

    // MARK: The screens

    private var emailField: some View {
        AuthField(label: L("Email"), icon: "mail", kind: .email, text: $email, key: "email", form: form,
                  prompt: L("name@business.com"), submit: screen == .forgot ? .send : .next) {
            if screen == .forgot { sendLink() } else { focus = .password }
        }
        .focused($focus, equals: .email)
    }

    private var signInForm: some View {
        VStack(alignment: .leading, spacing: 20) {
            social
            emailField
            VStack(alignment: .trailing, spacing: 4) {
                AuthField(label: L("Password"), icon: "lock-keyhole", kind: .password, text: $password, key: "password", form: form, submit: .go) { signIn() }
                    .focused($focus, equals: .password)
                PMButton(L("Forgot your password?"), variant: .link) { go(.forgot) }
            }
            PMButton(L("Sign in"), fullWidth: true, isWorking: working) { signIn() }
            if refused {
                NoticeCard(tone: .info, title: L("Haven't confirmed your email yet?"), icon: "mail-check") {
                    PMButton(L("Send me a code"), variant: .outline, size: .compact, isWorking: resending) { confirmEmail() }
                }
            }
            AuthSwitch(text: L("New to PawMiaw?"), action: L("Create account")) { go(.signUp) }
            AuthTerms()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Sign in"))
    }

    private var signUpForm: some View {
        VStack(alignment: .leading, spacing: 18) {
            social
            AuthField(label: L("Full name"), icon: "user-round", kind: .name, text: $name, key: "name", form: form, prompt: L("Your name@placeholder")) { focus = .email }
                .focused($focus, equals: .name)
            emailField
            AuthField(label: L("Password"), icon: "lock-keyhole", kind: .password, text: $password, key: "password", form: form,
                      hint: L("At least 8 characters"), submit: .go) { signUp() }
                .focused($focus, equals: .password)
            PMButton(L("Create account"), fullWidth: true, isWorking: working) { signUp() }
                .padding(.top, 4)
            AuthTerms()
            AuthSwitch(text: L("Already have an account?"), action: L("Sign in")) { go(.signIn) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Create account"))
    }

    @ViewBuilder private var social: some View {
        if AuthSocialButtons.any { AuthSocialButtons(working: socialWorking) { signIn(with: $0) } }
    }

    private var verifyForm: some View {
        VStack(alignment: .leading, spacing: 20) {
            AuthTitle(title: L("Check your email"), text: LF("Enter the 6-digit code sent to %@.", mail))
            AuthCodeField(code: $code, form: form) { verify() }
            PMButton(L("Confirm and continue"), fullWidth: true, isWorking: working) { verify() }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = Int((resendAt ?? .distantPast).timeIntervalSince(context.date).rounded(.up))
                PMButton(left > 0 ? LF("Resend code in %ds", left) : L("Resend code"), variant: .outline, fullWidth: true, isWorking: resending) {
                    Task { _ = await resend() }
                }
                .disabled(left > 0 || resending)
            }
            // The server answers a taken email the same way and sends it no code: the way in is here.
            VStack(spacing: 4) {
                Text(L("Didn't get it? Check your spam folder."))
                    .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                AuthSwitch(text: L("Already have an account?"), action: L("Sign in")) { go(.signIn) }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var forgotForm: some View {
        VStack(alignment: .leading, spacing: 20) {
            AuthTitle(title: L("Reset your password"), text: L("We'll email you a link to choose a new one. It works for 1 hour."))
            emailField
            PMButton(L("Send link"), fullWidth: true, isWorking: working) { sendLink() }
        }
    }

    private var sentNote: some View {
        VStack(alignment: .leading, spacing: 20) {
            AuthTitle(title: L("Check your email"), text: LF("If %@ has an account, the link to choose a new password is on its way. Check your spam folder too.", mail))
            PMButton(L("Back to sign in"), fullWidth: true) { go(.signIn) }
            PMButton(L("Use a different email"), variant: .outline, fullWidth: true) { go(.forgot) }
        }
    }

    // MARK: What they do

    private var emailProblem: String? {
        if mail.isEmpty { return L("Write your email.") }
        return mail.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) == nil ? L("This email doesn't look right.") : nil
    }

    /// One thing at a time: the button, the keyboard's and the sixth digit all start the same work.
    private func run(_ work: @escaping () async -> Void) {
        guard !working else { return }
        working = true
        focus = nil
        Task {
            await work()
            working = false
        }
    }

    private func signIn() {
        guard form.check([
            ("email", emailProblem),
            ("password", password.isEmpty ? L("Write your password.") : nil),
        ]) else { return }
        refused = false
        run {
            do {
                try await session.signIn(email: mail, password: password)
            } catch let error as APIError where error.status == 401 {
                form.errors = ["password": L("Invalid email or password.")]
                Toast.error(L("Invalid email or password."))
                withAnimation { refused = true }
            } catch {
                form.apply(error, known: ["email": "email", "password": "password"])
            }
        }
    }

    private func signIn(with provider: SessionStore.SocialProvider) {
        guard provider == .apple ? SocialSignIn.appleReady : SocialSignIn.googleReady else {
            Toast.error(provider == .apple ? L("Sign in with Apple isn't set up for this app yet.") : L("Google sign-in isn't set up for this app yet."))
            return
        }
        form.errors = [:]
        run {
            socialWorking = provider
            defer { socialWorking = nil }
            do {
                switch provider {
                case .apple:
                    guard let answer = try await apple.start() else { return }
                    try await session.signIn(with: .apple, token: answer.token, nonce: answer.nonce, name: answer.name)
                case .google:
                    guard let token = try await SocialSignIn.google() else { return }
                    try await session.signIn(with: .google, token: token)
                }
            } catch let error as APIError {
                Toast.error(error)
            } catch {
                Toast.error(SocialSignIn.failure)
            }
        }
    }

    private func signUp() {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard form.check([
            ("name", typed.isEmpty ? L("Write your name.") : nil),
            ("email", emailProblem),
            ("password", password.count < 8 ? L("Password must be at least 8 characters.") : nil),
        ]) else { return }
        run {
            do {
                try await session.signUp(name: typed, email: mail, password: password)
                verifyFrom = .signUp
                resendAt = Date().addingTimeInterval(30)
                go(.verify)
            } catch let error as APIError where error.code == "PASSWORD_COMPROMISED" {
                _ = form.check([("password", error.message)])
            } catch {
                form.apply(error, known: ["name": "name", "email": "email", "password": "password"])
            }
        }
    }

    private func verify() {
        guard form.check([("code", code.count == 6 ? nil : L("Enter the 6 digits."))]) else { return }
        run {
            do {
                try await session.verifyEmail(mail, code: code)
            } catch let error as APIError where error.code == "INVALID_VERIFICATION_CODE" {
                code = ""
                _ = form.check([("code", L("That code isn't right or has expired. Ask for a new one."))])
                return
            } catch {
                Toast.error(error)
                return
            }
            do {
                try await session.signIn(email: mail, password: password)
            } catch let error as APIError where error.status == 401 {
                // Confirmed, but this isn't the account's password (the email had one already).
                password = ""
                go(.signIn)
                Toast.show(L("Email confirmed. Sign in with your password."))
            } catch {
                // Confirmed; only the sign-in didn't get through.
                go(.signIn)
                Toast.error(error)
            }
        }
    }

    private func resend() async -> Bool {
        guard !resending else { return false }
        resending = true
        defer { resending = false }
        do {
            try await session.resendCode(to: mail)
            code = ""
            form.clear("code")
            resendAt = Date().addingTimeInterval(30)
            Toast.show(L("If this email is waiting to be confirmed, a new code is on its way."))
            return true
        } catch {
            resendAt = Date().addingTimeInterval(60)
            Toast.error(error)
            return false
        }
    }

    /// From a refused sign-in: a code for an email that was never confirmed.
    private func confirmEmail() {
        guard form.check([("email", emailProblem)]) else { return }
        let asked = mail
        Task {
            // Still here, with the same email: someone who moved on isn't brought back.
            guard await resend(), screen == .signIn, mail == asked else { return }
            verifyFrom = .signIn
            go(.verify)
        }
    }

    private func sendLink() {
        guard form.check([("email", emailProblem)]) else { return }
        run {
            do {
                try await session.requestPasswordReset(email: mail)
                go(.sent)
            } catch {
                form.apply(error, known: ["email": "email"])
            }
        }
    }
}
