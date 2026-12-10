//
//  SocialSignIn.swift
//  PawMiawNegocios
//
//  Apple and Google, as in the family app: each gives a signed token that the server checks.
//  Each needs this app's own setup before it works (PORTING.md, "Apple and Google"). Until then
//  its button isn't in a release build; a debug build shows it and says what is missing.
//

import AuthenticationServices
import CryptoKit
import GoogleSignIn
import SwiftUI

enum SocialSignIn {
    private static func setting(_ key: String) -> String {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    static var appleReady: Bool { setting("PawMiawAppleSignIn") == "YES" }
    /// The SDK stops the app without its client id and its return address: never called without them.
    static var googleReady: Bool {
        let client = setting("GIDClientID")
        guard client.hasSuffix(".apps.googleusercontent.com"), !setting("GIDServerClientID").isEmpty else { return false }
        let back = client.split(separator: ".").reversed().joined(separator: ".")
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        return types.contains { ($0["CFBundleURLSchemes"] as? [String])?.contains(back) == true }
    }

    static func shows(ready: Bool) -> Bool {
        #if DEBUG
        true
        #else
        ready
        #endif
    }

    static func handle(_ url: URL) -> Bool { googleReady && GIDSignIn.sharedInstance.handle(url) }

    static var window: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.windows ?? []
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }

    /// Google's token; nil when the person closed its page.
    static func google() async throws -> String? {
        guard var top = window?.rootViewController else { throw failure }
        while let next = top.presentedViewController { top = next }
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: top)
            guard let token = result.user.idToken?.tokenString else { throw failure }
            return token
        } catch let error as GIDSignInError where error.code == .canceled {
            return nil
        }
    }

    static var failure: APIError { APIError(status: 500, message: L("That sign-in didn't work. Try again."), code: nil, fields: [:]) }
}

/// One "Sign in with Apple": kept alive until Apple answers.
final class AppleSignIn: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    struct Answer {
        let token: String
        /// The same hash Apple puts in the token: the server compares the two as they are.
        let nonce: String
        let name: String?
    }

    private var waiting: CheckedContinuation<Answer?, Error>?
    private var nonce = ""

    /// Nil when the person closed Apple's sheet.
    func start() async throws -> Answer? {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw SocialSignIn.failure }
        nonce = SHA256.hash(data: Data(bytes)).map { String(format: "%02x", $0) }.joined()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = nonce
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        return try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            controller.performRequests()
        }
    }

    private func finish(_ result: Result<Answer?, Error>) {
        waiting?.resume(with: result)
        waiting = nil
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        SocialSignIn.window ?? ASPresentationAnchor()
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let data = credential.identityToken, let token = String(data: data, encoding: .utf8) else {
            return finish(.failure(SocialSignIn.failure))
        }
        let name = credential.fullName.map { PersonNameComponentsFormatter().string(from: $0) }
        finish(.success(Answer(token: token, nonce: nonce, name: name)))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        switch (error as? ASAuthorizationError)?.code {
        case .canceled: finish(.success(nil))
        // Also what a device with no Apple account answers.
        case .unknown: finish(.failure(APIError(status: 500, message: L("Sign in with Apple did not finish. Check that you are signed in to iCloud, then try again."), code: nil, fields: [:])))
        default: finish(.failure(SocialSignIn.failure))
        }
    }
}

/// "Continue with Apple" and "Continue with Google", the app's buttons in each one's own look
/// (Apple's rules: black or white only, its mark as big as the words).
struct AuthSocialButtons: View {
    let working: SessionStore.SocialProvider?
    let onTap: (SessionStore.SocialProvider) -> Void
    @Environment(\.colorScheme) private var scheme

    static var any: Bool { SocialSignIn.shows(ready: SocialSignIn.appleReady) || SocialSignIn.shows(ready: SocialSignIn.googleReady) }

    var body: some View {
        VStack(spacing: 12) {
            if SocialSignIn.shows(ready: SocialSignIn.appleReady) {
                button(.apple, L("Continue with Apple"), ink: scheme == .dark ? .black : .white, fill: scheme == .dark ? .white : .black, edge: .clear) {
                    Image(systemName: "applelogo").font(.system(size: 18, weight: .medium))
                }
            }
            if SocialSignIn.shows(ready: SocialSignIn.googleReady) {
                button(.google, L("Continue with Google"), ink: Theme.inkStrong, fill: Theme.surface, edge: Theme.borderStrong) {
                    Image("GoogleLogo").renderingMode(.original).resizable().scaledToFit().frame(width: 20, height: 20)
                }
            }
            HStack(spacing: 12) {
                Rectangle().fill(Theme.borderSoft).frame(height: 1)
                Text(L("or@divider")).font(Theme.text(13, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                Rectangle().fill(Theme.borderSoft).frame(height: 1)
            }
            .padding(.top, 2)
        }
    }

    private func button<Mark: View>(_ provider: SessionStore.SocialProvider, _ title: String, ink: Color, fill: Color, edge: Color, @ViewBuilder mark: () -> Mark) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .circular)
        return Button { onTap(provider) } label: {
            ZStack {
                HStack(spacing: 10) {
                    mark()
                    Text(title).font(.system(size: 17, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .opacity(working == provider ? 0 : 1)
                if working == provider { ProgressView().tint(ink) }
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(edge, lineWidth: Theme.borderWidth))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}
