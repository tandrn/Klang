#if os(iOS)
import SwiftUI

struct WheelPalette {
    let body: Color
    let ring: Color
    let icon: Color
    let display: Color
    let accent: Color

    init(_ scheme: ColorScheme) {
        let dark = scheme == .dark
        body = dark ? Color(white: 0.105) : Color(red: 0.867, green: 0.873, blue: 0.89)
        ring = dark ? Color(white: 0.19) : Color(white: 0.987)
        icon = dark ? Color(white: 0.85) : Color(white: 0.36)
        display = dark ? Color(white: 0.045) : .white
        accent = Color(red: 0.02, green: dark ? 0.405 : 0.38, blue: 0.82)
    }
}
#endif
