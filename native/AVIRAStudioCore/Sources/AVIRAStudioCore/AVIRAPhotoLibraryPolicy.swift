import Foundation

public enum AVIRAPhotoLibraryAccessLevel: String, Equatable, Sendable {
    case addOnly
    case readWrite
}

public enum AVIRAPhotoLibraryStatus: String, Equatable, Sendable {
    case notDetermined
    case authorized
    case limited
    case denied
    case restricted
}

public struct AVIRAPhotoLibraryDecision: Equatable, Sendable {
    public let canSave: Bool
    public let canRead: Bool
    public let needsSettingsRedirect: Bool
    public let isLimited: Bool
    public let userMessage: String?

    public init(canSave: Bool, canRead: Bool, needsSettingsRedirect: Bool, isLimited: Bool, userMessage: String?) {
        self.canSave = canSave
        self.canRead = canRead
        self.needsSettingsRedirect = needsSettingsRedirect
        self.isLimited = isLimited
        self.userMessage = userMessage
    }
}

public enum AVIRAPhotoLibraryPolicy {
    public static func evaluate(status: AVIRAPhotoLibraryStatus, for level: AVIRAPhotoLibraryAccessLevel) -> AVIRAPhotoLibraryDecision {
        switch (status, level) {
        case (.notDetermined, _):
            return AVIRAPhotoLibraryDecision(
                canSave: false,
                canRead: false,
                needsSettingsRedirect: false,
                isLimited: false,
                userMessage: "Photo library access has not been requested yet."
            )
        case (.restricted, _):
            return AVIRAPhotoLibraryDecision(
                canSave: false,
                canRead: false,
                needsSettingsRedirect: false,
                isLimited: false,
                userMessage: "Photo library access is restricted by system policy (e.g., parental controls)."
            )
        case (.denied, _):
            return AVIRAPhotoLibraryDecision(
                canSave: false,
                canRead: false,
                needsSettingsRedirect: true,
                isLimited: false,
                userMessage: "Photo library access was denied. Open Settings to grant permission."
            )
        case (.authorized, .addOnly):
            return AVIRAPhotoLibraryDecision(
                canSave: true,
                canRead: false,
                needsSettingsRedirect: false,
                isLimited: false,
                userMessage: nil
            )
        case (.authorized, .readWrite):
            return AVIRAPhotoLibraryDecision(
                canSave: true,
                canRead: true,
                needsSettingsRedirect: false,
                isLimited: false,
                userMessage: nil
            )
        case (.limited, .addOnly):
            return AVIRAPhotoLibraryDecision(
                canSave: true,
                canRead: false,
                needsSettingsRedirect: false,
                isLimited: true,
                userMessage: "Limited photo library access: you can save new items but cannot browse existing ones."
            )
        case (.limited, .readWrite):
            return AVIRAPhotoLibraryDecision(
                canSave: true,
                canRead: true,
                needsSettingsRedirect: false,
                isLimited: true,
                userMessage: "Limited photo library access: you can save and browse only selected items."
            )
        }
    }
}