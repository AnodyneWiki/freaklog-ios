import SwiftUI

// Liquid Glass versions of custom bars and controls, falling back to the earlier look before iOS 26
extension View {
  // Headers pinned under the navigation bar sit on the bar's background instead of over the rows
  @ViewBuilder
  func pinnedHeadersAttachToTopBar() -> some View {
    if #available(iOS 26.0, *) {
      scrollEdgeEffectStyle(.hard, for: .top)
    } else {
      self
    }
  }

  // A custom bar along the top or bottom edge. On iOS 26 the scroll edge effect extends beneath it like under
  // the system bars; before, it has the bar material.
  @ViewBuilder
  func customBar(edge: VerticalEdge, @ViewBuilder content: () -> some View) -> some View {
    if #available(iOS 26.0, *) {
      safeAreaBar(edge: edge, spacing: 0, content: content)
    } else {
      safeAreaInset(edge: edge, spacing: 0) {
        content().background(.bar)
      }
    }
  }
}

extension View {
  // A small control floating over the content: glass on iOS 26, material before
  @ViewBuilder
  func floatingCapsuleBackground() -> some View {
    if #available(iOS 26.0, *) {
      glassEffect(.regular.interactive(), in: .capsule)
    } else {
      background(.regularMaterial, in: Capsule())
    }
  }
}

// MARK: - GlassGroup

// Glass shapes near each other, which have to sample the content together; a plain group before iOS 26.
// They blend once they come closer than the spacing, so it matches the spacing of their stack.
struct GlassGroup<Content: View>: View {
  var spacing: CGFloat?
  @ViewBuilder var content: Content

  var body: some View {
    if #available(iOS 26.0, *) {
      GlassEffectContainer(spacing: spacing) { content }
    } else {
      content
    }
  }
}
