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
print("Android manifest hazır")
