"""Stage a standalone Klang Lab in an empty scratch directory, never overwrite the shipping app."""
from pathlib import Path
import shutil, sys
source = Path(__file__).resolve().parent
repo = source.parents[1]
out = Path(sys.argv[1]).resolve()
out.mkdir(parents=True, exist_ok=False)
for folder in ('App', 'WheelPrototype.xcodeproj', 'Packages/ClickWheelKit'):
    shutil.copytree(repo / folder, out / folder, ignore=shutil.ignore_patterns('.build', '.swiftpm', 'xcuserdata'))
pkg = out / 'Packages/ClickWheelKit'
# Only the verification view and synthetic fixture generator are Lab-specific.
ui = pkg / 'Sources/ClickWheelUI'
shutil.copy2(source / 'DeviceSession.swift', ui)
shutil.copy2(source / 'DeviceIntegrationChecks.swift', ui)
fixture = (source / 'EngineAdapterProbe.swift').read_text()
(ui / 'DeviceFixtures.swift').write_text(fixture[:fixture.index('struct DecodeReport')] +
    fixture[fixture.index('func diagnosticSample'):fixture.index('func verifyNativeDecode')])
def replace(path, old, new):
    text = path.read_text()
    assert old in text
    path.write_text(text.replace(old, new))
replace(pkg / 'Package.swift',
    '.target(name: "ClickWheelUI", dependencies: ["ClickWheelCore"], resources: [.process("Artwork")]),',
    '''.target(name: "ClickWheelUI", dependencies: [
            "ClickWheelCore", .target(name: "KlangHardware", condition: .when(platforms: [.iOS]))
        ], resources: [.process("Artwork")],
           swiftSettings: [.define("KLANG_DEVICE_AUDIO", .when(platforms: [.iOS]))]),''')
replace(out / 'App/WheelPrototypeApp.swift', 'PrototypeScreen()', """if CommandLine.arguments.contains("--verify-device") {
                DeviceSessionView()
            } else {
                PrototypeScreen()
            }""")
print('Staged Lab sources. Before building, set the copied target bundle identifier to '
      'com.danielzanyshov.KlangLab and CFBundleDisplayName to Klang Lab using the Xcode project tools. '
      'The main project and installed application must not be modified.')
