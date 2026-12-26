# Vývoj Poznámkovače

Appka (`app/`, Flutter), server (`server/`, Rust) a mockupy (`design/`). Co je hotové a co se plánuje, je v README.

## Pravidla

- Texty v appce, názvy v kódu, komentáře i commity jsou česky. Appka uživateli tyká a chyby říká obyčejnými slovy.
- Appka musí fungovat offline. Čte a zapisuje se přes `Sklad` (`app/lib/data/sklad.dart`), server se dorovnává na pozadí. Obrazovky na server přímo nesahají, výjimkou je hledání v katalogu.
- Rozdíly mezi telefonem a prohlížečem patří do `platforma_io.dart` a `platforma_web.dart`.
- Nový údaj u záznamu je volitelný klíč v `data`. Starší verze appky ho musí přežít a při úpravě neztratit.
- Material se importuje z `package:material_ui/material_ui.dart`, ne z `package:flutter/material.dart`.
- Písma v appce nemají šipky a další symboly. Místo znaků používej `Icon`, jinak si web stahuje písma od Googlu.
- Obrazovky se musí vejít na 360 px a s dvojnásobným písmem (hlídá to `app/test/appka_test.dart`). Ovládací prvky mají aspoň 44 px a popisek.
- Do repa nepatří fotky, hesla, klíče ani osobní údaje. Je veřejné.
- Nová závislost jen s licencí slučitelnou s nekomerčním šířením.

## Ověření

Server: `cargo fmt --check`, `cargo clippy --locked --all-targets -- -D warnings`, `cargo test --locked`.
Skutečné katalogy: `cargo test --test katalogy -- --ignored --nocapture`.

Appka: `flutter analyze`, `flutter test`, `flutter build web --release --no-web-resources-cdn`.

CI (`.github/workflows/ci.yml`) spouští totéž u každého pull requestu a navíc sestaví APK. V prostředí bez Flutteru se appka ověřuje přes něj.
