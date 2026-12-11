import SwiftUI

/// Sign in, under the horizon. Creating an account and resetting a password
/// happen on the web (the same accounts as journal.giantcola.app).
struct SignInView: View {
    @Environment(Session.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var email = ""
    @State private var password = ""
    @State private var problem: String?
    @State private var working = false
    @FocusState private var field: Field?

    enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 150)
                Text("Journal")
                    .font(.serif(40, weight: .light))
                    .foregroundStyle(Color.ink)
                Text("A quiet place to write, one question at a time.")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(Color.soft)
                    .padding(.top, 8)

                VStack(spacing: 0) {
                    TextField("Email", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($field, equals: .email)
                        .onSubmit { field = .password }
                        .accessibilityIdentifier("email")
                        .padding(.horizontal, 18)
                        .frame(height: 54)
                    Divider().overlay(Color.line)
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($field, equals: .password)
                        .onSubmit { Task { await signIn() } }
                        .accessibilityIdentifier("password")
                        .padding(.horizontal, 18)
                        .frame(height: 54)
                }
                .font(.system(size: 17))
                .cardSurface(radius: 22)
                .padding(.top, 40)

                if let problem {
                    Text(problem)
                        .font(.system(size: 15))
                        .foregroundStyle(Color.rose)
                        .padding(.top, 14)
                        .accessibilityIdentifier("sign-in-problem")
                }

                Button {
                    Task { await signIn() }
                } label: {
                    Group {
                        if working { ProgressView() } else { Text("Sign in") }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Color.sage)
                .controlSize(.extraLarge)
                .disabled(email.isEmpty || password.isEmpty || working)
                .accessibilityIdentifier("submit")
                .padding(.top, 24)

                HStack {
                    Button("Forgot your password?") { openURL(AppEnvironment.webURL("/users/password/new")) }
                    Spacer()
                    Button("Create an account") { openURL(AppEnvironment.webURL("/users/sign_up")) }
                }
                .font(.system(size: 15))
                .padding(.top, 20)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
            // A short form reads best narrow, centred on wide screens.
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(alignment: .top) { HorizonView(height: 560).ignoresSafeArea(edges: [.top, .horizontal]) }
        .background(Color.base.ignoresSafeArea())
    }

    private func signIn() async {
        guard !email.isEmpty, !password.isEmpty, !working else { return }
        working = true
        problem = await session.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
        working = false
    }
}
