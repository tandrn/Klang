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
        body = dark ? Color(white: 0.105) : Color(white: 0.875)
        ring = dark ? Color(white: 0.19) : Color(white: 0.987)
        icon = dark ? Color(white: 0.85) : Color(white: 0.36)
        display = dark ? Color(white: 0.045) : .white
        accent = Color(white: dark ? 0.32 : 0.19)
    }
}
#endif
