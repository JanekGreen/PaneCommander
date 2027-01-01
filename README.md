# PaneCommander

Minimalistyczny, natywny, dwupanelowy eksplorator plików dla **macOS 15+ (Apple Silicon `arm64`)** wzorowany na Total Commanderze. Zbudowany w **Swift 6 + SwiftUI** z wykorzystaniem komponentów **AppKit** (`NSTableView`, `QLPreviewPanel`, `NSMetadataQuery`) dla maksymalnej wydajności, pełnej obsługi klawiaturą oraz natywnego wyglądu systemowego (tryb jasny i ciemny).

---

## Najważniejsze funkcje

* **Dwa niezależne panele (50% / 50%)** — wirtualizowana tabela `NSTableView` (120 Hz) z 5 sortowalnymi kolumnami (`Nazwa`, `Roz.`, `Rozmiar`, `Utworzono`, `Zmodyfikowano`), katalogami i wpisem `..` przypiętymi na górze oraz automatycznym odświeżaniem zmian na dysku (`DispatchSource` `O_EVTONLY`).
* **Katalog domowy na start** — oba panele domyślnie otwierają się w `~`.
* **Zakładki, Breadcrumbs i Szybki filtr** — wiele kart w każdym panelu, klikalne segmenty ścieżki z trybem edycji (`⌘L`, obsługa `~` i walidacji) oraz automatyczny Quick Filter uruchamiany bezpośrednim pisaniem na liście.
* **Ulubione (`⌘D`) bez sidebara** — popover z zakładkami `Szukaj` i `Organizuj`, deduplikacją otwartych kart (`Aktywna karta` / `Karta #N`), zwijaną sekcją `Ostatnio odwiedzane` oraz zapisem w `~/Library/Application Support/PaneCommander/bookmarks.json`.
* **Asynchroniczna kolejka operacji w tle (`FileOperationQueue`)**:
  * Kopiowanie (`F5`), przenoszenie (`F6`), zmiana nazwy w miejscu (`⇧F6`), nowy folder/plik (`F7` / `⇧F7`), Kosz (`F8`) i trwałe usuwanie (`⇧F8`).
  * Szybka ścieżka APFS (`COPYFILE_CLONE` / atomowe `moveItem`) oraz strumieniowe kopiowanie blokami 4 MB z realnym postępem, prędkością (MB/s) i anulowaniem w locie.
  * Obsługa konfliktów nazw (`Nadpisz` / `Pomiń` / `Zachowaj oba`).
  * Krótkie operacje (<300 ms) kończą się cicho; dłuższe automatycznie pokazują pigułkę postępu i popover kolejki w pasku narzędzi.
* **Archiwa `.zip` i `.rar`**:
  * Wchodzenie do środka archiwów `.zip` i `.rar` w trybie read-only z badge'em `ZIP` / `RAR` w breadcrumbs.
  * `.zip`: czysto-swiftowy parser Central Directory (ZIP/ZIP64 + UTF-8) oraz systemowe `zip`, `ditto`, `unzip`.
  * `.rar`: zbundlowane narzędzia **`unar` / `lsar`** (LGPL-2.1-or-later) z automatycznym fallbackiem do systemowego `/usr/bin/bsdtar` (`libarchive`) oraz ochroną przed archiwami na hasło.
  * Pakowanie do `.zip` (`⌥F5`), rozpakowywanie całego archiwum `.zip` / `.rar` (`⌥F9`) oraz selektywne wypakowywanie zaznaczonych plików z wnętrza archiwum (`F5`).
* **Podgląd, wyszukiwanie i integracje**:
  * Natywny **QuickLook (`F3`)** z aktualizacją podglądu na żywo przy ruchu strzałkami `↑` / `↓`.
  * **Terminal (`F12`)** — otwiera bieżący katalog aktywnego panelu w `Terminal.app`.
  * **Wyszukiwanie (`⌘F`)** — tryb **Spotlight (`NSMetadataQuery`)** oraz **Skanowanie dysku (`FileManager.enumerator`)** z obsługą plików ukrytych i masek `*` / `?`.
