UA='Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'
g(){ curl -sSL -m 60 -A "$UA" "$@"; sleep 1.5; }
echo "=== config"; g https://www.mlp.cz/cz/katalog/assets/config.json | grep -iE 'ebook|ekni|koweb|login|licen|digital|registr|eligible' 
echo "=== stránka titulu"; g -w '\n[%{http_code} %{url_effective}]\n' https://www.mlp.cz/katalog/titul/dobri-holubi-se-vraceji/4365051 > /tmp/t; tail -1 /tmp/t
python3 - <<'P'
import re,html
s=open('/tmp/t',encoding='utf8').read()
for m in re.finditer(r'(?s)<script[^>]*>(.*?)</script>',s):
    if len(m[1])>30: print('SCRIPT',m[1][:2500])
print([x for x in re.findall(r'(?:content|href|src)="([^"]*)"',s) if re.search('4365051|koweb|dist|epub',x)])
b=s[s.find('main-content'):]
print(re.sub(r'\s*\n\s*','\n',html.unescape(re.sub(r'<[^>]+>','\n',re.sub(r'(?s)<(script|style|svg|nav|footer).*?</\1>','',b))))[:2500])
P
echo "=== JS"; J=$(grep -oE '/modules/custom/search_mlp/dist/[^"]*js[^"]*' /tmp/t | sort -u); echo "$J"
for j in $J; do g "https://www.mlp.cz$j" > /tmp/j.js; ls -l /tmp/j.js; grep -oE '.{160}(koweb|Koweb|\.epub|"epub"|ekniha|isEligibleUser|pouze pro|registrovan|jen pro).{220}' /tmp/j.js | head -40; done
echo "=== soubory"
for u in 00/04/36/50/51/dobri_holubi_se_vraceji 00/03/34/75/24/prvni_parta 00/03/78/38/36/kafegrafie 00/04/10/41/04/sh_a_pripad_mrtvych_ryb 00/04/29/90/60/zahradnikuv_rok; do
 g -w "%{http_code} %{url_effective} %{content_type} %{size_download}\n" -o /tmp/b.epub https://web2.mlp.cz/koweb/$u.epub
 rm -rf /tmp/e; mkdir /tmp/e; (cd /tmp/e; unzip -qo /tmp/b.epub; cat mimetype; echo; unzip -l /tmp/b.epub | sed -n 4,5p; grep -rlE 'creativecommons|autorsk|licenc' . | head -4 | while read f; do sed 's/<[^>]*>/ /g' "$f" | tr -s ' \n' ' ' | grep -oiE '.{0,250}(creative commons|autorsk|licenc).{0,350}' | head -2; done; find . -name '*.opf' | xargs grep -oE '<dc:(rights|title|creator|identifier)[^/]*' | head; find . -name 'encryption.xml' -o -name 'rights.xml')
done
true
