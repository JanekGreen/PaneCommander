# Specyfikacja funkcjonalna — PaneCommander (macOS)

Minimalistyczny, natywny, dwupanelowy eksplorator plików dla **macOS (Apple Silicon)** wzorowany na Total Commanderze. Zaprojektowany do codziennego użytku osobistego z naciskiem na **maksymalną wydajność**, obsługę klawiaturą oraz natywny wygląd macOS (tryb jasny i ciemny zgodny z systemem).

---

## 1. Cel i założenia projektowe

* **Platforma:** macOS 15+ (Apple Silicon native, `arm64`).
* **Technologia:** natywny **Swift + SwiftUI**, z wykorzystaniem komponentów **AppKit** tam, gdzie ma to kluczowe znaczenie dla wydajności lub natywności (`NSTableView` do list plików 120 Hz, `QLPreviewPanel` do QuickLook, `NSMetadataQuery` do Spotlight).
* **Filozofia UI:** natywny minimalizm macOS — brak paska bocznego (sidebara), brak zbędnych ikon i przeładowanych pasków narzędzi, subtelna typografia systemowa (`SF Pro` + `SF Mono` / `tabular-nums` dla rozmiarów i dat), pełne wsparcie dla systemowego trybu jasnego i ciemnego.
* **Klawiszologia:** układ inspirowany Total Commanderem (`Tab`, `Spacja`, `F1`, `F3`, `F5`, `⌥F5`, `F6`, `F7`, `⌥F7`, `F8`, `⌥F9`, `F12`) połączony z naturalnymi skrótami macOS (`⌘D`, `⌘F`, `⌘.`, `⌘L`, `⌘T`, `⌘W`, `⌘A`, `⌘=`).

---

## 2. Układ interfejsu (GUI)

Referencyjny, klikalny prototyp znajduje się w pliku [`docs/mockup.html`](./mockup.html).

### 2.1. Górny pasek tytułu (Unified Titlebar)
Minimalistyczny, zintegrowany z kontrolkami okna macOS:
* Po lewej: przyciski okna + nazwa aplikacji.
* Po prawej:
  * **Kolejka operacji** (widoczna dynamicznie, gdy działają lub zakończyły się operacje w tle — kliknięcie otwiera popover z paskami postępu).
  * **Ulubione (`⌘D`)** — otwiera rozbudowany popover (zamiast sidebara).
  * **Szukaj (`⌘F`)** — otwiera paletę wyszukiwania (Spotlight / dysk).
  * **`.dotfiles` (`⌘.`)** — przełącznik widoczności plików i katalogów ukrytych.

### 2.2. Dwa panele (50% / 50%)
* Wyraźne wizualne rozróżnienie **aktywnego panelu** (subtelna górna linia akcentu + aktywny fokus wiersza w kolorze systemowym `accentColor`) i **nieaktywnego panelu** (przygaszone tło zaznaczenia, jak w natywnym `NSTableView`).
* Każdy panel zawiera niezależnie:
  1. **Pasek zakładek (Tabs):** wiele kart na panel, przycisk `+` (`⌘T`), zamykanie `×` (`⌘W`).
  2. **Edytowalny pasek ścieżki (Breadcrumbs):** klikalne segmenty nawigujące do wybranego katalogu; kliknięcie wolnego miejsca, ikony edycji lub `⌘L` przełącza pasek w edytowalne pole tekstowe z zatwierdzaniem `Enter` i anulowaniem `Esc`. Wewnątrz archiwum wyświetla subtelny badge (`ZIP` / `RAR` / `7Z` / `TAR.GZ`), a w trybie wyników wyszukiwania badge `WYNIKI` (`SEARCH`).
  3. **Lista plików (Tabela):**
     * 5 kolumn widocznych domyślnie w MVP:
       1. `Nazwa` (ikona systemowa + nazwa pliku/katalogu)
       2. `Roz.` (rozszerzenie)
       3. `Rozmiar` (`<DIR>` dla katalogów, czytelne jednostki B/KB/MB/GB, wyrównanie do prawej)
       4. `Utworzono` (`URLResourceKey.creationDateKey`, wyrównanie do prawej)
       5. `Zmodyfikowano` (`URLResourceKey.contentModificationDateKey`, wyrównanie do prawej)
     * **Sortowanie:** kliknięcie dowolnego nagłówka kolumny sortuje rosnąco/malejąco (`↑`/`↓`) niezależnie dla każdej zakładki/panelu. Katalogi (oraz wpis `..`) są zawsze przypięte na górze listy.
  4. **Pasek szybkiego filtra (Quick Filter):** pojawia się automatycznie na dole aktywnego panelu po rozpoczęciu pisania na klawiaturze; w locie filtruje zawartość bieżącego katalogu (`Backspace` skraca filtr, `Esc` czyści).
  5. **Pasek statusu panelu:** liczba i łączny rozmiar zaznaczonych elementów, łączna liczba elementów w katalogu oraz wolne miejsce na wolumenie.

