import SwiftUI

enum Motion {
    static let quick = Animation.spring(response: 0.25, dampingFraction: 0.8)
    static let soft = Animation.spring(response: 0.6, dampingFraction: 0.9)
    static let release = Animation.spring(response: 0.42, dampingFraction: 0.62)
    static let copiedHold = Duration.seconds(1.4)
}