* **Wydajność i natywny wygląd** — O(1) wersjonowanie listy (`visibleEntriesVersion`) i cache liczników paska statusu sprawdzone na katalogu z **5 500 plikami**, dynamiczne reagowanie na przełączanie Light/Dark mode oraz ciemnozielona ikona aplikacji z białymi literami **`PC`**.

---

## Wymagania

* **macOS 15.0+** (Apple Silicon `arm64`)
* **Swift 6** (Xcode lub Swift Command Line Tools)

---

## Budowanie, testy i instalacja

### Budowanie i uruchamianie z SwiftPM

```zsh
swift build
swift run
```

### Testy jednostkowe

```zsh
swift test --disable-xctest --no-parallel
```

> **Uwaga (tylko Command Line Tools bez pełnego Xcode):** jeśli `swift test` nie znajduje `Testing.framework`, przekaż ścieżki frameworków CLT:
> ```zsh
> swift test --disable-xctest --no-parallel \
>   -Xswiftc -F -Xswiftc /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
>   -Xlinker -F -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
>   -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
>   -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib
> ```

### Pakowanie gotowej aplikacji `.app` (Apple Silicon)

Skrypt buduje binarkę `release` (`arm64`), generuje ikonę jeśli jej brakuje, kopiuje `AppIcon.icns`, `Info.plist` oraz zbundlowane narzędzia `unar` / `lsar`, podpisuje paczkę ad-hoc i weryfikuje podpis:

```zsh
./Scripts/build_app.sh
```

Instalacja do `/Applications`:

```zsh
rm -rf /Applications/PaneCommander.app && cp -R "dist/PaneCommander.app" /Applications/
```

### Ponowne wygenerowanie ikony aplikacji

```zsh
swift Scripts/generate_icon.swift
# opcjonalnie z podglądem PNG 1024×1024:
swift Scripts/generate_icon.swift --preview /tmp/panecommander-icon-preview.png
```

---

## Skróty klawiszowe

### Nawigacja i zaznaczanie
| Skrót | Działanie |
| :--- | :--- |
| `Tab` | Przełączenie aktywnego panelu (lewy ↔ prawy) |
| `↑` / `↓` | Ruch kursorem po liście |
| `Home` / `End` | Skok na początek / koniec listy |
| `Enter` / `⌘↓` / dwuklik | Wejście do katalogu lub archiwum (`.zip` / `.rar`), otwarcie pliku |
| `Backspace` / `⌘↑` | Skrócenie szybkiego filtra lub przejście do katalogu nadrzędnego (`..`) |
| `Spacja` | Zaznaczenie/odznaczenie elementu i przejście o wiersz niżej |
| *Dowolny znak* | Uruchomienie / dopisywanie do szybkiego filtra (`Quick Filter`) |
| `Esc` | Wyczyszczenie szybkiego filtra / zamknięcie modala lub edycji |
| `⌘L` | Edycja ścieżki w pasku breadcrumbs (obsługa `~`, zatwierdzenie `Enter`) |

### Zakładki
| Skrót | Działanie |
| :--- | :--- |
| `⌘T` | Nowa karta w aktywnym panelu |
| `⌘W` | Zamknięcie bieżącej karty (okno zamyka `⌘⇧W`) |
| `⌘⇧]` / `⌃Tab` | Następna karta w aktywnym panelu |
| `⌘⇧[` / `⌃⇧Tab` | Poprzednia karta w aktywnym panelu |

### Ulubione, wyszukiwanie i widok
| Skrót | Działanie |
| :--- | :--- |
| `⌘D` | Popover Ulubionych (`Enter` przełącza istniejącą kartę lub otwiera w bieżącej; `⌘Enter` wymusza nową kartę) |
| `⌘F` | Paleta wyszukiwania (Spotlight / Skanowanie dysku) |
| `⌘.` | Przełącznik widoczności plików ukrytych (`.dotfiles`) |
| `⌘R` | Odświeżenie aktywnego panelu |
| `F3` | Podgląd QuickLook |
| `F12` | Otwórz bieżący katalog w `Terminal.app` |

