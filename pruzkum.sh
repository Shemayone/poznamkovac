UA='Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'
g(){ curl -sSL -m 60 -A "$UA" "$@"; sleep 1.5; }
g https://www.mlp.cz/katalog/titul/x/4365051 > /tmp/t
g "https://www.mlp.cz$(grep -oE '/modules/custom/search_mlp/dist/main[^"]*' /tmp/t|head -1)" > /tmp/j.js
echo "=== trasy"; grep -oE '.{0,80}path:"[^"]*".{0,60}' /tmp/j.js | head -20; grep -oE '.{200}katalogUrl.{250}' /tmp/j.js | head -5; grep -oE '(queryParams|\.get\("(q|query|lookfor|ctx|text|slovo)").{150}' /tmp/j.js | head -12
for u in https://www.mlp.cz/katalog/titul/4365051 https://www.mlp.cz/katalog/titul/99999999 'https://www.mlp.cz/katalog/search?query=babicka' ; do g -o /dev/null -w '%{http_code} %{url_effective}\n' "$u"; done
echo "=== wiki"; g https://cs.wikisource.org/wiki/R.U.R. | grep -oiE '.{200}(ws-export|epub).{200}' | head -4
cat > /tmp/p.py <<'P'
import urllib.request,time,re,collections,xml.etree.ElementTree as E,zipfile,io,html
UA={'User-Agent':'Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'}
get=lambda u:urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=60).read()
O='https://web2.mlp.cz/cgi/oai';N={'o':'http://www.openarchives.org/OAI/2.0/','m':'http://www.loc.gov/MARC21/slim'}
u=O+'?verb=ListRecords&metadataPrefix=marc21&set=ebook';L=[];pg=0
while u:
    x=E.fromstring(get(u));k=x.find('.//o:resumptionToken',N)
    for r in x.findall('.//o:record',N):
        for d in r.iterfind('.//m:datafield[@tag="856"]',N):
            s={a.get('code'):(a.text or '').strip() for a in d.findall('m:subfield',N)}
            if s.get('q')=='epub': L.append(s['u'])
    u=O+'?verb=ListRecords&resumptionToken='+k.text if k is not None and k.text else None;time.sleep(1)
print('=== epub',len(L),len(set(L)),[x for x in L if not x.startswith('https://web2.mlp.cz/koweb/')][:5])
C=collections.Counter()
for u in L[::len(L)//40]:
    try:
        b=get(u);z=zipfile.ZipFile(io.BytesIO(b));n=z.namelist()
        t=' '.join(z.read(i).decode('utf8','replace') for i in n if re.search(r'\.x?html?$',i))
        t=re.sub(r'\s+',' ',html.unescape(re.sub(r'<[^>]+>',' ',re.sub(r'(?s)<(style|head).*?</\1>',' ',t))))
        m=re.search(r'Text (?:a obálka )?díla.{0,400}?(?:\.(?= )(?! \d)|$)',t); c=re.findall(r'.{60}Creative Commons.{110}',t)
        print('--',len(b)//1000,'kB',n[0],z.getinfo('mimetype').compress_type,z.read('mimetype'),u.split('/')[-1],'\n   T:',m and m[0][:420],'\n   C:',c[:3], [i for i in n if 'encryption' in i or 'rights' in i])
        if not m and not c: print('   A:',re.findall(r'(?i).{80}(?:autorsk|práva vyhraz|copyright|©).{120}',t)[:3])
    except Exception as e: print('!!',u,repr(e))
    time.sleep(1.5)
P
python3 /tmp/p.py
true
