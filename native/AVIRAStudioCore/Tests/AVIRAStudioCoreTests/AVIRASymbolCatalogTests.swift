import XCTest
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif
@testable import AVIRAStudioCore

/// Phase 11 coverage for AVIRA's centralized SF Symbol catalog.
///
/// Structural invariants run everywhere. Name resolution is verified against
/// the real system symbol machinery on every platform CI runs the tests on:
/// `UIImage(systemName:)` on iOS Simulator and `NSImage(systemSymbolName:)`
/// on macOS. A name that does not exist on the running OS fails here before
/// release, instead of silently rendering nothing.
final class AVIRASymbolCatalogTests: XCTestCase {

    // MARK: - Catalog invariants

    func testCatalogIsNotEmpty() {
        XCTAssertFalse(AVIRASymbol.allCases.isEmpty)
    }

    func testEveryCaseHasNonEmptySymbolName() {
        for symbol in AVIRASymbol.allCases {
            XCTAssertFalse(
                symbol.symbolName.trimmingCharacters(in: .whitespaces).isEmpty,
                "\(symbol) resolves to an empty symbol name"
            )
        }
    }

    func testEveryCaseBelongsToACategory() {
        for symbol in AVIRASymbol.allCases {
            XCTAssertTrue(
                AVIRASymbol.Category.allCases.contains(symbol.category),
                "\(symbol) maps to an unknown category"
            )
        }
    }

    func testEveryCategoryIsPopulated() {
        let used = Set(AVIRASymbol.allCases.map(\.category))
        for category in AVIRASymbol.Category.allCases {
            XCTAssertTrue(used.contains(category), "Category \(category) has no symbols")
        }
    }

    func testEveryCaseResolvesToAValidAppleSymbolNameShape() {
        // Apple SF Symbol names are lowercase ASCII with dots and digits. A
        // typo or an invented name (for example a third-party icon name)
        // fails this shape check.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.")
        for symbol in AVIRASymbol.allCases {
            let names = [symbol.symbolName, symbol.fallbackSymbolName].compactMap { $0 }
            for name in names {
                XCTAssertEqual(
                    name.unicodeScalars.filter { !allowed.contains($0) }.count,
                    0,
                    "\(symbol) resolves to a non-SF-Symbol name: \(name)"
                )
            }
        }
    }

    func testDecorativeSymbolsHaveNoLabelAndLabeledSymbolsHaveOne() {
        for symbol in AVIRASymbol.allCases {
            if symbol.isDecorative {
                XCTAssertNil(symbol.accessibilityLabel, "\(symbol) is decorative but declares a label")
            } else {
                XCTAssertFalse(
                    (symbol.accessibilityLabel ?? "").isEmpty,
                    "\(symbol) is interactive but its VoiceOver label is empty"
                )
            }
        }
    }

    func testFallbacksDifferFromTheirPrimarySymbol() {
        for symbol in AVIRASymbol.allCases {
            if let fallback = symbol.fallbackSymbolName {
                XCTAssertNotEqual(
                    fallback, symbol.symbolName,
                    "\(symbol) falls back to itself, which would hide availability regressions"
                )
            }
        }
    }

    func testAvailabilityGatedSymbolsDeclareAFallback() {
        // SF Symbols 5.0 (iOS 17) names cannot render at the app's iOS 16.4
        // deployment target, so they must declare a fallback the resolver can
        // use on older systems.
        let gated = AVIRASymbol.allCases.filter { $0.fallbackSymbolName != nil }
        XCTAssertTrue(
            gated.contains(.exportSaveToPhotos),
            "photo.badge.plus (SF Symbols 5.0) must keep its availability fallback"
        )
    }

    /// Regression test for the Phase 11 finding: the brand mark must never
    /// use an SF Symbol (`square.on.rectangle.rotated` used to sit inside
    /// AVIRAPrismMark). Brand artwork is original vector artwork, not a
    /// system glyph.
    func testBrandMarkSymbolIsNotPartOfTheCatalog() {
        let names = Set(AVIRASymbol.allCases.map(\.symbolName))
        XCTAssertFalse(names.contains("square.on.rectangle.rotated"))
        XCTAssertNil(
            AVIRASymbol.Category(rawValue: "brand"),
            "No brand category may exist: brand artwork is not an SF Symbol"
        )
    }

    // MARK: - Runtime resolution (iOS Simulator)

    #if os(iOS)
    @MainActor
    func testEverySymbolResolvesOnTheIOSRuntime() {
        for symbol in AVIRASymbol.allCases {
            let names = [symbol.symbolName, symbol.fallbackSymbolName].compactMap { $0 }
            for name in names {
                XCTAssertNotNil(
                    UIImage(systemName: name),
                    "\(symbol) resolves to '\(name)', which does not exist on this iOS runtime"
                )
            }
        }
    }
    #endif

    // MARK: - Runtime resolution (macOS)

    #if os(macOS)
    func testEverySymbolResolvesOnTheMacOSRuntime() {
        // Some Apple symbols are iOS-only and absent from the AppKit symbol
        // catalog on this macOS release. The authoritative runtime for the
        // app is iOS (verified by the UIImage test on the simulator job);
        // this macOS check must match exactly this documented allowlist and
        // still fails on any *other* unresolved name — which is how a typo
        // or an invented symbol is caught.
        // Every catalog name is cross-platform as of the Phase 11 name
        // corrections (trim.start / trim.end / film.badge.plus turned out not
        // to exist anywhere in Apple's catalog and were replaced with
        // verified 1.0-era symbols). The allowlist mechanism stays so any
        // future iOS-only symbol is documented here rather than silently
        // weakening the macOS check.
        let iOSOnlyNames: Set<String> = []
        var unexpected: [String] = []
        for symbol in AVIRASymbol.allCases {
            let names = [symbol.symbolName, symbol.fallbackSymbolName].compactMap { $0 }
            for name in names where NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil {
                if !iOSOnlyNames.contains(name) {
                    unexpected.append("\(symbol) -> '\(name)'")
                }
            }
        }
        XCTAssertTrue(
            unexpected.isEmpty,
            "Symbols unresolved on macOS outside the documented iOS-only allowlist: \(unexpected.joined(separator: ", "))"
        )
    }
    #endif
}
