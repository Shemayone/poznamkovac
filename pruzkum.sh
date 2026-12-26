UA='Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'
g(){ curl -sSL -m 60 -A "$UA" "$@"; sleep 1.5; }
g https://www.mlp.cz/katalog/titul/dobri-holubi-se-vraceji/4365051 > /tmp/t
g "https://www.mlp.cz$(grep -oE '/modules/custom/search_mlp/dist/main[^"]*' /tmp/t|head -1)" > /tmp/j.js
echo "=== downloads"; grep -oE '.{700}digi_format.toUpperCase\(\)===.{900}' /tmp/j.js | head -2
grep -oE '.{300}[ ;}]downloads=.{700}' /tmp/j.js | head; grep -oE '.{250}digi_(typ|pristup|licen|prav|stav|ptr)[a-z_]*.{250}' /tmp/j.js | head -8
grep -oE '.{250}isLoggedIn.{200}' /tmp/j.js | head -12
grep -oE '.{400}bookport.{300}' /tmp/j.js | head -4
echo "=== řád"; g https://www.mlp.cz/cz/o-knihovne/knihovni-rad | python3 -c "
import sys,re,html
s=html.unescape(re.sub(r'<[^>]+>',' ',re.sub(r'(?s)<(script|style).*?</\1>','',sys.stdin.read())));s=re.sub(r'\s+',' ',s);print(len(s))
for m in re.finditer(r'(?i).{200}(e-kni|elektronick. kni|stahov|automatizovan|autorsk).{300}',s): print('*',m[0])"
echo "=== gutenberg cs"; g 'https://www.gutenberg.org/robot/harvest?filetypes[]=epub.noimages&langs[]=cs' | grep -oE 'href="[^"]*"' | head -20
g -o /tmp/c.csv -w '%{http_code} %{size_download}\n' https://www.gutenberg.org/cache/epub/feeds/pg_catalog.csv; python3 -c "
import csv
r=[x for x in csv.DictReader(open('/tmp/c.csv',encoding='utf8')) if 'cs' in x['Language'].split('; ')]
print(len(r)); [print(x['Text#'],x['Type'],x['Title'][:70].replace('\n',' '),'|',x['Authors'][:80],'|',x['Language']) for x in r]"
echo "=== wikizdroje";
g 'https://cs.wikisource.org/w/api.php?action=query&list=search&srsearch=Babi%C4%8Dka+N%C4%9Bmcov%C3%A1&srnamespace=0&format=json&formatversion=2&srlimit=5' | head -c 1500
g 'https://ws-export.wmcloud.org/' | sed 's/<[^>]*>/ /g' | tr -s ' \n' ' ' | head -c 2500
cat > /tmp/p.py <<'P'
import urllib.request,time,re,collections,xml.etree.ElementTree as E
UA={'User-Agent':'Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'}
O='https://web2.mlp.cz/cgi/oai'
N={'o':'http://www.openarchives.org/OAI/2.0/','m':'http://www.loc.gov/MARC21/slim'}
u=O+'?verb=ListRecords&metadataPrefix=marc21&set=ebook'
R=[];t0=time.time();tot=0
while u:
    b=urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=60).read(); tot+=len(b)
    x=E.fromstring(b); rs=x.findall('.//o:record',N); R+=rs
    k=x.find('.//o:resumptionToken',N)
    u=O+'?verb=ListRecords&resumptionToken='+urllib.request.quote(k.text) if k is not None and k.text else None
    time.sleep(1)
print('=== vse',len(R),tot,round(time.time()-t0),'s')
ep=0;h=collections.Counter();ys=collections.Counter();q=collections.Counter();noep=[]
for r in R:
    e=False
    for d in r.iterfind('.//m:datafield[@tag="856"]',N):
        s={a.get('code'):(a.text or '').strip() for a in d.findall('m:subfield',N)}
        h[re.sub(r'^(https?://[^/]*).*',r'\1',s.get('u',''))]+=1; ys[s.get('y')]+=1;q[s.get('q')]+=1
        if s.get('q')=='epub': e=True
    ep+=e
    if not e: noep.append([r.findtext('.//o:identifier',None,N)]+[a.text for a in r.iterfind('.//m:datafield[@tag="245"]/m:subfield',N)]+[a.text for d in r.iterfind('.//m:datafield[@tag="856"]',N) for a in d if a.get('code') in 'uyz3'])
print('s epubem',ep,h.most_common(20),ys.most_common(20),q)
for n in noep[::max(1,len(noep)//15)]: print(n)
print(collections.Counter(next((a.text for a in r.iterfind('.//m:datafield[@tag="250"]/m:subfield',N)),None) for r in R).most_common(8))
P
python3 /tmp/p.py
true
