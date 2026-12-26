UA='Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'
c(){ echo; echo "=== $*"; curl -sSL -m 40 -A "$UA" -w '\n[%{http_code} %{url_effective} %{content_type} %{size_download}]\n' "$@" > /tmp/o; sleep 2; }
c https://www.mlp.cz/katalog/; grep -oE '(src|href)="[^"]*"' /tmp/o | sort -u | grep -vE 'css|font' | head -80; tail -1 /tmp/o
c https://www.mlp.cz/cz/titul/kritika-slov-o-vecech-obecnych-cili-zoo/34073/; grep -oE '(src|href|content)="[^"]*"' /tmp/o | grep -iE 'epub|ekni|e-kni|licen|web2|creativecommons|citac|marc|json|podmin' | sort -u | head -40; grep -n -oiE '.{200}(application/ld\+json|epub).{400}' /tmp/o | head -10; tail -1 /tmp/o
c 'https://www.mlp.cz/catalogue_titles/sitemap.xml?page=1'; head -c 900 /tmp/o; tail -1 /tmp/o
c http://www.e-knihovna.cz/; grep -oE '(href)="[^"]*"' /tmp/o | sort -u | head -60; tail -1 /tmp/o
c https://www.mlp.cz/cz/katalog/assets/config.json; head -c 3000 /tmp/o
c 'https://www.mlp.cz/default/sitemap.xml?page=1'; grep -oE '<loc>[^<]*' /tmp/o | grep -iE 'podmin|licen|data|api|knihovni|pravid|autorsk|e-kni|ekni|web|o-knihovne/(dok|pro)' | head -60
