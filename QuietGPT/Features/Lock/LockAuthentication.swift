import LocalAuthentication

enum LockAuthentication {
    enum Check {
        case ready(LAContext, LAPolicy)
        case unprotected
        case unavailable
    }

    static func check(biometricsOnly: Bool) -> Check {
        let context = LAContext()
        let policy: LAPolicy = biometricsOnly ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
        var error: NSError?
        guard context.canEvaluatePolicy(policy, error: &error) else {
            return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) ? .unavailable : .unprotected
        }
        return .ready(context, policy)
    }

    static func passes(_ context: LAContext, _ policy: LAPolicy, reason: String) async -> Bool {
        (try? await context.evaluatePolicy(policy, localizedReason: reason)) ?? false
    }
}
