import XCTest
import ConductorCore

final class ThemeCatalogTests: XCTestCase {
    private func assertClose(
        _ colour: RGB, _ hex: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let expected = RGB(hex: hex)
        XCTAssertLessThanOrEqual(abs(Int(colour.red) - Int(expected.red)), 1, file: file, line: line)
        XCTAssertLessThanOrEqual(abs(Int(colour.green) - Int(expected.green)), 1, file: file, line: line)
        XCTAssertLessThanOrEqual(abs(Int(colour.blue) - Int(expected.blue)), 1, file: file, line: line)
    }

    func testCatalogueHasSeventeenThemesInWebOrder() {
        let palettes = ThemeCatalog.palettes
        XCTAssertEqual(palettes.count, 17)
        XCTAssertEqual(palettes.filter { $0.kind == .light }.count, 6)
        XCTAssertEqual(palettes.filter { $0.kind == .dark }.count, 11)
        XCTAssertEqual(palettes.first?.id, .notionLight)
        XCTAssertEqual(palettes.last?.id, .tokyoNight)
        XCTAssertEqual(Set(palettes.map(\.id)), Set(ThemeID.allCases))
    }

    func testNotionLightAndCatppuccinFrappePalettesMatchTheWebRows() {
        let notion = ThemeID.notionLight.palette
        XCTAssertEqual(notion.name, "Notion Light")
        XCTAssertEqual(notion.sidebar, RGB(hex: "f2f2ef"))
        XCTAssertEqual(notion.background, RGB(hex: "fafaf9"))
        XCTAssertEqual(notion.primary, RGB(hex: "2383e2"))
        XCTAssertEqual(notion.primaryForeground, RGB(hex: "ffffff"))
        XCTAssertEqual(notion.code, RGB(hex: "f7f6f3"))
        XCTAssertEqual(notion.warning, RGB(hex: "d9730d"))
        XCTAssertEqual(notion.destructive, RGB(hex: "d44c47"))
        XCTAssertEqual(notion.commentProcessing, RGB(hex: "2383e2"))

        let frappe = ThemeID.catppuccinFrappe.palette
        XCTAssertEqual(frappe.name, "Catppuccin Frappé")
        XCTAssertEqual(frappe.sidebar, RGB(hex: "232634"))
        XCTAssertEqual(frappe.background, RGB(hex: "292c3c"))
        XCTAssertEqual(frappe.foreground, RGB(hex: "c6d0f5"))
        XCTAssertEqual(frappe.primary, RGB(hex: "ca9ee6"))
        XCTAssertEqual(frappe.primaryForeground, RGB(hex: "303446"))
        XCTAssertEqual(frappe.code, RGB(hex: "232634"))
        XCTAssertEqual(frappe.warning, RGB(hex: "ef9f76"))
        XCTAssertEqual(frappe.commentProcessing, RGB(hex: "8caaee"))
    }

    func testResolveFollowsTheSystemOnlyInSystemMode() {
        let cases: [(mode: ThemeMode, systemIsDark: Bool, expected: ThemeID)] = [
            (.system, false, .gruvboxLight),
            (.system, true, .nord),
            (.light, false, .gruvboxLight),
            (.light, true, .gruvboxLight),
            (.dark, false, .nord),
            (.dark, true, .nord),
        ]
        for testCase in cases {
            let chosen = ThemeSelection(mode: testCase.mode, light: .gruvboxLight, dark: .nord)
            XCTAssertEqual(
                chosen.resolve(systemIsDark: testCase.systemIsDark), testCase.expected,
                "mode \(testCase.mode) with system dark \(testCase.systemIsDark)"
            )
        }
    }

    func testSelectingDarkThemeChangesOnlyTheDarkSlotAndTheMode() {
        let base = ThemeSelection.default

        let fromSystem = base.select(.nord)
        XCTAssertEqual(fromSystem.dark, .nord)
        XCTAssertEqual(fromSystem.light, .notionLight)
        XCTAssertEqual(fromSystem.mode, .system)

        let fromLight = ThemeSelection(mode: .light, light: .notionLight, dark: .catppuccinFrappe).select(.nord)
        XCTAssertEqual(fromLight.dark, .nord)
        XCTAssertEqual(fromLight.light, .notionLight)
        XCTAssertEqual(fromLight.mode, .dark)

        let fromDark = ThemeSelection(mode: .dark, light: .notionLight, dark: .catppuccinFrappe).select(.nord)
        XCTAssertEqual(fromDark.dark, .nord)
        XCTAssertEqual(fromDark.light, .notionLight)
        XCTAssertEqual(fromDark.mode, .dark)
    }

    func testDefaultSelectionIsSystemWithNotionLightAndFrappe() {
        XCTAssertEqual(ThemeSelection.default, ThemeSelection(mode: .system, light: .notionLight, dark: .catppuccinFrappe))
    }

    func testNotionLightTerminalPaletteMatchesTheWebMapping() {
        let terminal = ThemeID.notionLight.palette.terminal
        assertClose(terminal.background, "efefec")
        XCTAssertEqual(terminal.ansi.count, 16)
        assertClose(terminal.ansi[0], "e6e6e3")
        assertClose(terminal.ansi[5], "6170ac")
        assertClose(terminal.ansi[6], "1a7fad")
        assertClose(terminal.ansi[9], "b54742")
    }

    func testCatppuccinFrappeTerminalPaletteUsesExplicitTokens() {
        let terminal = ThemeID.catppuccinFrappe.palette.terminal
        assertClose(terminal.background, "1e202d")
        XCTAssertEqual(terminal.ansi.count, 16)
        assertClose(terminal.ansi[3], "e5c890")
        assertClose(terminal.ansi[8], "838ba7")
        assertClose(terminal.ansi[9], "e0929b")
        assertClose(terminal.selection, "3c5259")
    }
}
