import UIKit
import React

@objc(AVIRASF_SymbolViewManager)
final class AVIRASF_SymbolViewManager: RCTViewManager {
  override func view() -> UIView! {
    AVIRASF_SymbolView()
  }

  override static func requiresMainQueueSetup() -> Bool { true }
}

final class AVIRASF_SymbolView: UIView {
  @objc var symbolName: String = "questionmark" { didSet { updateSymbol() } }
  @objc var pointSize: NSNumber = 24 { didSet { updateSymbol() } }
  @objc var weight: String = "regular" { didSet { updateSymbol() } }
  @objc var symbolTintColor: UIColor = .label { didSet { imageView.tintColor = symbolTintColor } }

  private let imageView = UIImageView()

  override init(frame: CGRect) {
    super.init(frame: frame)
    imageView.contentMode = .scaleAspectFit
    imageView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(imageView)
    NSLayoutConstraint.activate([
      imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
      imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
      imageView.topAnchor.constraint(equalTo: topAnchor),
      imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
    updateSymbol()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func updateSymbol() {
    let symbolWeight: UIImage.SymbolWeight
    switch weight {
    case "ultraLight": symbolWeight = .ultraLight
    case "thin": symbolWeight = .thin
    case "light": symbolWeight = .light
    case "medium": symbolWeight = .medium
    case "semibold": symbolWeight = .semibold
    case "bold": symbolWeight = .bold
    case "heavy": symbolWeight = .heavy
    case "black": symbolWeight = .black
    default: symbolWeight = .regular
    }
    let configuration = UIImage.SymbolConfiguration(pointSize: CGFloat(truncating: pointSize), weight: symbolWeight)
    imageView.image = UIImage(systemName: symbolName, withConfiguration: configuration)
    imageView.tintColor = symbolTintColor
    imageView.isHidden = imageView.image == nil
    accessibilityIdentifier = "sf-symbol-\(symbolName)"
  }
}
