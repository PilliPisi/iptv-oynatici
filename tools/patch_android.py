"""Android manifestine internet izni, http yayınlara izin ve Android TV desteği ekler."""
import pathlib
import re
import sys

p = pathlib.Path("android/app/src/main/AndroidManifest.xml")
s = p.read_text(encoding="utf-8")

# Bazı IPTV sunucuları http kullanır.
if "usesCleartextTraffic" not in s:
    s = s.replace("<application", '<application android:usesCleartextTraffic="true"', 1)

extra = (
    '    <uses-permission android:name="android.permission.INTERNET"/>\n'
    '    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>\n'
    '    <uses-feature android:name="android.software.leanback" android:required="false"/>\n'
    '    <uses-feature android:name="android.hardware.touchscreen" android:required="false"/>\n'
)
if "android.permission.INTERNET" not in s:
    s = s.replace("<application", extra + "    <application", 1)

# Android TV ana ekranında görünmesi için.
s = re.sub(
    r'(<category android:name="android\.intent\.category\.LAUNCHER"\s*/>)',
    r'\1\n                <category android:name="android.intent.category.LEANBACK_LAUNCHER"/>',
    s,
    count=1,
)

s = s.replace('android:label="iptv_oynatici"', 'android:label="IPTV Oynatici"')

for needle in ("LEANBACK_LAUNCHER", "android.permission.INTERNET", "usesCleartextTraffic"):
    if needle not in s:
        print("HATA: manifest ayarı uygulanamadı:", needle)
        sys.exit(1)

p.write_text(s, encoding="utf-8")
# Sabit imza: anahtar GitHub'da gizli saklanır; yoksa varsayılan imza kullanılır.
g = pathlib.Path("android/app/build.gradle.kts")
gs = g.read_text(encoding="utf-8")
if "KEYSTORE_PATH" not in gs:
    block = """    signingConfigs {
        create("aybk") {
            val ks = System.getenv("KEYSTORE_PATH")
            if (ks != null && ks.isNotEmpty()) {
                storeFile = file(ks)
                storePassword = System.getenv("KEYSTORE_PASSWORD")
                keyAlias = "aybk"
                keyPassword = System.getenv("KEYSTORE_PASSWORD")
            }
        }
    }
"""
    gs = gs.replace("    buildTypes {", block + "    buildTypes {", 1)
    gs = gs.replace(
        'signingConfig = signingConfigs.getByName("debug")',
        'signingConfig = if (System.getenv("KEYSTORE_PATH").isNullOrEmpty()) signingConfigs.getByName("debug") else signingConfigs.getByName("aybk")',
    )
    g.write_text(gs, encoding="utf-8")
# ota_update eklentisi "core library desugaring" ister.
gs = g.read_text(encoding="utf-8")
if "isCoreLibraryDesugaringEnabled" not in gs:
    gs = gs.replace("compileOptions {", "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", 1)
    gs += """
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
"""
    g.write_text(gs, encoding="utf-8")

# Zayıf TV işlemcilerinde Impeller yerine eski (Skia) çizim motoru daha akıcıdır.
m0 = pathlib.Path("android/app/src/main/AndroidManifest.xml")
m0s = m0.read_text(encoding="utf-8")
if "EnableImpeller" not in m0s:
    m0s = m0s.replace(
        "</application>",
        '        <meta-data android:name="io.flutter.embedding.android.EnableImpeller" android:value="false"/>\n    </application>',
        1,
    )
    m0.write_text(m0s, encoding="utf-8")

# --- Kendi güncelleme kurucumuz (ota_update yerine) ---
m = pathlib.Path("android/app/src/main/AndroidManifest.xml")
ms = m.read_text(encoding="utf-8")
if "aybk_files" not in ms:
    prov = (
        '        <provider android:name="androidx.core.content.FileProvider"\n'
        '            android:authorities="${applicationId}.aybk_files"\n'
        '            android:exported="false" android:grantUriPermissions="true">\n'
        '            <meta-data android:name="android.support.FILE_PROVIDER_PATHS"\n'
        '                android:resource="@xml/aybk_paths"/>\n'
        '        </provider>\n'
    )
    ms = ms.replace("</application>", prov + "    </application>", 1)
    m.write_text(ms, encoding="utf-8")
xd = pathlib.Path("android/app/src/main/res/xml")
xd.mkdir(parents=True, exist_ok=True)
(xd / "aybk_paths.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<paths>\n'
    '    <cache-path name="cache" path="."/>\n'
    '    <files-path name="files" path="."/>\n'
    '    <external-cache-path name="ecache" path="."/>\n</paths>\n',
    encoding="utf-8",
)
kt = list(pathlib.Path("android/app/src/main").rglob("MainActivity.kt"))
if not kt:
    print("HATA: MainActivity.kt bulunamadi")
    sys.exit(1)
pkg = re.search(r"^package\s+([\w.]+)", kt[0].read_text(encoding="utf-8"), re.M).group(1)
here = pathlib.Path(__file__).parent / "android"
for name in ("MainActivity", "PlayerActivity"):
    src = (here / (name + ".kt.tpl")).read_text(encoding="utf-8").replace("__PKG__", pkg)
    (kt[0].parent / (name + ".kt")).write_text(src, encoding="utf-8")

# TV oynatıcı etkinliği
ms = m.read_text(encoding="utf-8")
if "PlayerActivity" not in ms:
    act = (
        '        <activity android:name="' + pkg + '.PlayerActivity"\n'
        '            android:exported="false"\n'
        '            android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen"\n'
        '            android:screenOrientation="landscape"\n'
        '            android:configChanges="orientation|keyboard|keyboardHidden|screenSize|smallestScreenSize|screenLayout|uiMode"/>\n'
    )
    ms = ms.replace("</application>", act + "    </application>", 1)
    m.write_text(ms, encoding="utf-8")

# Android'in kendi oynatıcı bileşeni (Media3)
gs = g.read_text(encoding="utf-8")
if "media3-exoplayer" not in gs:
    gs = gs.replace(
        'coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")',
        'coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n'
        '    implementation("androidx.media3:media3-exoplayer:1.4.1")\n'
        '    implementation("androidx.media3:media3-exoplayer-hls:1.4.1")\n'
        '    implementation("androidx.media3:media3-ui:1.4.1")',
        1,
    )
    g.write_text(gs, encoding="utf-8")
print("Android manifest hazır")
