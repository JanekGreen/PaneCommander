# Plan implementacji — PaneCommander (macOS / Swift + SwiftUI)

Ten dokument służy jako bezpośredni plan wykonania aplikacji na podstawie [`docs/spec.md`](./spec.md) oraz wizualnego wzorca [`docs/mockup.html`](./mockup.html). Przeznaczony do realizacji krok po kroku w osobnej sesji Antigravity.

---

## Założenia techniczne i architektura

* **Język i SDK:** Swift 6, macOS 15+ (Apple Silicon `arm64`).
* **System budowania:** Swift Package Manager (`Package.swift` z executable targetem + skrypt pakujący `.app` bundle, lub projekt Xcode — preferowany SwiftPM z generacją `.app`, żeby łatwo budować i testować z CLI `swift build` / `swift test`).
* **Architektura UI:**
  * **SwiftUI** dla struktury okna, paska tytułu, zakładek, breadcrumbs, popoverów (`Ulubione ⌘D`, `Kolejka`), palety `⌘F` i dolnego paska klawiszy `F3–F12`.
  * **AppKit (`NSViewRepresentable`)** tam, gdzie liczy się surowa wydajność i natywne zachowanie macOS:
    * `NSTableView` — wirtualizowana lista plików (płynne 120 Hz dla katalogów z tysiącami plików, precyzyjna kontrola klawiatury bez opóźnień SwiftUI `Table`).
    * `QLPreviewPanel` (`Quartz`) — natywny QuickLook pod `F3`.
    * `NSMetadataQuery` — natywny silnik Spotlight pod `⌘F`.
* **Zarządzanie stanem:** `@Observable` (Observation framework) z wyraźnym rozdzieleniem:
  * `AppState` (aktywny panel, `showHidden`, ulubione, ostatnio odwiedzane, kolejka operacji).
  * `PaneState` + `TabState` (ścieżka, historia, kursor, zaznaczone URL-e, filtr, kolumna i kierunek sortowania).
  * `FileSystemService` (asynchroniczne odczytywanie katalogów z `URLResourceKey`, monitorowanie zmian przez `DispatchSource.makeFileSystemObjectSource` / FSEvents).
  * `FileOperationQueue` (Swift `actor` zarządzający kolejką operacji kopiowania/przenoszenia/usuwania z raportowaniem postępu `AsyncStream`).

### Proponowana struktura katalogów

```text
Sources/PaneCommander/
├── App/
│   ├── PaneCommanderApp.swift
│   └── AppState.swift
├── Models/
│   ├── FileEntry.swift           # URL, name, ext, size, createdAt, modifiedAt, isDirectory, isHidden, isArchive
│   ├── SortDescriptor.swift      # SortColumn (name/ext/size/created/modified) + SortDirection
│   ├── Bookmark.swift            # Ulubione + ostatnio odwiedzane
│   └── FileOperationJob.swift    # Zadanie w kolejce (copy/move/delete/zip) + progress
├── Services/
│   ├── FileSystemService.swift   # Odczyt katalogów + resourceKeys + FSEvents watcher
│   ├── FileOperationQueue.swift  # Actor: kopiowanie/przenoszenie z postępem, konflikty, Kosz
│   ├── ArchiveService.swift      # Przeglądanie i rozpakowywanie (.zip/.rar/.7z/.tar.gz) oraz pakowanie .zip
│   ├── SpotlightSearchService.swift # NSMetadataQuery + fallback FileManager.enumerator
│   ├── QuickLookController.swift # Integracja z QLPreviewPanel
│   └── TerminalLauncher.swift    # Otwieranie bieżącego katalogu w Terminal.app (F12)
└── Views/
    ├── MainWindowView.swift      # Toolbar + HSplitView (2 panele) + FunctionKeyBar
    ├── PaneView.swift            # Tabs + Breadcrumbs + FileTableView + QuickFilter + StatusBar
    ├── FileTableView.swift       # NSViewRepresentable<NSTableView> (5 kolumn, sortowanie, klawiatura)
    ├── BreadcrumbsBar.swift      # Klikalne segmenty + tryb edycji ⌘L
    ├── BookmarksPopoverView.swift# Zakładki Szukaj / Organizuj + filtr + deduplikacja kart
    ├── SearchPaletteView.swift   # Modal ⌘F (Spotlight / Skanowanie dysku)
    ├── QueuePopoverView.swift    # Podgląd postępu operacji w tle
    └── FunctionKeyBar.swift      # Dolny pasek F3–F12
```

---

## Fazy implementacji

### Faza 0: Szkielet projektu i konfiguracja builda
* Inicjalizacja `Package.swift` (macOS 15+, Swift 6, target `PaneCommander` + target testowy `PaneCommanderTests`).
* Minimalne okno macOS ze stylem `.unified` / `.hiddenTitleBar`, wsparciem systemowego Light/Dark mode i pustym `HSplitView` dla dwóch paneli.
* **Kryterium ukończenia:** `swift build` kompiluje bez błędów i uruchamia puste dwupanelowe okno macOS.

