# PDF Prés

Kicsi, natív macOS app PDF-ek tömörítéséhez. Egy csúszkával állíthatod a méret és a minőség arányát.

## Követelmények

- macOS 14 (Sonoma) vagy újabb
- Xcode 16 vagy újabb

## Fordítás és futtatás

1. Klónozd a repót, és nyisd meg a `PDFPres.xcodeproj` fájlt Xcode-ban.
2. Válaszd ki a **PDFPres** sémát és a **My Mac** célt.
3. Nyomd meg a ⌘R-t.

A projekt helyi aláírást használ (Sign to Run Locally), így fejlesztői fiók nélkül is fut a saját gépeden.

Az App Sandbox ki van kapcsolva, hogy az app az eredeti fájl mellé is menthessen. App Store-os terjesztéshez vissza kellene kapcsolni, és mappánként engedélyt kérni.

Az app-ikon forrása a `design/AppIcon.svg` fájl.

## Használat

1. Húzz egy PDF-et az ablakba (vagy a Dock ikonra), esetleg használd a ⌘O-t.
2. A csúszkával válaszd ki a méret és a minőség arányát. Az eredmény mérete és az előnézet automatikusan frissül.
3. Vagy adj meg **célméretet**: kattints a 300 KB / 500 KB / 750 KB / 1 MB / 1,5 MB / 2 MB / 5 MB / 10 MB / 25 MB gombok egyikére, vagy írj be egy saját értéket. Az app megkeresi a legjobb minőséget, ami még belefér, és a csúszkát is oda állítja. Ha a cél nem érhető el, a legkisebb elérhető változatot mutatja, és ezt jelzi is.
4. Mentsd el:
   - **Mentés az eredeti mellé** (⇧⌘S vagy Enter): egy lépésben, „név_T.pdf” néven, az eredeti fájl mappájába;
   - **Mentés másként…** (⌘S): mentési ablakkal, tetszőleges helyre és névre.

   Ha már létezik ilyen nevű fájl, az app nem írja felül, hanem „név_2_T.pdf” stb. nevet ad.

## Fekete-fehér

A **Fekete-fehér (szürkeárnyalatos)** kapcsoló a színes képeket és szöveget szürkévé alakítja, a macOS beépített „Gray Tone” szűrőjével, a tömörítéssel egy lépésben. Ilyenkor az app oldalanként rajzolja újra a PDF-et, ezért a linkek és könyvjelzők nem maradnak meg. Szkennelt dokumentumoknál ez sokat csökkent a méreten. Célméret-keresésnél is működik: ilyenkor a szürke változathoz keresi a legjobb minőséget.

## Metaadatok

A bal oldali **Metaadatok** részben (kattints rá a lenyitáshoz) választhatsz:

- **Megtartás**: minden marad a régiben;
- **Törlés**: kiveszi a címet, a szerzőt, a tárgyat és a kulcsszavakat;
- **Átírás**: egyfájlos módban mind a négy mező szerkeszthető (az eredeti értékekkel kitöltve); többfájlos módban a szerző, a tárgy és a kulcsszavak, a címek fájlonként megmaradnak.

Egyfájlos módban a metaadatok mentéskor kerülnek a fájlba (ilyenkor a mentés egy újabb tömörítést futtat ugyanazzal a beállítással). Többfájlos módban a tömörítéssel együtt.

## Finder jobb klikk

Jelölj ki egy vagy több PDF-et a Finderben, kattints jobb gombbal, és válaszd a **Szolgáltatások → Tömörítés PDF Prés-sel** menüpontot (ha kevés szolgáltatás van, közvetlenül a menü alján látszik). Az app megnyílik a kijelölt fájlokkal.

Ha nem látszik a menüpont: az appnak az Applications mappában kell lennie, és egyszer el kell indítani. Ha még mindig hiányzik, a **Rendszerbeállítások → Billentyűzet → Billentyűparancsok → Szolgáltatások → Fájlok és mappák** alatt kapcsold be.

## Előtte/utána összehasonlítás

