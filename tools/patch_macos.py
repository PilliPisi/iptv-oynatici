"""Mac uygulamasına internet (giden bağlantı) izni ekler."""
import pathlib
import sys

key = (
    "\t<key>com.apple.security.network.client</key>\n"
    "\t<true/>\n"
)

for name in ("DebugProfile.entitlements", "Release.entitlements"):
    p = pathlib.Path("macos/Runner") / name
    s = p.read_text(encoding="utf-8")
    if "com.apple.security.network.client" not in s:
        idx = s.rfind("</dict>")
        if idx == -1:
            print("HATA: entitlements biçimi beklenmedik:", name)
            sys.exit(1)
        s = s[:idx] + key + s[idx:]
        p.write_text(s, encoding="utf-8")

print("macOS izinleri hazır")
