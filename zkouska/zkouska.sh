export POZNAMKOVAC_HESLO=zkusebni-heslo-1234 POZNAMKOVAC_WEB=$PWD/app/build/web POZNAMKOVAC_DATA=/tmp/data POZNAMKOVAC_ADRESA=127.0.0.1:8080
server/target/release/poznamkovac-server > /tmp/server.log 2>&1 &
sleep 2
a(){ curl -sG -H "authorization: Bearer $POZNAMKOVAC_HESLO" "http://127.0.0.1:8080/api/$1" "${@:2}"; }
date; a eknihy --data-urlencode nazev=Máj; echo
for i in $(seq 60); do sleep 10; a eknihy --data-urlencode nazev=Máj | grep -q '"pripravuje_se":false' && break; [ $i = 3 ] && a eknihy --data-urlencode "nazev=První parta" && echo; done
date; ls -l /tmp/data; cat /tmp/server.log
while IFS='|' read n u; do echo "## $n | $u: $(a eknihy --data-urlencode "nazev=$n" --data-urlencode "autor=$u" | python3 -c "import json,sys; print([(k['nazev'],k['autori'],k['ke_stazeni'],k['presna'],k['id']) for k in json.load(sys.stdin)['eknihy']])")"; done <<'L'
Máj|Karel Hynek Mácha
Kytice|Karel Jaromír Erben
Babička: obrazy z venkovského života|Božena Němcová
R.U.R.|Karel Čapek
Bílá nemoc|Karel Čapek
Válka s mloky|Karel Čapek
Povídky malostranské|Jan Neruda
Maryša|Alois Mrštík, Vilém Mrštík
Osudy dobrého vojáka Švejka za světové války|Jaroslav Hašek
Romeo a Julie|William Shakespeare
Evžen Oněgin|Alexandr Sergejevič Puškin
Spalovač mrtvol|Ladislav Fuks
Havran|Edgar Allan Poe
Tyrolské elegie|Karel Havlíček Borovský
L
time a knihy --data-urlencode "q=Kytice Erben" | python3 -c "import json,sys; v=json.load(sys.stdin); print(len(v['knihy']), sum(bool(k['ekniha']) for k in v['knihy'])); print(v['knihy'][0])"
grep -q '"pripravuje_se":true' <(a eknihy --data-urlencode nazev=Máj) && exit 1
cd zkouska; node zkouska.js 390 844; node zkouska.js 1280 800; cat /tmp/server.log | tail -5
