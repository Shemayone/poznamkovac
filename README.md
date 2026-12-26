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
   - údaje z katalogu Národní knihovny ČR (Z39.50, dotazuje se backend), doplňkově Open Library
   - poznámky k tištěné knize s ručně zadaným číslem strany
2. **Čtečka EPUB** (hotovo)
   - offline čtení, záložky, velikost písma, režimy Den / Sépie / Noc, import vlastních EPUB souborů
   - EPUB nemá pevné stránky, poznámka se proto kotví k místu v textu (EPUB CFI)
   - poznámky z e-knihy i z tištěné knihy jsou v jednom seznamu a prohledávají se
3. **Stahování volných e-knih**
   - zdroj: volně dostupné tituly Městské knihovny v Praze. Seznam knihovna zveřejňuje protokolem OAI-PMH (`web2.mlp.cz/cgi/oai`, sada `ebook`), server si ho jednou za 14 dní stáhne a hledá v něm sám
   - soubor se stahuje až na klepnutí, jen z adresy uvedené v záznamu a jen z povoleného serveru; ke knize se uloží původ a licence z tiráže
   - tituly bez volného EPUB se nestahují, appka na ně jen odkáže
   - Wikizdroje zakazují robotům export do EPUB, proto na ně appka jen odkáže a stažený soubor jde vložit ručně

## Co už funguje

- bloky s vlastními typy a poli, nadbloky a podbloky
- zdroje: soubory, fotky, odkazy a poznámky, jeden zdroj může patřit k více blokům
- knihy podle názvu nebo ISBN (katalog Národní knihovny ČR, Open Library) i ručně, ISBN jde naskenovat z čárového kódu, poznámky s číslem strany
- volné e-knihy z Městské knihovny v Praze se stáhnou ke knize
- hledání bez ohledu na háčky a čárky
- čtečka EPUB: vlastní soubor u knihy, kapitoly, záložky, velikost písma, režimy Den / Sépie / Noc, zapamatované místo čtení na všech zařízeních
- poznámky k místu v textu e-knihy (EPUB CFI) v jednom seznamu s poznámkami k tištěné knize
- na počítači (od šířky 900 px) lišta s hledáním, nabídka typů, tabulka zdrojů s náhledem, ovládání klávesnicí a přetažení souboru do okna
- ve webové verzi má každý blok vlastní adresu, takže jde uložit do záložek
- všechno funguje offline, zařízení se dorovnávají přes vlastní server

## Obsah

- `app/` – appka pro Android, iOS a web (Flutter)
- `server/` – synchronizace, soubory a hledání knih (Rust, SQLite)
- `design/` – mockupy kočičí verze exportované z Claude Design. Obrázky a skripty návrhového nástroje (`/_blob/…`, `support.js`) v repu nejsou, takže se soubory zobrazí bez nich.

## Spuštění

Server potřebuje Rust a překladač C:

```sh
cd server
cargo build --release
POZNAMKOVAC_HESLO='aspoň 16 znaků' ./target/release/poznamkovac-server
```

| Proměnná | Význam | Výchozí |
| --- | --- | --- |
| `POZNAMKOVAC_HESLO` | heslo, které se zadá v appce | povinné |
| `POZNAMKOVAC_DATA` | složka s databází a soubory, stačí zálohovat ji | `data` |
| `POZNAMKOVAC_ADRESA` | na čem server poslouchá | `127.0.0.1:8080` |
| `POZNAMKOVAC_WEB` | složka se sestavenou webovou verzí | nic |

Appka se k serveru připojí jen přes `https://`, před server proto patří reverzní proxy s certifikátem (třeba Caddy).

### Northflank

`Dockerfile` sestaví server i s webovou verzí appky. Https adresu dodá Northflank.

1. Combined service z tohohle repa, větev `main`, build Dockerfile.
2. Port 8080, HTTP, veřejný.
3. Volume připojený do `/data`. **Bez něj se všechna data smažou při každém nasazení.**
4. Jen jedna instance, databáze nesmí běžet dvakrát nad stejným diskem.
5. Proměnná `POZNAMKOVAC_HESLO` jako secret, aspoň 16 znaků.
6. U volume zapnout pravidelné zálohy.

Appka:

```sh
cd app
flutter run                                       # telefon nebo emulátor
flutter build web --no-web-resources-cdn          # webová verze do build/web
```

Sestavené APK a webová verze jsou u každého běhu v [Actions](https://github.com/Shemayone/poznamkovac/actions) mezi artefakty.

## Licence

[PolyForm Noncommercial 1.0.0](LICENSE.md): kód i návrhy můžeš volně používat, upravovat a sdílet pro nekomerční účely (osobní použití, školy, výzkum). Komerční použití licence nedovoluje.

Required Notice: Copyright Petr Kašpar (https://github.com/Shemayone/poznamkovac)
