# iOS music player — design quality gate

Use the local `.agents/skills/swiftui-pro/SKILL.md` and its relevant references when designing or implementing this project. Verify SDK-specific instructions against the actual Xcode version and deployment target.

- Design an original, tactile, retro-inspired music player, not a pixel-identical clone of an existing Apple product. Prioritize a distinctive circular control, album artwork, and a coherent physical-material aesthetic.
- Use Apple's current Human Interface Guidelines as the platform baseline. Prefer native SwiftUI navigation, semantics, typography, and accessibility where appropriate.
- Explore visual alternatives before implementation; establish a consistent type scale, spacing system, palette, materials, component states, and motion language.
- Avoid generic dashboard cards, arbitrary gradients, ornamental labels, excessive glass, gratuitous shadows, emoji icons, and inconsistent corner radii. Every element must have a purpose.
- Support safe areas, long track titles, missing artwork, empty libraries, import errors, Dynamic Type, VoiceOver, Reduce Motion, and native media controls.
- Test wheel gestures, haptic feedback, playback state, background playback and interruptions on a real device when possible. Keep mock data clearly distinct from real imported media.
- Review real screenshots of every major screen and interaction state. Fix clipping, contrast, awkward hierarchy, alignment, redundant copy and visual inconsistencies before declaring design completion. Do not claim device testing if unavailable.
- No ads, subscriptions, accounts, or required backend for core offline playback. Use authorized user-imported audio only.
