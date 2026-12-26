UA='Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'
cat > /tmp/p.py <<'P'
import urllib.request,time,re,collections,xml.etree.ElementTree as E,json
UA={'User-Agent':'Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'}
O='https://web2.mlp.cz/cgi/oai'
N={'o':'http://www.openarchives.org/OAI/2.0/','m':'http://www.loc.gov/MARC21/slim'}
u=O+'?verb=ListRecords&metadataPrefix=marc21&set=ebook'
R=[];hosts=collections.Counter();tags=collections.Counter();n=0;t0=time.time()
def f(r,t): return [[(s.get('code'),(s.text or '').strip()) for s in d.findall('m:subfield',N)] for d in r.iterfind('.//m:datafield[@tag="%s"]'%t,N)]
while u and n<12:
    b=urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=60).read()
    x=E.fromstring(b); rs=x.findall('.//o:record',N); n+=1
    k=x.find('.//o:resumptionToken',N)
    if n<=2: print('strana',n,len(b),'B',len(rs),'zaznamu, token',(k.text,k.attrib) if k is not None else None, round(time.time()-t0,1),'s')
    if n==1: print(b.decode('utf8','replace')[:200]); print(E.tostring(rs[0],encoding='unicode')[:7000])
    R+=rs
    u=O+'?verb=ListRecords&resumptionToken='+urllib.request.quote(k.text) if k is not None and k.text else None
    time.sleep(1.5)
print('celkem',len(R),'stran',n,'dalsi',bool(u))
al=collections.Counter()
for r in R:
    for d in r.iterfind('.//m:datafield',N): tags[d.get('tag')]+=1
    l=f(r,'856')
    if not l: al['bez 856']+=1
    for s in l:
        for c,t in s:
            if c=='u': hosts[re.sub(r'[0-9]+','N',re.sub(r'/[^/]*$','/…',t))[:70]+' .'+t.rsplit('.',1)[-1][:6]]+=1
            else: al[c+': '+t[:110]]+=1
print(tags); print(hosts.most_common(30)); print(json.dumps(al.most_common(40),ensure_ascii=False,indent=0))
for t in ('506','540','542','500','655','310'):
    c=collections.Counter(' | '.join(a+':'+b for a,b in s)[:200] for r in R for s in f(r,t)); print(t,json.dumps(c.most_common(12),ensure_ascii=False,indent=0))
for r in R[::max(1,len(R)//12)]:
    print('--',r.findtext('.//o:identifier',None,N),[z.text for z in r.findall('.//o:setSpec',N)],f(r,'245'),f(r,'100'),f(r,'856'))
P
python3 /tmp/p.py