### Faza 1: Rdzeń systemu plików, lista plików i sortowanie
* Model `FileEntry` z pobieraniem atrybutów w jednym zapytaniu `URL.resourceValues(forKeys:)` (`isDirectoryKey`, `isHiddenKey`, `fileSizeKey`, `creationDateKey`, `contentModificationDateKey`, `effectiveIconKey`).
* Implementacja `FileTableView` opartego o `NSTableView` z 5 kolumnami: `Nazwa`, `Roz.`, `Rozmiar`, `Utworzono`, `Zmodyfikowano`.
* Klikalne nagłówki kolumn z sortowaniem rosnąco/malejąco niezależnie per zakładka, z katalogami przypiętymi na górze i wpisem `..`.
* Obsługa podstawowej nawigacji klawiaturą: `↑`/`↓`, `Enter` (wejście do katalogu / otwarcie pliku), `Backspace` (katalog nadrzędny), `Tab` (zmiana aktywnego panelu), `Spacja` (zaznaczanie TC + ruch kursora w dół), `⌘.` (pliki ukryte).
* Testy jednostkowe dla sortowania (po wszystkich 5 kolumnach, w tym `creationDate` i `modificationDate`, z priorytetem folderów).
* **Kryterium ukończenia:** Możliwość szybkiego przeglądania prawdziwego dysku w obu panelach, sortowania po każdej z 5 kolumn i zaznaczania plików spacją.

### Faza 2: Zakładki, edytowalne breadcrumbs i szybki filtr
* Pasek zakładek w każdym panelu (`⌘T` nowa karta, `⌘W` zamknij, kliknięcie przełącza).
* `BreadcrumbsBar` — klikalne segmenty ścieżki + przełączanie w tryb edycji (`⌘L` / kliknięcie tła / ikona ołówka) z walidacją ścieżki i obsługą `~`.
* Szybki filtr (Quick Filter) — wpisywanie znaków na aktywnej liście otwiera pasek filtra na dole panelu i w locie zawęża listę (`Esc` czyści).
* Pasek statusu panelu (liczba zaznaczonych + łączny rozmiar + liczba elementów + wolne miejsce z `volumeAvailableCapacityForImportantUsageKey`).
* Automatyczne odświeżanie widoku przy zmianach na dysku (directory watcher).
* **Kryterium ukończenia:** Pełna, płynna nawigacja bez użycia myszy.

### Faza 3: Rozbudowane Ulubione (`⌘D`) z deduplikacją kart
* Persystencja ulubionych i ostatnio odwiedzanych katalogów (JSON w `~/Library/Application Support/PaneCommander/`).
* `BookmarksPopoverView` wzorowany na `docs/mockup.html`:
  * Dwie zakładki: `Szukaj` i `Organizuj`.
  * Auto-fokus pola wyszukiwania, nawigacja `↑`/`↓`, `Enter`, `⌘Enter`, `Esc`.
  * Oznaczanie folderów już otwartych w aktywnym panelu (`Karta #N` / `Aktywna karta`).
  * **Logika deduplikacji:** wybór folderu już otwartego w aktywnym panelu przełącza na tę zakładkę; w przeciwnym razie otwiera go w bieżącej zakładce (`⌘Enter` otwiera w nowej).
  * Zwijana sekcja `Ostatnio odwiedzane`.
  * Zakładka `Organizuj`: dodanie bieżącego katalogu, zmiana kolejności, usuwanie.
* Testy jednostkowe logiki dopasowania i przełączania kart.
* **Kryterium ukończenia:** Pełne działanie `⌘D` zgodne z mockupem v3.

### Faza 4: Operacje na plikach i kolejka w tle (`F5`, `F6`, `F7`, `F8`)
* `FileOperationQueue` (actor) realizujący wszystkie operacje I/O asynchronicznie poza `@MainActor` (zero blokowania UI):
  * Fast path na tym samym wolumenie APFS (`moveItem` dla przenoszenia, `copyfile` z `COPYFILE_CLONE` dla kopiowania copy-on-write).
  * Strumieniowe kopiowanie dużych plików między wolumenami (natywne `copyfile(3)` z `COPYFILE_PROGRESS` lub kopiowanie blokami 4–8 MB) z raportowaniem postępu w bajtach/procentach i prędkości (MB/s).
  * Natychmiastowe anulowanie zadania (`Task` cancellation / flaga przerwania w callbacku) wraz z posprzątaniem niekompletnego pliku docelowego.
  * Próg UI ~300 ms: krótkie operacje nie migają paskiem postępu; dłuższe automatycznie aktywują pigułkę postępu w górnym pasku i szczegóły w `QueuePopoverView`.
* Obsługa konfliktów nazw (sheet: Nadpisz / Pomiń / Zachowaj oba).
* `F7` Nowy folder (oraz opcjonalnie `⇧F7` nowy pusty plik), `⇧F6` inline rename.
* Usuwanie w dwóch pełnoprawnych trybach:
  * `F8` — przeniesienie do systemowego Kosza (`FileManager.default.trashItem`) z dialogiem potwierdzenia (i dodatkowym przyciskiem „Usuń na stałe”).
  * `⇧F8` — bezpośrednie trwałe usunięcie z pominięciem Kosza (`FileManager.default.removeItem`) z wyraźnym ostrzeżeniem destructive; dynamiczna zmiana etykiety przycisku `F8` na dolnym pasku po przytrzymaniu `Shift`.
