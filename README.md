# Poznámkovač (kočičí verze)

Aplikace pro uzivatele
: ukládání zdrojů (pracovní listy, odkazy, PDF, fotky) k autorům, dílům, směrům, žánrům a slohovým útvarům.

## Záměr

- **Platformy:** Android, iOS a web pro PC, funguje i offline
- **Backend:** Rust, vlastní hostovaný server
- **Bloky:** typy bloků (autor, dílo, směr, žánr, …) si uživatel definuje sám, včetně vlastních polí
- **UI:** hledání nahoře na úvodní obrazovce, pod ním naposled otevřené bloky; každý blok má vlastní stránku s nadbloky, podbloky a soubory

## Knihy a čtečka (plán)

Kniha je další typ bloku, navázaný na dílo a autora.

1. **Knihy a poznámky**
   - přidání podle názvu nebo ISBN, případně skenem čárového kódu; starší knihy ISBN nemají, proto musí fungovat i hledání podle názvu
   - údaje z katalogu Národní knihovny ČR (Z39.50, dotazuje se backend), záložně Open Library a Google Books
   - poznámky k tištěné knize s ručně zadaným číslem strany
2. **Čtečka EPUB**
   - offline čtení, záložky, velikost písma, režimy Den / Sépie / Noc, import vlastních EPUB souborů
   - EPUB nemá pevné stránky, poznámka se proto kotví k místu v textu (EPUB CFI)
   - poznámky z e-knihy i z tištěné knihy jsou v jednom seznamu a prohledávají se
3. **Stahování volných e-knih**
   - hlavní zdroj: volně dostupné tituly Městské knihovny v Praze; tituly jen pro registrované čtenáře se nestahují, appka na ně jen odkáže
   - **otevřené:** veřejné API knihovny jsme zatím nenašli. Náhradní řešení je otevřít stránku knihy a stažený EPUB naimportovat; před automatickým stahováním se zeptat knihovny

## Obsah

- `design/` – mockupy kočičí verze (úvod, blok, vyhledávání, přidání knihy, detail knihy, čtečka, webové rozhraní) exportované z Claude Design. Obrázky a skripty návrhového nástroje (`/_blob/…`, `support.js`) v repu nejsou, takže se soubory zobrazí bez nich.

## Licence

[PolyForm Noncommercial 1.0.0](LICENSE.md): kód i návrhy můžeš volně používat, upravovat a sdílet pro nekomerční účely (osobní použití, školy, výzkum). Komerční použití licence nedovoluje.

Required Notice: Copyright Petr Kašpar (https://github.com/Shemayone/poznamkovac)
