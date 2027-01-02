# PaneCommander

[English](#english) · [Polski](#polski)

![PaneCommander screenshot](docs/screenshot.jpg)

---

## English

A minimalist, native, dual-pane file explorer for **macOS 15+ (Apple Silicon `arm64`)** inspired by Total Commander. Built with **Swift 6 + SwiftUI** and targeted **AppKit** components (`NSTableView`, `QLPreviewPanel`, `NSMetadataQuery`) for maximum performance, full keyboard navigation, and native Light/Dark mode support.

### Key Features

* **Two independent panes (50% / 50%)** — virtualized `NSTableView` (120 Hz) with 5 sortable columns (`Nazwa` / Name, `Roz.` / Ext, `Rozmiar` / Size, `Utworzono` / Created, `Zmodyfikowano` / Modified), folders and `..` pinned at the top, and live filesystem watching (`DispatchSource` `O_EVTONLY`).
* **Home directory on launch** — both panes open in `~` by default.
* **Tabs, Breadcrumbs & Quick Filter** — multiple tabs per pane, clickable path segments with inline path editing (`⌘L`, supporting `~` and validation), and instant Quick Filter activated by typing directly in the list.
* **Bookmarks (`⌘D`) without a sidebar** — popover with `Szukaj` (Search) and `Organizuj` (Organize) tabs, open-tab deduplication badges (`Aktywna karta` / `Karta #N`), a dynamic **Drives & volumes** section with inline **Eject ⏏** buttons for external/removable drives, collapsible `Ostatnio odwiedzane` (Recent folders), and JSON persistence in `~/Library/Application Support/PaneCommander/bookmarks.json`.
* **Asynchronous Background Operation Queue (`FileOperationQueue`)**:
  * Copy (`F5`), move (`F6`), inline rename (`⇧F6`), new folder/file (`F7` / `⇧F7`), Trash (`F8`), and permanent delete (`⇧F8`).
  * APFS fast path (`COPYFILE_CLONE` / atomic `moveItem`) and 4 MB streaming copy with live byte progress, speed (MB/s), and mid-flight cancellation cleanup.
  * Name conflict resolution (`Nadpisz` / Overwrite, `Pomiń` / Skip, `Zachowaj oba` / Keep both).
  * Fast operations (<300 ms) finish silently; longer jobs automatically display a progress pill and queue popover in the toolbar.
  * **Drag & Drop** — drag files and `Space`-marked selections between panes, directly into subfolders, or to/from Finder and other macOS apps using native macOS semantics (same volume = move / `⌥` copy; cross-volume = copy / `⌘` move). Dragging *out* of `⌥F7` search results works; dropping *into* archives or search results is disabled.
* **`.zip`, `.rar`, `.7z`, and `.tar.gz` Archives**:
  * Browse inside `.zip`, `.rar`, `.7z`, and `.tar.gz` / `.tgz` archives in read-only mode with a format badge (`ZIP` / `RAR` / `7Z` / `TAR.GZ`) in breadcrumbs.
  * `.zip`: pure-Swift Central Directory reader (ZIP/ZIP64 + UTF-8) plus system `zip`, `ditto`, and `unzip`.
  * `.rar` / `.7z`: bundled **`unar` / `lsar`** binaries (LGPL-2.1-or-later) with automatic fallback to system `/usr/bin/bsdtar` (`libarchive`) and password-protected archive detection.
  * `.tar.gz` / `.tgz`: system `/usr/bin/bsdtar` (`libarchive`) with AppleDouble filtering and `./`-prefix normalization.
  * Pack to `.zip` (`⌥F5`), unpack full `.zip` / `.rar` / `.7z` / `.tar.gz` archives (`⌥F9`), and selectively extract entries from inside an open archive (`F5`).
* **Preview, Search & Integrations**:
  * Native **QuickLook (`F3`)** with live preview updates as you move with `↑` / `↓`.
  * **Terminal (`F12`)** — opens the active pane's directory in `Terminal.app`.
  * **Search (`⌘F`)** — **Spotlight (`NSMetadataQuery`)** mode and **Disk Scan (`FileManager.enumerator`)** mode with hidden file and `*` / `?` wildcard support, plus **`Feed to listbox (⌘↵)`** to load results directly into the active pane.
  * **Feed to Listbox (`⌥F7`)** — bottom inline recursive disk search (always including hidden files) showing results directly in the active pane as a single **`Path`** column with relative paths, dimmed directory prefix, middle truncation, full-path hover tooltips, and Unicode NFC/NFD matching; `Enter` opens files or enters folders/archives, and `⌘Enter` reveals the item in its parent folder.
  * **Keyboard Shortcuts Sheet (`F1`)** — filterable two-column reference overlay (also available in the `Help` menu).
* **Performance, Localization & Native Polish** — O(1) list versioning (`visibleEntriesVersion`) and cached status-bar counters verified on a **5,500-file** directory, automatic **English / Polish** localization following macOS system & per-app language settings, live Light/Dark mode appearance updates, and a dark-green **`PC`** macOS app icon.

### Requirements

* **macOS 15.0+** (Apple Silicon `arm64`)
* **Swift 6** (Xcode or Swift Command Line Tools)

### Build, Test & Install

#### Build and run with SwiftPM

```zsh
swift build
swift run
```

#### Unit tests

```zsh
swift test --disable-xctest --no-parallel
```

> **Note (Command Line Tools without full Xcode):** if `swift test` cannot locate `Testing.framework`, pass the CLT framework paths:
> ```zsh
> swift test --disable-xctest --no-parallel \
>   -Xswiftc -F -Xswiftc /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
>   -Xlinker -F -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
>   -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
>   -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib
> ```

#### Package as `.app` bundle (Apple Silicon)

Builds a `release` (`arm64`) executable, generates the icon if missing, copies `AppIcon.icns`, `Info.plist`, and bundled `unar` / `lsar`, ad-hoc signs the bundle, and verifies the signature:

```zsh
./Scripts/build_app.sh
```

> **Tip (persistent macOS Full Disk Access across rebuilds):** By default, the script ad-hoc signs (`-`). If you create a local self-signed Code Signing certificate named `PaneCommander Local` in Keychain Access, the script picks it up automatically so macOS remembers *Full Disk Access* after future rebuilds. You can also pass any signing identity explicitly:
> ```zsh
> CODESIGN_IDENTITY="My Cert Name" ./Scripts/build_app.sh
> ```

Install into `/Applications`:

```zsh
rm -rf /Applications/PaneCommander.app && cp -R "dist/PaneCommander.app" /Applications/
```

#### Regenerate the app icon

```zsh
swift Scripts/generate_icon.swift
# optionally save a 1024×1024 PNG preview:
swift Scripts/generate_icon.swift --preview /tmp/panecommander-icon-preview.png
```

### Keyboard Shortcuts

#### Navigation & Selection
| Shortcut | Action |
| :--- | :--- |
| `Tab` | Switch active pane (left ↔ right) |
| `⌘=` | Open active pane's folder (or archive) in the opposite pane |
| `↑` / `↓` | Move cursor |
| `Home` / `End` | Jump to top / bottom of list |
| `Enter` / `⌘↓` / double-click | Enter folder or archive (`.zip`, `.rar`, `.7z`, `.tar.gz`), or open file |
| `Backspace` / `⌘↑` | Shrink quick filter or navigate to parent directory (`..`) |
| `Space` | Toggle mark on item and advance cursor down |
| `⌘A` | Select all visible items in active pane (skips `..`) |
| `⌘⇧A` | Deselect all items in active pane |
| *Any printable key* | Start / append to Quick Filter |
| `Esc` | Clear Quick Filter / dismiss modal or inline editor |
| `⌘L` | Edit path in breadcrumbs (supports `~`, confirm with `Enter`) |

#### Tabs
| Shortcut | Action |
| :--- | :--- |
| `⌘T` | New tab in active pane |
| `⌘W` | Close active tab (window closes with `⌘⇧W`) |
| `⌘⇧]` / `⌃Tab` | Next tab in active pane |
| `⌘⇧[` / `⌃⇧Tab` | Previous tab in active pane |

#### Bookmarks, Search & View
| Shortcut | Action |
| :--- | :--- |
| `⌘D` | Bookmarks popover (`Enter` switches to existing tab or opens in current tab; `⌘Enter` forces new tab) |
| `⌘⇧D` | Add current folder to Bookmarks (if not already bookmarked) |
| `⌘F` | Search palette (Spotlight / Disk Scan; `⌘Enter` feeds results to pane) |
| `⌥F7` | Feed to Listbox — inline recursive disk search including hidden files directly in the active pane |
| `⌘Enter` *(in search results)* | Reveal highlighted result in its parent folder (auto-enables `.dotfiles` if hidden) |
| `⌘.` | Toggle hidden files (`.dotfiles`) |
| `⌘R` | Refresh active pane |
| `F3` | QuickLook preview |
| `F12` | Open current directory in `Terminal.app` |
| `F1` | Show keyboard shortcuts reference sheet |

#### File Operations & Archives
| Shortcut | Action |
| :--- | :--- |
| `F5` | Copy to opposite pane (or extract selected entries from inside an archive) |
| `⌥F5` | Pack selected items into a `.zip` archive |
| `⌥F9` | Unpack `.zip`, `.rar`, `.7z`, or `.tar.gz` archive under cursor |
| `F6` | Move to opposite pane |
| `⇧F6` | Inline rename |
| `F7` | New folder |
| `⇧F7` | New empty file |
| `F8` | Move to Trash (with confirmation and option to delete permanently) |
| `⇧F8` | Delete permanently (bypasses Trash) |

### Project Structure

```text
.
├── Package.swift
├── README.md
├── Scripts/
│   ├── build_app.sh              # Builds and ad-hoc signs dist/PaneCommander.app (arm64)
│   └── generate_icon.swift       # Generates dark-green "PC" icon → AppIcon.icns
├── Sources/PaneCommander/
│   ├── App/
│   │   ├── PaneCommanderApp.swift
│   │   └── AppState.swift
│   ├── Models/
│   │   ├── ArchiveLocation.swift
│   │   ├── Bookmark.swift
│   │   ├── FileEntry.swift
│   │   ├── FileOperationJob.swift
│   │   ├── KeyboardShortcutCatalog.swift
│   │   ├── PathResolver.swift
│   │   └── SortDescriptor.swift
│   ├── Resources/
│   │   ├── AppIcon.icns
│   │   ├── Localization/         # en.lproj / pl.lproj Localizable.strings
│   │   └── bin/                  # Bundled unar, lsar, and UNAR-LICENSE.txt
│   ├── Services/
│   │   ├── ArchiveService.swift
│   │   ├── BookmarksStore.swift
│   │   ├── DirectoryWatcher.swift
│   │   ├── FileOperationQueue.swift
│   │   ├── FileSystemService.swift
│   │   ├── IconProvider.swift
│   │   ├── Localization.swift
│   │   ├── QuickLookController.swift
│   │   ├── SpotlightSearchService.swift
│   │   ├── TerminalLauncher.swift
│   │   └── VolumesService.swift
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
│       ├── ShortcutsSheetView.swift
│       └── TabBarView.swift
├── Tests/PaneCommanderTests/     # 72 tests in 9 suites (Swift Testing)
└── docs/
    ├── mockup.html
    ├── plan.md
    ├── screenshot.jpg
    └── spec.md
```

### Bundled Third-Party Components

* **`unar` / `lsar`** ([The Unarchiver command-line tools](https://theunarchiver.com/command-line)) — native `arm64` binaries stored in `Sources/PaneCommander/Resources/bin/` and copied into `PaneCommander.app/Contents/Resources/bin/`.
  * **License:** LGPL-2.1-or-later — full text in [`Sources/PaneCommander/Resources/bin/UNAR-LICENSE.txt`](./Sources/PaneCommander/Resources/bin/UNAR-LICENSE.txt).
  * Creating `.rar` archives is not supported (RAR compression is proprietary — `⌥F5` packs to `.zip`).

### Project Documentation

*(Currently written in Polish.)*

* Functional specification: [`docs/spec.md`](./docs/spec.md)
* Implementation plan: [`docs/plan.md`](./docs/plan.md)
* Reference UI prototype: [`docs/mockup.html`](./docs/mockup.html)

---

## Polski

Minimalistyczny, natywny, dwupanelowy eksplorator plików dla **macOS 15+ (Apple Silicon `arm64`)** wzorowany na Total Commanderze. Zbudowany w **Swift 6 + SwiftUI** z wykorzystaniem komponentów **AppKit** (`NSTableView`, `QLPreviewPanel`, `NSMetadataQuery`) dla maksymalnej wydajności, pełnej obsługi klawiaturą oraz natywnego wyglądu systemowego (tryb jasny i ciemny).

### Najważniejsze funkcje

* **Dwa niezależne panele (50% / 50%)** — wirtualizowana tabela `NSTableView` (120 Hz) z 5 sortowalnymi kolumnami (`Nazwa`, `Roz.`, `Rozmiar`, `Utworzono`, `Zmodyfikowano`), katalogami i wpisem `..` przypiętymi na górze oraz automatycznym odświeżaniem zmian na dysku (`DispatchSource` `O_EVTONLY`).
* **Katalog domowy na start** — oba panele domyślnie otwierają się w `~`.
* **Zakładki, Breadcrumbs i Szybki filtr** — wiele kart w każdym panelu, klikalne segmenty ścieżki z trybem edycji (`⌘L`, obsługa `~` i walidacji) oraz automatyczny Quick Filter uruchamiany bezpośrednim pisaniem na liście.
* **Ulubione (`⌘D`) bez sidebara** — popover z zakładkami `Szukaj` i `Organizuj`, deduplikacją otwartych kart (`Aktywna karta` / `Karta #N`), dynamiczną sekcją **Dyski i wolumeny** z przyciskiem **Wysuń ⏏** dla podłączonych nośników zewnętrznych, zwijaną sekcją `Ostatnio odwiedzane` oraz zapisem w `~/Library/Application Support/PaneCommander/bookmarks.json`.
* **Asynchroniczna kolejka operacji w tle (`FileOperationQueue`)**:
  * Kopiowanie (`F5`), przenoszenie (`F6`), zmiana nazwy w miejscu (`⇧F6`), nowy folder/plik (`F7` / `⇧F7`), Kosz (`F8`) i trwałe usuwanie (`⇧F8`).
  * Szybka ścieżka APFS (`COPYFILE_CLONE` / atomowe `moveItem`) oraz strumieniowe kopiowanie blokami 4 MB z realnym postępem, prędkością (MB/s) i anulowaniem w locie.
  * Obsługa konfliktów nazw (`Nadpisz` / `Pomiń` / `Zachowaj oba`).
  * Krótkie operacje (<300 ms) kończą się cicho; dłuższe automatycznie pokazują pigułkę postępu i popover kolejki w pasku narzędzi.
  * **Drag & Drop** — przeciąganie plików i zaznaczeń (`Spacja`) między panelami, prosto do podfolderów oraz z/do Findera i innych aplikacji macOS z domyślną semantyką macOS (ten sam wolumen = przenieś / `⌥` kopiuj; inny wolumen = kopiuj / `⌘` przenieś). Przeciąganie *z* wyników `⌥F7` działa; upuszczanie *do* archiwów i wyników wyszukiwania jest zablokowane.
* **Archiwa `.zip`, `.rar`, `.7z` i `.tar.gz`**:
  * Wchodzenie do środka archiwów `.zip`, `.rar`, `.7z` oraz `.tar.gz` / `.tgz` w trybie read-only z badge'em formatu (`ZIP` / `RAR` / `7Z` / `TAR.GZ`) w breadcrumbs.
  * `.zip`: czysto-swiftowy parser Central Directory (ZIP/ZIP64 + UTF-8) oraz systemowe `zip`, `ditto`, `unzip`.
  * `.rar` / `.7z`: zbundlowane narzędzia **`unar` / `lsar`** (LGPL-2.1-or-later) z automatycznym fallbackiem do systemowego `/usr/bin/bsdtar` (`libarchive`) oraz ochroną przed archiwami na hasło.
  * `.tar.gz` / `.tgz`: systemowy `/usr/bin/bsdtar` (`libarchive`) z filtrowaniem metadanych AppleDouble i normalizacją prefiksu `./`.
  * Pakowanie do `.zip` (`⌥F5`), rozpakowywanie całego archiwum `.zip` / `.rar` / `.7z` / `.tar.gz` (`⌥F9`) oraz selektywne wypakowywanie zaznaczonych plików z wnętrza archiwum (`F5`).
* **Podgląd, wyszukiwanie i integracje**:
  * Natywny **QuickLook (`F3`)** z aktualizacją podglądu na żywo przy ruchu strzałkami `↑` / `↓`.
  * **Terminal (`F12`)** — otwiera bieżący katalog aktywnego panelu w `Terminal.app`.
  * **Wyszukiwanie (`⌘F`)** — tryb **Spotlight (`NSMetadataQuery`)** oraz **Skanowanie dysku (`FileManager.enumerator`)** z obsługą plików ukrytych i masek `*` / `?`, a także przycisk **`Do panelu (⌘↵)`** przenoszący wyniki do aktywnego panelu.
  * **Feed to Listbox (`⌥F7`)** — dolny pasek wyszukiwania rekurencyjnego (zawsze z plikami ukrytymi) prezentujący wyniki bezpośrednio w aktywnym panelu w jednej kolumnie **`Ścieżka`** ze ścieżkami względnymi, przygaszonym prefiksem katalogu, skracaniem w środku, tooltipem z pełną ścieżką po najechaniu i normalizacją Unicode NFC/NFD; `Enter` otwiera plik lub wchodzi do katalogu/archiwum, a `⌘Enter` pokazuje plik w jego folderze nadrzędnym.
  * **Lista skrótów klawiszowych (`F1`)** — wyszukiwalny dwukolumnowy arkusz referencyjny (dostępny także z menu `Pomoc` / `Help`).
* **Wydajność, lokalizacja i natywny wygląd** — O(1) wersjonowanie listy (`visibleEntriesVersion`) i cache liczników paska statusu sprawdzone na katalogu z **5 500 plikami**, automatyczna lokalizacja **Polski / Angielski** zgodna z językiem systemu macOS (również per aplikacja), dynamiczne reagowanie na przełączanie Light/Dark mode oraz ciemnozielona ikona aplikacji z białymi literami **`PC`**.

### Wymagania

* **macOS 15.0+** (Apple Silicon `arm64`)
* **Swift 6** (Xcode lub Swift Command Line Tools)

### Budowanie, testy i instalacja

#### Budowanie i uruchamianie z SwiftPM

```zsh
swift build
swift run
```

#### Testy jednostkowe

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

#### Pakowanie gotowej aplikacji `.app` (Apple Silicon)

Skrypt buduje binarkę `release` (`arm64`), generuje ikonę jeśli jej brakuje, kopiuje `AppIcon.icns`, `Info.plist` oraz zbundlowane narzędzia `unar` / `lsar`, podpisuje paczkę ad-hoc i weryfikuje podpis:

```zsh
./Scripts/build_app.sh
```

> **Wskazówka (trwały „Pełny dostęp do dysku” po przebudowaniu):** Domyślnie skrypt podpisuje aplikację ad-hoc (`-`). Jeśli utworzysz w *Dostępie do pęku kluczy* lokalny certyfikat podpisu kodu o nazwie `PaneCommander Local`, skrypt wykryje go automatycznie i macOS zapamięta uprawnienie *Pełny dostęp do dysku* także po kolejnych buildach. Możesz też wskazać dowolną inną tożsamość ręcznie:
> ```zsh
> CODESIGN_IDENTITY="Nazwa certyfikatu" ./Scripts/build_app.sh
> ```

Instalacja do `/Applications`:

```zsh
rm -rf /Applications/PaneCommander.app && cp -R "dist/PaneCommander.app" /Applications/
```

#### Ponowne wygenerowanie ikony aplikacji

```zsh
swift Scripts/generate_icon.swift
# opcjonalnie z podglądem PNG 1024×1024:
swift Scripts/generate_icon.swift --preview /tmp/panecommander-icon-preview.png
```

### Skróty klawiszowe

#### Nawigacja i zaznaczanie
| Skrót | Działanie |
| :--- | :--- |
| `Tab` | Przełączenie aktywnego panelu (lewy ↔ prawy) |
| `⌘=` | Otwórz katalog (lub archiwum) z aktywnego panelu w drugim panelu |
| `↑` / `↓` | Ruch kursorem po liście |
| `Home` / `End` | Skok na początek / koniec listy |
| `Enter` / `⌘↓` / dwuklik | Wejście do katalogu lub archiwum (`.zip`, `.rar`, `.7z`, `.tar.gz`), otwarcie pliku |
| `Backspace` / `⌘↑` | Skrócenie szybkiego filtra lub przejście do katalogu nadrzędnego (`..`) |
| `Spacja` | Zaznaczenie/odznaczenie elementu i przejście o wiersz niżej |
| `⌘A` | Zaznacz wszystkie widoczne elementy w aktywnym panelu (pomija `..`) |
| `⌘⇧A` | Odznacz wszystko w aktywnym panelu |
| *Dowolny znak* | Uruchomienie / dopisywanie do szybkiego filtra (`Quick Filter`) |
| `Esc` | Wyczyszczenie szybkiego filtra / zamknięcie modala lub edycji |
| `⌘L` | Edycja ścieżki w pasku breadcrumbs (obsługa `~`, zatwierdzenie `Enter`) |

#### Zakładki
| Skrót | Działanie |
| :--- | :--- |
| `⌘T` | Nowa karta w aktywnym panelu |
| `⌘W` | Zamknięcie bieżącej karty (okno zamyka `⌘⇧W`) |
| `⌘⇧]` / `⌃Tab` | Następna karta w aktywnym panelu |
| `⌘⇧[` / `⌃⇧Tab` | Poprzednia karta w aktywnym panelu |

#### Ulubione, wyszukiwanie i widok
| Skrót | Działanie |
| :--- | :--- |
| `⌘D` | Popover Ulubionych (`Enter` przełącza istniejącą kartę lub otwiera w bieżącej; `⌘Enter` wymusza nową kartę) |
| `⌘⇧D` | Dodaj bieżący katalog do Ulubionych (jeżeli jeszcze nie istnieje na liście) |
| `⌘F` | Paleta wyszukiwania (Spotlight / Skanowanie dysku; `⌘Enter` przenosi wyniki do panelu) |
| `⌥F7` | Feed to Listbox — wyszukiwanie rekurencyjne z ukrytymi plikami bezpośrednio w aktywnym panelu |
| `⌘Enter` *(w wynikach wyszukiwania)* | Pokaż zaznaczony wynik w folderze nadrzędnym (włącza `.dotfiles` dla ukrytych) |
| `⌘.` | Przełącznik widoczności plików ukrytych (`.dotfiles`) |
| `⌘R` | Odświeżenie aktywnego panelu |
| `F3` | Podgląd QuickLook |
| `F12` | Otwórz bieżący katalog w `Terminal.app` |
| `F1` | Pokaż listę wszystkich skrótów klawiszowych |

#### Operacje na plikach i archiwa
| Skrót | Działanie |
| :--- | :--- |
| `F5` | Kopiuj do przeciwnego panelu (lub wypakuj zaznaczone elementy z wnętrza archiwum) |
| `⌥F5` | Spakuj zaznaczone elementy do archiwum `.zip` |
| `⌥F9` | Rozpakuj archiwum `.zip`, `.rar`, `.7z` lub `.tar.gz` pod kursorem |
| `F6` | Przenieś do przeciwnego panelu |
| `⇧F6` | Zmiana nazwy w miejscu (inline rename) |
| `F7` | Nowy folder |
| `⇧F7` | Nowy pusty plik |
| `F8` | Usuń do Kosza (z potwierdzeniem i opcją trwałego usunięcia) |
| `⇧F8` | Usuń na stałe z pominięciem Kosza |

### Struktura projektu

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
│   │   ├── KeyboardShortcutCatalog.swift
│   │   ├── PathResolver.swift
│   │   └── SortDescriptor.swift
│   ├── Resources/
│   │   ├── AppIcon.icns
│   │   ├── Localization/         # en.lproj / pl.lproj Localizable.strings
│   │   └── bin/                  # Zbundlowane unar, lsar oraz UNAR-LICENSE.txt
│   ├── Services/
│   │   ├── ArchiveService.swift
│   │   ├── BookmarksStore.swift
│   │   ├── DirectoryWatcher.swift
│   │   ├── FileOperationQueue.swift
│   │   ├── FileSystemService.swift
│   │   ├── IconProvider.swift
│   │   ├── Localization.swift
│   │   ├── QuickLookController.swift
│   │   ├── SpotlightSearchService.swift
│   │   ├── TerminalLauncher.swift
│   │   └── VolumesService.swift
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
│       ├── ShortcutsSheetView.swift
│       └── TabBarView.swift
├── Tests/PaneCommanderTests/     # 72 testy w 9 zestawach (Swift Testing)
└── docs/
    ├── mockup.html
    ├── plan.md
    ├── screenshot.jpg
    └── spec.md
```

### Zbundlowane komponenty zewnętrzne

* **`unar` / `lsar`** ([The Unarchiver command-line tools](https://theunarchiver.com/command-line)) — natywne binarki `arm64` umieszczone w `Sources/PaneCommander/Resources/bin/` i kopiowane do `PaneCommander.app/Contents/Resources/bin/`.
  * **Licencja:** LGPL-2.1-or-later — pełna treść znajduje się w [`Sources/PaneCommander/Resources/bin/UNAR-LICENSE.txt`](./Sources/PaneCommander/Resources/bin/UNAR-LICENSE.txt).
  * Tworzenie archiwów `.rar` nie jest wspierane (algorytm kompresji RAR jest własnościowy — pakowanie pod `⌥F5` używa formatu `.zip`).

### Dokumentacja projektu

* Specyfikacja funkcjonalna: [`docs/spec.md`](./docs/spec.md)
* Plan implementacji: [`docs/plan.md`](./docs/plan.md)
* Referencyjny prototyp UI: [`docs/mockup.html`](./docs/mockup.html)
