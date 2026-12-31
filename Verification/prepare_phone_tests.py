"""Stage an isolated Release XCUITest project. Never builds, signs or installs anything."""
from pathlib import Path
import tempfile
import shutil
import re

source = Path(__file__).resolve().parents[1]
stage = Path(tempfile.mkdtemp(prefix="KlangPhoneTests-"))
for folder in ("App", "UITests", "WheelPrototype.xcodeproj", "Packages/ClickWheelKit"):
    shutil.copytree(source / folder, stage / folder,
                    ignore=shutil.ignore_patterns(".build", ".swiftpm", "xcuserdata", ".git"))

def change(path, old, new, expected=None):
    target = stage / path
    text = target.read_text()
    count = text.count(old)
    if not count or (expected is not None and count != expected):
        raise RuntimeError(f"Unexpected project layout in {path}: {count} matches")
    target.write_text(text.replace(old, new))

project = "WheelPrototype.xcodeproj/project.pbxproj"
change(project, "PRODUCT_BUNDLE_IDENTIFIER = com.danielzanyshov.WheelPrototype;",
       "PRODUCT_BUNDLE_IDENTIFIER = com.danielzanyshov.KlangLab;", 2)
change(project, "PRODUCT_BUNDLE_IDENTIFIER = com.danielzanyshov.WheelPrototypeUITests;",
       "PRODUCT_BUNDLE_IDENTIFIER = com.danielzanyshov.KlangLabUITests;", 2)
change("App/Info.plist", "<string>Klang</string>", "<string>Klang Lab</string>")
ui = Path("Packages/ClickWheelKit/Sources/ClickWheelUI")
# The staged app has a separate container. Fail closed even if launched without XCTest.
change(ui / "SimulatorLibrary.swift", "#if DEBUG && targetEnvironment(simulator) && os(iOS)", "#if os(iOS)", 1)
change(ui / "PrototypeScreen.swift", "#if DEBUG && targetEnvironment(simulator)", "#if os(iOS)", 2)
change(ui / "PrototypeScreen.swift", 'if ProcessInfo.processInfo.arguments.contains("-WheelUITest") {',
       '''precondition(Bundle.main.bundleIdentifier == "com.danielzanyshov.KlangLab")
        if Bundle.main.bundleIdentifier == "com.danielzanyshov.KlangLab" {''', 1)
change(ui / "PrototypeScreen.swift", "await folder.scan(model)", "/* No external folder scanning in Klang Lab. */")
tests = Path("UITests/WheelInteractionTests.swift")
change(tests, '''        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
''', "")
# Avoid retaining a screenshot of the user's system file picker.
change(tests, '        capture("Picker", app)', '        // System picker content stays private.', 1)
# On hardware a single swipe may stop short, especially below search shortcuts.
change(tests, '            point.swipeUp(velocity: .fast)\n            let last = app.buttons["song-15"]',
       """            let last = app.buttons["song-15"]
            point.swipeUp(velocity: .fast)
            for _ in 0..<2 {
                if last.waitForExistence(timeout: 1), last.frame.maxY < mini.frame.minY { break }
                point.swipeUp()
            }""", 1)
change(tests, '            XCTAssertLessThan(last.frame.maxY, mini.frame.minY)',
       """            print("KLANG_CLEARANCE", title, mini.frame.minY - last.frame.maxY)
            XCTAssertLessThan(last.frame.maxY, mini.frame.minY)""", 1)
# Align the Instruments recording with each UI test, including relaunches.
change(tests, '        app.launch()',
       """        app.launchEnvironment["KLANG_LAB_CASE"] = name
        app.launch()
        print("KLANG_LAUNCH", name, Date().timeIntervalSince1970)""")
change(tests, '    private func capture(',
       """    override func tearDown() {
        print("KLANG_END", name, Date().timeIntervalSince1970)
        super.tearDown()
    }

    private func capture(""", 1)
change(ui / "DisplayRefresh.swift", '            link.isEnabled = active',
       """            if let probe = LabFrameProbe.shared {
                link.addAction { _, info in probe.sample(info) }
            }
            link.isEnabled = active""", 1)
shutil.copyfile(source / "Verification/LabFrameProbe.swift", stage / ui / "LabFrameProbe.swift")
# The tuning sheet itself is compiled only in DEBUG. Retain all transport assertions.
change(tests, '        app.buttons["libraryMenu"].press(forDuration: 1)\n        XCTAssertTrue(app.buttons["Done"]',
       '        #if DEBUG\n        app.buttons["libraryMenu"].press(forDuration: 1)\n        XCTAssertTrue(app.buttons["Done"]', 1)
change(tests, '        app.buttons["Done"].tap()', '        app.buttons["Done"].tap()\n        #endif', 1)
names = re.findall(r"func (test\w+)\(", (stage / tests).read_text())
print(stage)
print(len(names), "test methods")
