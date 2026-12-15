import Foundation

// MARK: - App shell descriptor

/// Describes the native application shell to a platform host.
///
/// The Swift package builds and tests the shell's logic here, where CI can
/// compile it on every pull request. The SwiftUI view layer lives in the iOS
/// application target and consumes this descriptor, so the decision of which
/// entry point runs, the destination list, and the toolbar contract are all
/// testable without a simulator.
public struct AVIRAAppShellDescriptor: Equatable, Sendable {
    public let runtime: AVIRAShellRuntime
    public let destinations: [AVIRADestination]
    public let studios: [AVIRADestination]
    /// Value supplied for the shell override that was not recognised, if any.
    public let unknownRuntimeSelection: String?
    /// Whether an unrecognised selection was recorded during launch.
    public var hasDiagnosticWarning: Bool { unknownRuntimeSelection != nil }

    public init(
        runtime: AVIRAShellRuntime,
        destinations: [AVIRADestination],
        studios: [AVIRADestination],
        unknownRuntimeSelection: String?
    ) {
        self.runtime = runtime
        self.destinations = destinations
        self.studios = studios
        self.unknownRuntimeSelection = unknownRuntimeSelection
    }

    /// Whether the native shell owns the process.
    public var isNative: Bool { runtime == .native }
}

// MARK: - Launch resolution

/// Resolves the shell for a launch and records the outcome.
///
/// This is the one function the iOS `AppDelegate` calls, so the launch-flag
/// behaviour is asserted by package tests rather than discovered on a device.
/// An unrecognised override falls back to `.legacy` and is reported, because
/// silently switching shells would be far harder to diagnose than a warning.
public enum AVIRAAppShellResolver {
    public static func resolve(
        arguments: [String],
        environment: [String: String],
        destinations: [AVIRADestination] = AVIRADestination.primaryTabs,
        studios: [AVIRADestination] = AVIRADestination.studios,
        log: AVIRALogSink = AVIRAConsoleLogSink()
    ) -> AVIRAAppShellDescriptor {
        let resolution = AVIRAShellRuntime.resolve(arguments: arguments, environment: environment)
        if let unknown = resolution.unknownSelection {
            log.record(
                AVIRALogEvent(
                    level: .warning,
                    category: "launch",
                    message: "Unrecognized \(AVIRAShellRuntime.launchArgumentKey) value '\(unknown)'; using '\(resolution.runtime.rawValue)'."
                )
            )
        } else {
            log.record(
                AVIRALogEvent(
                    level: .info,
                    category: "launch",
                    message: "Application shell: \(resolution.runtime.rawValue)."
                )
            )
        }
        return AVIRAAppShellDescriptor(
            runtime: resolution.runtime,
            destinations: destinations,
            studios: studios,
            unknownRuntimeSelection: resolution.unknownSelection
        )
    }

    /// Convenience for a real process launch.
    public static func resolveFromProcess(
        log: AVIRALogSink = AVIRAConsoleLogSink()
    ) -> AVIRAAppShellDescriptor {
        resolve(arguments: ProcessInfo.processInfo.arguments,
                environment: ProcessInfo.processInfo.environment,
                log: log)
    }
}
