"""iPhone sürümünün simgelerinden Android simgelerini, activity-alias satırlarını ve simge adlarını üretir."""
import pathlib, re
from PIL import Image, ImageDraw, ImageFilter

kok = pathlib.Path(__file__).resolve().parents[2]
res = kok / "Android/app/src/main/res"
kimlikler = []
for klasor in sorted((kok / "OlcStream/App/Assets.xcassets").glob("AppIcon*.appiconset")):
    ad = klasor.name.removeprefix("AppIcon").removeprefix("-").removesuffix(".appiconset") or "mor"
    kimlik = ad.replace("-", "_").replace("Koyu", "_koyu").lower()
    dosyalar = sorted(klasor.glob("*.png"))
    if not dosyalar: continue
    resim = Image.open(next((d for d in dosyalar if "koyu" not in d.name.lower() and "dark" not in d.name.lower()), dosyalar[0])).convert("RGB")
    # Android simgenin yalnızca ortadaki 72/108'ini gösterir, kalanı kayınca görünen zemindir.
    tam = resim.resize((432, 432), Image.LANCZOS).filter(ImageFilter.GaussianBlur(14))
    tam.paste(resim.resize((304, 304), Image.LANCZOS), (64, 64))
    tam.save(res / f"drawable-nodpi/tam_{kimlik}.webp", quality=82, method=6)
    kucuk = resim.resize((192, 192), Image.LANCZOS).convert("RGBA")
    maske = Image.new("L", (768, 768)); ImageDraw.Draw(maske).rounded_rectangle((0, 0, 767, 767), 170, fill=255)
    kucuk.putalpha(maske.resize((192, 192), Image.LANCZOS))
    kucuk.save(res / f"drawable-nodpi/kucuk_{kimlik}.webp", quality=82, method=6)
    (res / f"mipmap-anydpi-v26/ikon_{kimlik}.xml").write_text(f'''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/simge_zemin" />
    <foreground android:drawable="@drawable/tam_{kimlik}" />
</adaptive-icon>
''')
    kimlikler.append(kimlik)
(res / "values/simgeler.xml").write_text('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n' + "".join(f'    <item name="ikon_{k}" type="mipmap">@drawable/kucuk_{k}</item>\n' for k in kimlikler) + "</resources>\n")
manifest = kok / "Android/app/src/main/AndroidManifest.xml"
satirlar = "".join(f'''        <activity-alias android:name=".simge.{k}" android:enabled="{'true' if k == 'mor' else 'false'}" android:exported="true" android:icon="@mipmap/ikon_{k}" android:targetActivity=".MainActivity">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />
            </intent-filter>
            <meta-data android:name="android.app.shortcuts" android:resource="@xml/kisayollar" />
        </activity-alias>
''' for k in kimlikler)
metin = manifest.read_text()
metin = re.sub(r"        <!-- simgeler -->.*<!-- simgeler bitti -->\n", "", metin, flags=re.S)
ana = metin.index("        </activity>\n") + len("        </activity>\n")
manifest.write_text(metin[:ana] + "        <!-- simgeler -->\n" + satirlar + "        <!-- simgeler bitti -->\n" + metin[ana:])
adlar = "".join(f'    "{k}" to R.drawable.kucuk_{k},\n' for k in kimlikler)
(kok / "Android/app/src/main/kotlin/com/olcayaksoy01/olcstream/ui/IconPictures.kt").write_text(f'''package com.olcayaksoy01.olcstream.ui

import com.olcayaksoy01.olcstream.R

/** Simgelerin seçim sayfasındaki resimleri. Bu dosyayı Android/deneme/simgeler.py üretir. */
val iconPictures: Map<String, Int> = mapOf(
{adlar})
''')
print(len(kimlikler), kimlikler)
