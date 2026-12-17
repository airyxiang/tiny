import AppKit
import SwiftUI
import XCTest
@testable import DevBox

@MainActor
final class AppearanceTests: XCTestCase {
    func testAppearanceSettingsRoundTrip() throws {
        let database = try isolatedDatabase()
        let previous = NSApp?.appearance
        defer { NSApp?.appearance = previous }
        XCTAssertEqual(AppSettings.load(from: database).appearance, .system)
        try database.setSetting(AppSettings.keys.appearance, "unknown")
        let state = isolatedState(database: database)
        XCTAssertEqual(state.settings.appearance, .system)
        for mode in [AppAppearance.light, .dark, .system] {
            var draft = SettingsDraft(state.settings)
            draft.appearance = mode
            state.applySettingsDraft(draft)
            XCTAssertEqual(state.settings.appearance, mode)
            XCTAssertEqual(SettingsDraft(AppSettings.load(from: database)).appearance, mode)
            XCTAssertEqual(try database.setting(AppSettings.keys.appearance), mode.rawValue)
        }
    }

    func testSwiftUIPanelAndCandidateColorsRenderInBothSchemes() throws {
        let fills = [Theme.panelOpaqueBackground] + ClipboardContentType.allCases.map { Theme.palette($0).fill }
        for fill in fills {
            for scheme in [ColorScheme.light, .dark] {
                let renderer = ImageRenderer(content: fill.frame(width: 8, height: 8).environment(\.colorScheme, scheme))
                let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
                let pixel = try XCTUnwrap(bitmap.colorAt(x: 4, y: 4)?.usingColorSpace(.sRGB))
                let average = (pixel.redComponent + pixel.greenComponent + pixel.blueComponent) / 3
                if scheme == .light {
                    XCTAssertGreaterThan(average, 0.85)
                } else {
                    XCTAssertLessThan(average, 0.30)
                }
            }
        }
    }

    func testCachedColorsFollowAppearance() throws {
        XCTAssertNil(AppAppearance.system.nativeAppearance)
        let background = NSColor(Theme.panelOpaqueBackground)
        let text = NSColor(Theme.textPrimary)
        let editor = CalcEditorStyle.background
        for mode in [AppAppearance.light, .dark, .light] {
            let appearance = try XCTUnwrap(mode.nativeAppearance)
            let light = mode == .light
            XCTAssertEqual(appearance.name, light ? .aqua : .darkAqua)
            appearance.performAsCurrentDrawingAppearance {
                let red = background.usingColorSpace(.sRGB)?.redComponent ?? -1
                XCTAssertEqual(red, light ? 245.0 / 255 : 23.0 / 255, accuracy: 0.002)
                let foreground = text.usingColorSpace(.sRGB)?.redComponent ?? -1
                XCTAssertEqual(foreground, light ? 29.0 / 255 : 242.0 / 255, accuracy: 0.002)
                let editorRed = editor.usingColorSpace(.sRGB)?.redComponent ?? -1
                XCTAssertEqual(editorRed, light ? 1 : 20.0 / 255, accuracy: 0.002)
            }
        }
    }
}
