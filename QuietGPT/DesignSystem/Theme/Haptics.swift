import UIKit

enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()

    static func grab() {
        soft.prepare()
        rigid.prepare()
        soft.impactOccurred(intensity: 0.5)
    }

    static func pull(_ amount: Double) {
        soft.impactOccurred(intensity: 0.25 + 0.5 * amount)
    }

    static func arrive() {
        rigid.impactOccurred()
    }

    static func press() {
        soft.impactOccurred(intensity: 0.8)
    }

    static func click() {
        rigid.impactOccurred(intensity: 0.55)
    }

    static func tick() {
        selection.selectionChanged()
    }
}
