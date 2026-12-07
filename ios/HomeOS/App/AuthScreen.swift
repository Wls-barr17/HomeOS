import SwiftUI
import HomeOSKit

/// Sign in / create account (port of Android's AuthScreen) with a staggered entrance.
struct AuthScreen: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var registering = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var showPassword = false
    @State private var localError: String?
    @State private var logoIn = false
    @State private var submitTick = 0

    private var cloud: Bool { app.container.auth.usesCloud }
    private var error: String? { localError ?? app.authError }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                logo
                HStack {
                    Text("HomeOS")
                        .font(.largeTitle.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityIdentifier("auth.title")
                    Spacer()
                    LanguagePicker()
                }
                .staggeredAppear(1)

                Text(registering ? tr("Crea tu cuenta", "Create your account")
                                 : tr("Centraliza, organiza y automatiza tu hogar.", "Organize, track and automate your home in one place."))
                    .font(.title3.weight(.medium))
                    .foregroundStyle(palette.textMuted)
                    .contentTransition(.opacity)
                    .staggeredAppear(2)

                if registering {
                    TextInput(tr("Nombre", "Name"), text: $name, identifier: "auth.name")
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                TextInput(tr("Correo electrónico", "Email"), text: $email, keyboard: .emailAddress, identifier: "auth.email")
                    .staggeredAppear(3)
                passwordField.staggeredAppear(4)
                if registering {
                    FieldBox(tr("Confirmar contraseña", "Confirm password")) {
                        SecureField("", text: $confirmation)
                            .textContentType(.newPassword)
                            .accessibilityIdentifier("auth.confirm")
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let error {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(palette.error)
                        .transition(.rise)
                        .accessibilityIdentifier("auth.error")
                }

                submitButton.staggeredAppear(5)

                Button {
                    Motion.animate {
                        registering.toggle()
                        localError = nil
                        app.authError = nil
                    }
                } label: {
                    Text(registering ? tr("Ya tengo una cuenta · Iniciar sesión", "Already have an account? Sign in")
                                     : tr("Crear una cuenta nueva", "Create a new account"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 40)
                }
                .accessibilityIdentifier("auth.toggle")
                .staggeredAppear(6)

                if cloud && !registering {
                    Button(tr("Olvidé mi contraseña", "Forgot password?")) { app.resetPassword(email: email) }
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                        .disabled(app.working)
                }

                Text(cloud
                     ? tr("Tu cuenta usa Firebase. Los datos se guardan en el teléfono y se sincronizan con tu hogar en la nube.",
                          "Your account uses Firebase. Data is saved on your phone and synced with your household in the cloud.")
                     : tr("Modo local: tu cuenta y tus datos se guardan solo en este dispositivo.",
                          "Local mode: your account and data are stored only on this device."))
                    .font(.footnote)
                    .foregroundStyle(palette.textMuted)
                    .staggeredAppear(7)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
            .motion(value: registering)
            .motion(value: error)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(palette.background.ignoresSafeArea())
        .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
    }

    private var logo: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(palette.accentContainer)
            .frame(width: 64, height: 64)
            .overlay {
                Image(systemName: "house.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .symbolEffect(.bounce, value: logoIn)
            }
            .scaleEffect(logoIn || reduceMotion ? 1 : 0.6)
            .rotationEffect(.degrees(logoIn || reduceMotion ? 0 : -12))
            .opacity(logoIn ? 1 : 0)
            .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.15) : Motion.pop) { logoIn = true } }
            .accessibilityHidden(true)
    }

    private var passwordField: some View {
        FieldBox(tr("Contraseña", "Password")) {
            Group {
                if showPassword {
                    TextField("", text: $password)
                } else {
                    SecureField("", text: $password)
                }
            }
            .textContentType(registering ? .newPassword : .password)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityLabel(tr("Contraseña", "Password"))
            .accessibilityIdentifier("auth.password")
            Button(showPassword ? tr("Ocultar", "Hide") : tr("Ver", "Show")) { showPassword.toggle() }
                .font(.subheadline.weight(.semibold))
        }
    }

    private var submitButton: some View {
        Button {
            submitTick += 1
            localError = nil
            if registering && password != confirmation {
                Motion.animate { localError = tr("Las contraseñas no coinciden.", "Passwords don't match.") }
            } else if registering {
                app.register(name: name, email: email, password: password)
                password = ""; confirmation = ""
            } else {
                app.signIn(email: email, password: password)
                password = ""
            }
        } label: {
            ZStack {
                if app.working {
                    ProgressView().tint(palette.onAccent)
                } else {
                    Text(registering ? tr("Crear cuenta", "Create account") : tr("Iniciar sesión", "Sign in"))
                        .font(.headline)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .foregroundStyle(palette.onAccent)
            .background(palette.accent.opacity(app.working ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .disabled(app.working)
        .sensoryFeedback(.impact(weight: .medium), trigger: submitTick)
        .accessibilityIdentifier("auth.submit")
    }
}

/// English / Español chips; available before signing in and in Settings.
struct LanguagePicker: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var i18n = I18n.shared

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Lang.allCases) { l in
                Chip(l.title, selected: i18n.lang == l) { app.setLanguage(l) }
            }
        }
    }
}
