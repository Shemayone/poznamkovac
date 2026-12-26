UA='Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'
t(){ echo; echo "=== $*"; curl -sSL -m 40 -A "$UA" -w '\n[%{http_code} %{url_effective} %{content_type}]\n' "$@" > /tmp/o; python3 - <<'P'
import re,html
s=open('/tmp/o',encoding='utf8',errors='replace').read()
s=re.sub(r'(?s)<(script|style|svg|nav|header|footer).*?</\1>','',s)
s=re.sub(r'<a [^>]*href="([^"]*)"[^>]*>',r' [\1] ',s)
s=html.unescape(re.sub(r'<[^>]+>','\n',s)); s=re.sub(r'\s*\n\s*','\n',s)
print(s[:9000])
P
sleep 2; }
t https://www.mlp.cz/cz/o-knihovne/sluzby/e-zdroje/e-knihy/
t "https://www.mlp.cz/sitemap.xml"
t https://web2.mlp.cz/
t "https://web2.mlp.cz/koweb/00/04/34/55/17/kritika_slov.html"
echo; echo "=== README ws-export"; curl -sSL https://raw.githubusercontent.com/wikimedia/ws-export/HEAD/README.md | head -c 5000
echo; echo "=== WS_Export doc"; curl -sSL -A "$UA" 'https://wikisource.org/w/api.php?action=parse&page=Wikisource:WS_Export&prop=wikitext&format=json&formatversion=2' | head -c 9000
echo; echo "=== gutenberg"; t https://www.gutenberg.org/policy/robot_access.html
t https://www.gutenberg.org/policy/terms_of_use.html
t https://www.gutenberg.org/ebooks/offline_catalogs.html
echo; curl -sSL -m 60 -A "$UA" 'https://www.gutenberg.org/robot/harvest?filetypes[]=epub.noimages&langs[]=cs' | head -c 3000
true
