"""Validate packaged iPhone resources, metadata and executable headers."""
import hashlib
import json
import pathlib
import plistlib
import struct
import sys
import zipfile

app = "Payload/RunTracker.app/"
widget = app + "PlugIns/RunWidget.appex/"
path = pathlib.Path(sys.argv[1])
with zipfile.ZipFile(path) as z:
    assert z.testzip() is None
    assert len(set(z.namelist())) == len(z.namelist())
    for directory, name, identifier, kind in [
        (app, "RunTracker", "com.runtracker.app", "APPL"),
        (widget, "RunWidget", "com.runtracker.app.RunWidget", "XPC!"),
    ]:
        info = plistlib.loads(z.read(directory + "Info.plist"))
        source = "Sources" if directory == app else "RunWidget"
        expected = plistlib.loads(pathlib.Path(source, "Info.plist").read_bytes())
        assert info["CFBundleIdentifier"] == identifier
        assert info["CFBundlePackageType"] == kind
        for key in ["CFBundleVersion", "CFBundleShortVersionString"]:
            assert info[key] == expected[key]
        assert info["CFBundleExecutable"] == name
        binary = z.read(directory + name)
        assert struct.unpack_from("<II", binary) == (0xfeedfacf, 0x0100000c)
        assert len(binary) > 16384
        if directory == app:
            assert info["NSSupportsLiveActivities"]
            assert info["NSMotionUsageDescription"] and "location" in info["UIBackgroundModes"]
            primary = info["CFBundleIcons"]["CFBundlePrimaryIcon"]
            assert primary["CFBundleIconName"] == "AppIcon"
            assert any(n.startswith(app + "AppIcon") and n.endswith(".png") for n in z.namelist())
            assert z.getinfo(app + "Assets.car").file_size > 10000
            assert z.getinfo(app + "default.metallib").file_size > 0
            bank = z.read(app + "Eugene.bin")
            assert bank == pathlib.Path("Sources/Eugene.bin").read_bytes()
            start = 4 + struct.unpack_from("<I", bank)[0]
            clips = json.loads(bank[4:start])
            assert len(clips) >= 322
            assert {"три", "два", "один", "тренировка началась", "тренировка завершена"} <= clips.keys()
            for offset, size in clips.values():
                assert offset >= 0 and size > 0 and size % 2 == 0 and start + offset + size <= len(bank)
            print("Verified offline speech clips", len(clips))
        else:
            assert info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
        print(identifier, info["CFBundleShortVersionString"], info["CFBundleVersion"], "arm64", len(binary))
print("Verified IPA", path.stat().st_size, hashlib.sha256(path.read_bytes()).hexdigest())
