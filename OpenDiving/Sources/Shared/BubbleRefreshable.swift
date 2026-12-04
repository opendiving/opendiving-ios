import SwiftUI
import UIKit

extension EnvironmentValues {
  /// Whether a page refreshes when pulled down, through ``View/bubbleRefreshable(_:)`` or
  /// ``View/heroUnderTopBar(refresh:)``.
  @Entry var pullsToRefresh = true
}

extension View {
  /// `refreshable`, with the bubble spinner in place of the system's.
  func bubbleRefreshable(_ action: @escaping @MainActor () async -> Void) -> some View {
    modifier(BubbleRefreshable(action: action))
  }
}

/// The spinner hangs from the top of the refresh control SwiftUI gives the scroll view, whose own
/// spinner it clears: a pull opens its gap above a large title rather than at the top of the safe
/// area, and the control's top is the only place that shows. Its height lags the scroll by a
/// frame, so how far the spinner shows comes from the scroll itself. Once the pull lets go it
/// stays where the gap opened, over the rows, until the read answers.
private struct BubbleRefreshable: ViewModifier {
  let action: @MainActor () async -> Void

  @State private var scrollView = WeakScrollView()
  @State private var pull: CGFloat = 0
  @State private var gapTop: CGFloat = 0
  @State private var origin: CGFloat = 0
  @State private var isRefreshing = false
  @Environment(\.pullsToRefresh) private var pullsToRefresh

  @ViewBuilder
  func body(content: Content) -> some View {
    if pullsToRefresh {
      refreshing(content)
    } else {
      content
    }
  }

  private func refreshing(_ content: Content) -> some View {
    content
      .refreshable { @MainActor in RefreshRead.start($isRefreshing, action) }
      .background(EnclosingScrollView(found: scrollView))
      .onScrollGeometryChange(for: CGFloat.self) {
        max(-$0.contentOffset.y - $0.contentInsets.top, 0)
      } action: { _, pulled in
        pull = pulled
        guard pulled > 0, let control = scrollView.view?.refreshControl else { return }
        control.tintColor = .clear
        gapTop = control.convert(control.bounds, to: nil).minY
      }
      .onGeometryChange(for: CGFloat.self) {
        $0.frame(in: .global).minY
      } action: {
        origin = $0
      }
      .overlay(alignment: .top) {
        ZStack {
          // Built only while it shows: hidden by opacity, its timeline would draw every frame.
          if opacity > 0 {
            BubbleSpinner()
              .frame(width: 32, height: 32)
              .background(Color(.systemBackground).opacity(0.8), in: Circle())
              .offset(y: center - origin - 16)
              .opacity(opacity)
              .transition(.opacity)
              .accessibilityHidden(true)
          }
        }
        .animation(.easeOut(duration: 0.2), value: isRefreshing)
      }
  }

  /// Halfway down the gap as it opens, and where it opened while the read runs.
  private var center: CGFloat {
    gapTop + (isRefreshing ? 22 : min(pull, 44) / 2)
  }

  /// How far into a pull the spinner has faded in, from none to whole, and whole while the read
  /// runs.
  private var opacity: Double {
    isRefreshing ? 1 : min(max(Double(pull - 8) / 40, 0), 1)
  }
}

@MainActor private final class WeakScrollView {
  weak var view: UIScrollView?
}

/// Finds the nearest scroll view with a refresh control around where it is placed.
private struct EnclosingScrollView: UIViewRepresentable {
  let found: WeakScrollView

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: UIView, context: Context) {
    guard found.view == nil else { return }
    // On the next turn, once SwiftUI has put the view in the hierarchy.
    DispatchQueue.main.async {
      var ancestor = view.superview
      while let current = ancestor {
        if let scrollView = Self.firstRefreshable(in: current) {
          scrollView.refreshControl?.tintColor = .clear
          found.view = scrollView
          return
        }
        ancestor = current.superview
      }
    }
  }

  private static func firstRefreshable(in view: UIView) -> UIScrollView? {
    var queue = [view]
    while !queue.isEmpty {
      let next = queue.removeFirst()
      if let scrollView = next as? UIScrollView, scrollView.refreshControl != nil {
        return scrollView
      }
      queue.append(contentsOf: next.subviews)
    }
    return nil
  }
}