### Operacje na plikach i archiwa
| Skrót | Działanie |
| :--- | :--- |
| `F5` | Kopiuj do przeciwnego panelu (lub wypakuj zaznaczone elementy z wnętrza archiwum) |
| `⌥F5` | Spakuj zaznaczone elementy do archiwum `.zip` |
| `⌥F9` | Rozpakuj archiwum `.zip` lub `.rar` pod kursorem |
| `F6` | Przenieś do przeciwnego panelu |
| `⇧F6` | Zmiana nazwy w miejscu (inline rename) |
| `F7` | Nowy folder |
| `⇧F7` | Nowy pusty plik |
| `F8` | Usuń do Kosza (z potwierdzeniem i opcją trwałego usunięcia) |
| `⇧F8` | Usuń na stałe z pominięciem Kosza |

---

## Struktura projektu

```text
.
├── Package.swift
├── README.md
├── Scripts/
│   ├── build_app.sh              # Budowa i ad-hoc podpis dist/PaneCommander.app (arm64)
│   └── generate_icon.swift       # Generator ciemnozielonej ikony "PC" → AppIcon.icns
├── Sources/PaneCommander/
│   ├── App/
│   │   ├── PaneCommanderApp.swift
│   │   └── AppState.swift
│   ├── Models/
│   │   ├── ArchiveLocation.swift
│   │   ├── Bookmark.swift
│   │   ├── FileEntry.swift
│   │   ├── FileOperationJob.swift
│   │   ├── PathResolver.swift
│   │   └── SortDescriptor.swift
│   ├── Resources/
│   │   ├── AppIcon.icns
│   │   └── bin/                  # Zbundlowane unar, lsar oraz UNAR-LICENSE.txt
│   ├── Services/
│   │   ├── ArchiveService.swift
│   │   ├── BookmarksStore.swift
│   │   ├── DirectoryWatcher.swift
│   │   ├── FileOperationQueue.swift
│   │   ├── FileSystemService.swift
│   │   ├── IconProvider.swift
│   │   ├── QuickLookController.swift
│   │   ├── SpotlightSearchService.swift
│   │   └── TerminalLauncher.swift
│   └── Views/
│       ├── ArchiveSheets.swift
│       ├── BookmarksPopoverView.swift
│       ├── BreadcrumbsBar.swift
│       ├── FileOperationSheets.swift
│       ├── FileTableView.swift
│       ├── FunctionKeyBar.swift
│       ├── MainWindowView.swift
│       ├── PaneView.swift
│       ├── QueuePopoverView.swift
│       ├── SearchPaletteView.swift
│       └── TabBarView.swift
├── Tests/PaneCommanderTests/     # 51 testów w 8 zestawach (Swift Testing)
└── docs/
    ├── mockup.html
    ├── plan.md
    └── spec.md
```

---

## Zbundlowane komponenty zewnętrzne

* **`unar` / `lsar`** ([The Unarchiver command-line tools](https://theunarchiver.com/command-line)) — natywne binarki `arm64` umieszczone w `Sources/PaneCommander/Resources/bin/` i kopiowane do `PaneCommander.app/Contents/Resources/bin/`.
  * **Licencja:** LGPL-2.1-or-later — pełna treść znajduje się w [`Sources/PaneCommander/Resources/bin/UNAR-LICENSE.txt`](./Sources/PaneCommander/Resources/bin/UNAR-LICENSE.txt).
  * Tworzenie archiwów `.rar` nie jest wspierane (algorytm kompresji RAR jest własnościowy — pakowanie pod `⌥F5` używa formatu `.zip`).

---

## Dokumentacja projektu

* Specyfikacja funkcjonalna: [`docs/spec.md`](./docs/spec.md)
* Plan implementacji: [`docs/plan.md`](./docs/plan.md)
* Referencyjny prototyp UI: [`docs/mockup.html`](./docs/mockup.html)