### 2.3. Dolny pasek klawiszy funkcyjnych
Dyskretny, natywnie ostylowany pasek skrótów (klikalny myszką i sterowany klawiaturą):
* `F3` Podgląd · `F5` Kopiuj · `F6` Przenieś · `F7` Nowy folder · `F8` Usuń (`⇧F8` Usuń trwale) · `F12` Terminal
* Przy przytrzymaniu klawisza `Shift` etykiety dynamicznie przełączają się na `⇧F6` Zmień nazwę, `⇧F7` Nowy plik i `⇧F8` Usuń trwale; przy przytrzymaniu `Option` — na `⌥F5` Spakuj ZIP, `⌥F7` Szukaj w panelu i `⌥F9` Rozpakuj.

---

## 3. Szczegółowe wymagania funkcjonalne (MVP)

### 3.1. Nawigacja i zaznaczanie
* `Tab` — przełączenie fokusu między lewym a prawym panelem.
* `⌘=` — otwarcie bieżącego katalogu (lub wnętrza archiwum) z aktywnego panelu w przeciwnym panelu (fokus pozostaje w aktywnym panelu).
* `↑` / `↓` — poruszanie kursorem po liście.
* `Enter` (lub dwuklik) — wejście do katalogu, wejście do archiwum (`.zip`, `.rar`, `.7z`, `.tar.gz` / `.tgz`) lub otwarcie pliku domyślną aplikacją macOS.
* `Backspace` — przejście do katalogu nadrzędnego (`..`), o ile nie jest aktywny szybki filtr.
* `Spacja` — zaznaczenie/odznaczenie bieżącego elementu (w stylu Total Commandera: wyróżnienie kolorem + automatyczne przesunięcie kursora o 1 wiersz w dół).
* `⌘A` / `⌘⇧A` — zaznaczenie wszystkich widocznych elementów w aktywnym panelu (z pominięciem `..` oraz z poszanowaniem `.dotfiles` i szybkiego filtra) / odznaczenie wszystkiego.
* `⌘.` — globalne pokazywanie/ukrywanie plików ukrytych (`.dotfiles`).
* `⌘L` — fokus i edycja ścieżki w aktywnym panelu.
* `⌘T` / `⌘W` — nowa zakładka / zamknięcie bieżącej zakładki w aktywnym panelu.

### 3.2. Rozbudowana lista Ulubionych (`⌘D`) — bez sidebara
Wzorowana na wyszukiwarce kart (popover z dwiema zakładkami):
* **Zakładka `Szukaj`:**
  * Automatyczny fokus na polu filtrowania po nazwie/ścieżce.
  * Nawigacja klawiaturą (`↑`/`↓`, `Enter`, `⌘Enter`, `Esc`).
  * Dwuliniowe wiersze: nazwa ulubionego katalogu + skrócona ścieżka (`~/...`) + badge `Karta #N` / `Aktywna karta`, jeśli folder jest już otwarty w aktywnym panelu.
  * **Logika otwierania (bez duplikatów):**
    * Jeśli wybrany folder jest **już otwarty** w którejkolwiek zakładce **aktywnego panelu** → przełączamy na istniejącą zakładkę.
    * Jeśli nie jest otwarty → otwieramy go w **bieżącej zakładce** aktywnego panelu.
    * `⌘Enter` — wymusza otwarcie w nowej zakładce.
  * Dynamiczna sekcja **`Dyski i wolumeny`** (widoczna wyłącznie wtedy, gdy podłączone są dyski zewnętrzne/wymienne/sieciowe) z przyciskiem **Wysuń ⏏**, który przed odmontowaniem zwalnia watchery i przenosi otwarte na nośniku karty do `~`.
  * Zwijana sekcja **`Ostatnio odwiedzane`** na dole popovera.
* **Zakładka `Organizuj`:**
  * Dodawanie bieżącego katalogu do ulubionych (także bezpośrednio skrótem **`⌘⇧D`**, jeżeli nie jest jeszcze na liście).
  * Zmiana kolejności (`↑`/`↓`) oraz usuwanie pozycji (`×`).
  * Persystencja listy ulubionych (np. JSON w `Application Support` / `UserDefaults`).

