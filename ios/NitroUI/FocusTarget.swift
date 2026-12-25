#if DEBUG
import UIKit

/// Yellow square with the sun slider, like the iPhone camera.
@MainActor
final class FocusTarget: UIView {
  private var target = CGPoint.zero
  private var lineWidth: CGFloat = 1.5
  private var fade: Task<Void, Never>?

  /// From -1 (darkest) to 1 (brightest).
  var level: CGFloat = 0 {
    didSet {
      if !isHidden, level != oldValue {
        wake()
      }
    }
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    isHidden = true
    isUserInteractionEnabled = false
    contentMode = .redraw
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func show(at point: CGPoint, locked: Bool) {
    target = point
    lineWidth = locked ? 3 : 1.5
    level = 0
    isHidden = false
    wake()
  }

  func hide() {
    fade?.cancel()
    isHidden = true
  }

  private func wake() {
    fade?.cancel()
    layer.removeAllAnimations()
    alpha = 1
    setNeedsDisplay()
    fade = Task { [weak self] in
      try? await Task.sleep(for: .seconds(1.5))
      guard !Task.isCancelled else { return }
      UIView.animate(withDuration: 0.25) { self?.alpha = 0.55 }
    }
  }

  override func draw(_ rect: CGRect) {
    UIColor.systemYellow.set()
    let half: CGFloat = 38
    let square = UIBezierPath(rect: CGRect(x: target.x - half, y: target.y - half, width: half * 2, height: half * 2))
    square.lineWidth = lineWidth
    square.stroke()

    let side: CGFloat = target.x + half + 36 > bounds.width ? -1 : 1
    let sun = CGPoint(x: target.x + side * (half + 20), y: target.y - level * 60)
    let slider = UIBezierPath()
    slider.lineWidth = lineWidth
    if sun.y - 14 > target.y - 60 {
      slider.move(to: CGPoint(x: sun.x, y: target.y - 60))
      slider.addLine(to: CGPoint(x: sun.x, y: sun.y - 14))
    }
    if sun.y + 14 < target.y + 60 {
      slider.move(to: CGPoint(x: sun.x, y: sun.y + 14))
      slider.addLine(to: CGPoint(x: sun.x, y: target.y + 60))
    }
    for ray in 0..<8 {
      let angle = CGFloat.pi * CGFloat(ray) / 4
      slider.move(to: CGPoint(x: sun.x + cos(angle) * 7, y: sun.y + sin(angle) * 7))
      slider.addLine(to: CGPoint(x: sun.x + cos(angle) * 10, y: sun.y + sin(angle) * 10))
    }
    slider.stroke()
    UIBezierPath(arcCenter: sun, radius: 4.5, startAngle: 0, endAngle: .pi * 2, clockwise: true).fill()
  }
}
#endif
