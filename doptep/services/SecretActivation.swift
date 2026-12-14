//
//  SecretActivation.swift
//  doptep
//
//  Secret activation code (code from Remote Config) shared by the settings, paywall and activation screens.
//  A correct code toggles the lifetime access granted by the code; the code itself is never sent to analytics.
//

import Foundation

enum SecretActivationResult {
    case activated
    case deactivated
    case wrongCode
}

@MainActor
enum SecretActivation {

    /// Taps on the hidden trigger (version text / app logo) that open the code dialog (1 in debug builds for testing).
    #if DEBUG
    static let tapCount = 1
    #else
    static let tapCount = 7
    #endif

    /// Counts a tap on the hidden trigger. Returns true (and resets the counter) when the dialog should open.
    static func registerTap(_ count: inout Int) -> Bool {
        count += 1
        guard count >= tapCount else { return false }
        count = 0
        Analytics.shared.track(AnalyticsEvent.activationCodeDialogOpened)
        return true
    }

    static func submit(_ code: String, billingManager: BillingManager = .shared) -> SecretActivationResult {
        guard code.trimmingCharacters(in: .whitespaces) == RemoteConfigManager.shared.activationCode else {
            Analytics.shared.track(AnalyticsEvent.activationCodeSubmitted, [AnalyticsParam.result: "wrong_code"])
            return .wrongCode
        }
        if billingManager.getCurrentBillingType() == .lifetime && billingManager.isSecretActivated() {
            billingManager.setBillingType(.limited)
            billingManager.setSecretActivated(false)
            track(result: "deactivated", secretActivated: false)
            return .deactivated
        } else {
            billingManager.setBillingType(.lifetime)
            billingManager.setSecretActivated(true)
            track(result: "activated", secretActivated: true)
            return .activated
        }
    }

    private static func track(result: String, secretActivated: Bool) {
        Analytics.shared.track(AnalyticsEvent.activationCodeSubmitted, [AnalyticsParam.result: result])
        Analytics.shared.setSecretActivated(secretActivated)
    }
}