### 3.3. Operacje na plikach i kolejka w tle
Operacje działają na elementach zaznaczonych `Spacją` (lub na elemencie pod kursorem, jeśli nic nie jest zaznaczone). Katalogiem docelowym dla `F5`/`F6` jest bieżąca ścieżka **przeciwnego panelu**.
* **`F5` Kopiuj** — kopiowanie do przeciwnego panelu (z obsługą konfliktów nazw: nadpisz / pomiń / zachowaj oba).
* **`F6` Przenieś** — przenoszenie do przeciwnego panelu.
* **`⇧F6` (lub `Enter` w trybie edycji)** — szybka zmiana nazwy pliku/katalogu w miejscu (inline rename).
* **`F7` Nowy folder** — okno/sheet tworzenia nowego katalogu (z opcją tworzenia nowego pustego pliku, np. `⇧F7`).
* **`F8` Usuń do Kosza** — przenosi zaznaczone elementy (lub plik pod kursorem) do systemowego Kosza macOS (`FileManager.default.trashItem`) po krótkim potwierdzeniu (z dodatkową opcją usunięcia na stałe w tym samym oknie dialogowym).
* **`⇧F8` Usuń całkowicie (na stałe)** — bezpośrednie trwałe usunięcie z dysku z pominięciem Kosza (`FileManager.default.removeItem`), poprzedzone wyraźnym ostrzeżeniem (destructive alert) z listą/liczbą usuwanych elementów.
* **Drag & Drop (`NSTableView` + `NSPasteboard` `.fileURL`):** przeciąganie między panelami, bezpośrednio do podfolderów oraz z/do Findera i innych aplikacji macOS (domyślna semantyka macOS: ten sam wolumen = przenieś, `⌥` = kopiuj; inny wolumen = kopiuj, `⌘` = przenieś; przeciąganie zaznaczonych `Spacją` plików przenosi cały zestaw). Upuszczanie do wnętrza archiwów i wyników `⌥F7` jest zablokowane, natomiast przeciąganie *z* wyników `⌥F7` działa normalnie.
* **Kolejka operacji w tle (`FileOperationQueue`) — duże pliki i brak blokady UI:**
  * Wszystkie operacje I/O (kopiowanie, przenoszenie, usuwanie, pakowanie/rozpakowywanie) działają **w 100% asynchronicznie poza głównym wątkiem UI (`@MainActor`)** — interfejs pozostaje responsywny, a użytkownik może normalnie nawigować po panelach i dodawać kolejne zadania do kolejki.
  * **Szybka ścieżka APFS (ten sam wolumen):**
    * `F6` Przenoszenie: atomowe `FileManager.moveItem`.
    * `F5` Kopiowanie: natywne klonowanie copy-on-write (`copyfile` z `COPYFILE_CLONE`) — błyskawiczne nawet dla bardzo dużych plików.
  * **Duże pliki / różne wolumeny (np. dysk zewnętrzny, pendrive, SMB):**
    * Strumieniowe kopiowanie w tle (natywne `copyfile(3)` z callbackiem `COPYFILE_PROGRESS` lub buforowany odczyt/zapis w blokach 4–8 MB) — nigdy blokujące `FileManager.copyItem` bez postępu.
    * Realny postęp w bajtach/procentach, nazwa bieżącego pliku i orientacyjna prędkość (MB/s).
    * **Anulowanie w locie:** natychmiastowe przerwanie operacji z automatycznym usunięciem niekompletnego pliku docelowego.
  * **Zachowanie UI:**
    * Operacje krótsze niż ~300 ms kończą się cicho (odświeżenie panelu bez migania okien postępu).
    * Operacje dłuższe automatycznie pokazują aktywną pigułkę postępu w górnym pasku (np. `Kopiowanie 42%`), a po kliknięciu — popover kolejki z paskami postępu, prędkością i przyciskiem **Anuluj**.