* `QueuePopoverView` w górnym pasku z dynamiczną pigułką statusu i paskami postępu.
* Testy jednostkowe operacji na tymczasowym katalogu (`FileManager.default.temporaryDirectory`).
* **Kryterium ukończenia:** Bezpieczne kopiowanie, przenoszenie, tworzenie i usuwanie plików z podglądem postępu w tle.

### Faza 5: Podgląd QuickLook (`F3`), Terminal (`F12`) i Spotlight (`⌘F`)
* `QuickLookController` — integracja z `QLPreviewPanel` (`F3` otwiera/zamyka podgląd, strzałki `↑`/`↓` aktualizują podglądany plik na żywo).
* `TerminalLauncher` (`F12`) — otwiera `Terminal.app` z katalogiem roboczym aktywnego panelu.
* `SpotlightSearchService` (`⌘F`):
  * Domyślny tryb: `NSMetadataQuery` ze `searchScopes = [activeTabURL]` (błyskawiczne wyniki z indeksu Spotlight).
  * Tryb alternatywny: asynchroniczny `FileManager.enumerator` z obsługą plików ukrytych i anulowaniem `Task`.
  * Wybór wyniku zamyka paletę, przechodzi do katalogu i ustawia kursor na znalezionym pliku.
* **Kryterium ukończenia:** `F3`, `F12` i oba tryby `⌘F` działają płynnie i bez blokowania głównego wątku.

### Faza 6: Obsługa archiwów `.zip`, `.rar`, `.7z` i `.tar.gz`
* `ArchiveService`:
  * `.zip`: czysto-swiftowy parser Central Directory (ZIP/ZIP64 + UTF-8) oraz systemowe `zip` / `ditto` / `unzip`.
  * `.rar` i `.7z`: zbundlowane narzędzia `unar` / `lsar` (LGPL-2.1, zasoby `Sources/PaneCommander/Resources/bin/`) z automatycznym fallbackiem do systemowego `/usr/bin/bsdtar` (`libarchive`).
  * `.tar.gz` / `.tgz`: systemowy `/usr/bin/bsdtar` (`libarchive`) z filtrowaniem AppleDouble i normalizacją prefiksu `./`.
* Wirtualna nawigacja wewnątrz `.zip`, `.rar`, `.7z` i `.tar.gz` (wejście `Enter` jak do folderu, badge `ZIP` / `RAR` / `7Z` / `TAR.GZ` w breadcrumbs, wyjście przez `..` / `Backspace`).
* Skróty klawiszowe i operacje archiwów (realizowane asynchronicznie przez `FileOperationQueue` + pozycje w menu `Operacje`):
  * **`⌥F5`** — pakowanie zaznaczonych plików/folderów (lub elementu pod kursorem) do nowego archiwum `.zip` (sheet nazwy archiwum, domyślnie do przeciwnego panelu).
  * **`⌥F9`** — rozpakowywanie całego zaznaczonego archiwum `.zip` / `.rar` / `.7z` / `.tar.gz` (lub archiwum pod kursorem) do przeciwnego panelu (z opcją rozpakowania do podfolderu o nazwie archiwum).
  * **`F5`** — kopiowanie/rozpakowywanie wybranych plików z wnętrza otwartego archiwum do przeciwnego panelu.
* **Kryterium ukończenia:** Przeglądanie i rozpakowywanie (`.zip`, `.rar`, `.7z`, `.tar.gz` przez `⌥F9` / `F5`) oraz tworzenie archiwów `.zip` (`⌥F5`) działa bez opuszczania eksploratora.

### Faza 7: Szlify, wydajność i pakowanie `.app`
* Audyt wydajności na katalogu z >5 000 plików (płynne przewijanie, O(1) wersjonowanie `visibleEntriesVersion` i cache liczników paska statusu, brak blokad UI).
* Weryfikacja trybu jasnego i ciemnego macOS (`viewDidChangeEffectiveAppearance` w `CommanderRowView`) oraz skrótów klawiszowych (brak kradzieży `Tab` przez menu w modalach/formularzach).
* Generator ciemnozielonej ikony z białymi literami `PC` (`Scripts/generate_icon.swift` → `Sources/PaneCommander/Resources/AppIcon.icns`).
* Skrypt budujący gotowy bundle `dist/PaneCommander.app` (`Scripts/build_app.sh` — Apple Silicon `arm64`, z `AppIcon.icns`, `Info.plist`, podpisem ad-hoc oraz kopiowaniem `Sources/PaneCommander/Resources/bin/{unar,lsar,UNAR-LICENSE.txt}` do `Contents/Resources/bin/`) gotowy do skopiowania do `/Applications`.
* **Kryterium ukończenia:** Stabilna, codzienna aplikacja gotowa do uruchomienia z `/Applications`.
