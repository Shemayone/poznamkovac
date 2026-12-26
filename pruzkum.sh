UA='Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'
O='https://web2.mlp.cz/cgi/oai'
c(){ echo; echo "=== $*"; curl -sSL -m 60 -A "$UA" -w '\n[%{http_code} %{url_effective} %{content_type} %{size_download} %{time_total}]\n' "$@" > /tmp/o; sleep 2; }
c "$O?verb=Identify"; head -c 3000 /tmp/o
c "$O?verb=ListSets"; head -c 3500 /tmp/o; tail -1 /tmp/o
c "$O?verb=ListMetadataFormats"; head -c 2000 /tmp/o
c "$O?verb=GetRecord&metadataPrefix=marc21&identifier=oai:www.mlp.cz:34073"; head -c 6000 /tmp/o
c "$O?verb=GetRecord&metadataPrefix=marc21&identifier=oai:www.mlp.cz:4"; head -c 3000 /tmp/o
c "https://www.mlp.cz/cz/eknihy"; python3 - <<'P'
import re,html
s=open('/tmp/o',encoding='utf8',errors='replace').read()
s=re.sub(r'(?s)<(script|style|svg|nav|header|footer).*?</\1>','',s); s=re.sub(r'<a [^>]*href="([^"]*)"[^>]*>',r' [\1] ',s)
print(re.sub(r'\s*\n\s*','\n',html.unescape(re.sub(r'<[^>]+>','\n',s)))[:3500])
P