### 3.4. Archiwa (`.zip`, `.rar`, `.7z`, `.tar.gz`)
* **Wchodzenie do środka `.zip`, `.rar`, `.7z` i `.tar.gz` / `.tgz`** jak do zwykłego katalogu (przeglądanie zawartości w trybie read-only w panelu z oznaczeniem `ZIP`, `RAR`, `7Z` lub `TAR.GZ` w breadcrumbs). Obsługa `.rar` i `.7z` realizowana jest przez wbudowane (zbundlowane) narzędzia `unar` / `lsar` (LGPL-2.1) z automatycznym fallbackiem do systemowego `/usr/bin/bsdtar` (`libarchive`), a `.tar.gz` / `.tgz` przez systemowy `/usr/bin/bsdtar`.
* **`⌥F5` Pakowanie do `.zip`** — spakowanie zaznaczonych plików/folderów (lub elementu pod kursorem) do archiwum `.zip` w przeciwnym (domyślnie) lub bieżącym panelu z oknem/sheetem nazwy archiwum. (Tworzenie `.rar`, `.7z` i `.tar.gz` nie jest częścią MVP — pakowanie pozostaje w formacie `.zip`.)
* **`⌥F9` Rozpakowywanie `.zip` / `.rar` / `.7z` / `.tar.gz`** — rozpakowanie zaznaczonego archiwum (lub całego archiwum pod kursorem) do katalogu docelowego w przeciwnym panelu (z opcją rozpakowania do podfolderu o nazwie archiwum; dla `foo.tar.gz` domyślnie `foo/`), obok kopiowania (`F5`) wybranych plików z wnętrza otwartego archiwum.

### 3.5. Podgląd, wyszukiwanie i integracje
* **`F3` Podgląd QuickLook:** natywny systemowy `QLPreviewPanel` (`Quartz.QuickLookUI`), obsługujący obrazy, PDF, kod, dokumenty, wideo bez zewnętrznych zależności.
* **`F12` Otwórz w Terminalu:** otwiera bieżący katalog aktywnego panelu w systemowym `Terminal.app` (lub skonfigurowanym edytorze/terminalu w przyszłości).
* **`F1` Lista skrótów klawiszowych:** otwiera wyszukiwalny arkusz (sheet) z pełną listą skrótów pogrupowanych tematycznie (również z menu `Pomoc` / `Help`).
* **`⌘F` Wyszukiwanie (Wariant A — Spotlight + dysk):**
  * Paleta wyszukiwania ograniczona domyślnie do drzewa bieżącego katalogu aktywnego panelu.
  * **Tryb domyślny:** systemowy indeks **Spotlight (`NSMetadataQuery`)** — błyskawiczne wyniki bez obciążania dysku.
  * **Tryb alternatywny (przełącznik w palecie):** **Skanowanie dysku (`FileManager.enumerator`)** — dla plików ukrytych i katalogów nieindeksowanych przez Spotlight (np. `.git`, `node_modules`).
  * Wybór wyniku (`Enter`) przenosi aktywny panel bezpośrednio do katalogu i ustawia kursor na znalezionym pliku, a przycisk **`Do panelu ⌘↵`** (`⌘Enter`) przenosi wyniki do listy w aktywnym panelu.
* **`⌥F7` Szukaj w panelu (*Feed to listbox*):**
  * Dolny pasek wyszukiwania (analogiczny do szybkiego filtra) uruchamiający rekurencyjne skanowanie dysku **zawsze z plikami i folderami ukrytymi** oraz prezentujący wyniki bezpośrednio w aktywnym panelu w **jednej kolumnie `Ścieżka`** (ikona + ścieżka względna względem katalogu startowego, z przygaszonym prefiksem katalogu, skracaniem długich ścieżek w środku, tooltipem z pełną ścieżką na dysku po najechaniu myszką, normalizacją Unicode NFC/NFD dla polskich znaków, sortowaniem po ścieżce, badge'em `WYNIKI` w breadcrumbs i wierszem `..` wracającym do katalogu startowego).
  * `Enter` (Opcja A) otwiera zwykły plik lub wychodzi z wyników i wchodzi do katalogu/archiwum; **`⌘Enter`** przechodzi do katalogu nadrzędnego pliku i zaznacza go kursorem (włączając `.dotfiles`, jeśli plik lub jego ścieżka są ukryte).
  * Na wynikach działają standardowe operacje (`Spacja`, `⌘A`, `F3`, `F5`, `⌥F5` ze wspólnym katalogiem bazowym, `F6`, `⇧F6` w miejscu, `F8`/`⇧F8`). `Esc` lub `Backspace` zamyka wyniki.

---

## 4. Zakres poza MVP (V2 — na później)

Aby wersja 1 powstała szybko i była stabilna, poniższe elementy odkładamy świadomie na kolejne etapy:
* Konfigurowanie widoczności i kolejności kolumn (PPM na nagłówek tabeli).
* Wyszukiwanie w treści plików.
* Konfiguracja własnego terminala/edytora pod `F12` (np. Ghostty, iTerm2, VS Code) oraz własnych skrótów klawiszowych.
* Tworzenie archiwów innych niż `.zip` (np. `.tar.gz`, `.7z`, `.rar`).
* Połączenia zdalne (SFTP/SMB) i porównywanie katalogów.
