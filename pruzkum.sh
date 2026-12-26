UA='Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)'
g(){ echo; echo "=== $*"; curl -sSL -m 30 -A "$UA" -D - "$@" | head -c ${N:-3000}; sleep 2; }
N=6000 g https://www.mlp.cz/robots.txt
N=3000 g https://search.mlp.cz/robots.txt
g https://web2.mlp.cz/robots.txt
N=6000 g https://cs.wikisource.org/robots.txt | grep -v '^#' | tail -c 2500
g https://ws-export.wmcloud.org/robots.txt
g https://www.gutenberg.org/robots.txt
g https://gutendex.com/robots.txt
echo; echo === DNS/porty
for h in www.mlp.cz search.mlp.cz web2.mlp.cz katalog.mlp.cz z3950.mlp.cz koha.mlp.cz; do getent hosts $h; for p in 210 9991 7090 9999 443; do timeout 4 bash -c "</dev/tcp/$h/$p" 2>/dev/null && echo "$h:$p otevřeno"; done; done
# 1