Az előnézet fölötti kapcsolóval válthatsz: **Tömörített**, **Eredeti** vagy **Egymás mellett**. Egymás melletti nézetben a két oldal együtt görget és nagyít, így ugyanazt a részletet látod mindkettőn. Nagyítás: ⌘+ / ⌘−, vagy csippentés a trackpaden. Visszaállítás teljes szélességre: ⌘0 vagy **Illesztés**.

Újratömörítéskor a korábbi eredmény addig látszik, amíg az új el nem készül, és a nézet ugyanott marad, ahol voltál.

Többfájlos módban dupla kattintással nyithatsz meg egy fájlt összehasonlításra.

## Több fájl egyszerre

Ha egyszerre több PDF-et húzol be (vagy jelölsz ki megnyitáskor), az app többfájlos módba vált:

1. Állítsd be a csúszkát (minőség szerint), vagy kattints egy célméret gombra (fájlonként legfeljebb ennyi). Mindig az számít, amelyiket utoljára használtad; az indítás gomb fölött látszik, mi van beállítva.
2. Kattints a **Tömörítés indítása** gombra. A fájlok egymás után készülnek el, a táblázat mutatja az eredményt.
3. Mentés:
   - **Mentés az eredetik mellé** (⇧⌘S vagy Enter): mindegyik fájl a saját eredetije mellé kerül;
   - **Mentés mappába…** (⌘S): egy választott mappába kerül az összes.

   A fájlok „név_T.pdf” néven mentődnek (ha már létezik ilyen, akkor „név_2_T.pdf”). Ami nem lett kisebb, azt kihagyja.

További PDF-eket bármikor behúzhatsz a listába. Dupla kattintással egy fájl egyfájlos módban nyílik meg finomhangolásra, a Delete billentyű pedig eltávolítja a kijelölteket.

## Hogyan tömörít?

A PDF-ek méretét szinte mindig a képek adják. Az app ezeket JPEG-be tömöríti újra, és a csúszka szerint le is kicsinyíti őket. Ehhez a macOS saját Quartz szűrőjét használja (ugyanaz a technika, mint az Előnézet „Fájlméret csökkentése” szűrője). A szöveg és a vektoros rajzok nem változnak, ezért élesek maradnak.

| Csúszka | JPEG minőség | Képek max. mérete |
|---|---|---|
| bal szél (legkisebb) | 10% | 600 px |
| közép | 55% | ~2050 px |
| jobb szél (legjobb) | 90% | 3500 px |

Két módszert próbál ki, és a jobbat tartja meg:

- **A)** PDFKit újraírás: megmaradnak a linkek, könyvjelzők és űrlapmezők.
- **B)** Oldalankénti újrarajzolás: csak akkor fut, ha az A) nem hoz legalább 10% csökkenést. Ilyenkor a linkek és könyvjelzők elveszhetnek, ezt az app jelzi.

A célméret-keresés először a legjobb, majd a legkisebb beállítást próbálja ki, utána felezéses kereséssel legfeljebb 5 további lépésben közelít. Nagy fájloknál ez néhány másodpercig is eltarthat.

Ha a PDF már tömör, és egyik módszer sem kisebb az eredetinél, a mentés le van tiltva.

## Fájlok

- `PDFPres/PDFCompressor.swift`: maga a tömörítés
- `PDFPres/CompressorModel.swift`: állapot, háttérben futó tömörítés, megnyitás és mentés
- `PDFPres/ContentView.swift`: felület (ejtőzóna, csúszka, eredmény)
- `PDFPres/CompareView.swift`: előtte/utána összehasonlítás, összehangolt görgetés és nagyítás
- `PDFPres/TargetSearch.swift`: célméret-keresés (közös az egy- és többfájlos módban)
- `PDFPres/TargetSizeViews.swift`: célméret gombok és saját érték mező
- `PDFPres/BatchModel.swift`, `PDFPres/BatchView.swift`: többfájlos mód
- `PDFPres/AppModel.swift`: egy- vagy többfájlos mód kiválasztása, megnyitás, mentés
- `PDFPres/Metadata.swift`, `PDFPres/MetadataViews.swift`: metaadatok törlése, átírása
- `PDFPres/OutputNaming.swift`: a mentett fájlok elnevezése (név_T.pdf)
- `PDFPres/PDFPresApp.swift`: app belépési pont, menük, névjegy, Finder szolgáltatás
