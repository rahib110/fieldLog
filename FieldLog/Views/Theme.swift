import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    /// Builds an adaptive color from two hex values (light and dark mode).
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    /// Brand teal used for the header card.
    static let brandTop = Color(hex: 0x0F8B7E)
    static let brandBottom = Color(hex: 0x0A5B63)

    static var brandGradient: LinearGradient {
        LinearGradient(
            colors: [brandTop, brandBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension VisitOutcome {
    /// Readable accent for text, icons and soft backgrounds.
    var tint: Color {
        switch self {
        case .orderPlaced: Color(light: 0x12805C, dark: 0x3DD68C)
        case .followUp: Color(light: 0xB86A00, dark: 0xFFB340)
        case .noSale: Color(light: 0xB93A3F, dark: 0xFF7B7F)
        case .closed: Color(light: 0x5B6470, dark: 0xA7B0BD)
        }
    }

    /// Filled background for the selected outcome chip (white text sits on top).
    var solid: Color {
        switch self {
        case .orderPlaced: Color(hex: 0x12805C)
        case .followUp: Color(hex: 0xB86A00)
        case .noSale: Color(hex: 0xB93A3F)
        case .closed: Color(hex: 0x5B6470)
        }
    }
}
