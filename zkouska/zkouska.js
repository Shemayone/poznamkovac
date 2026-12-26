const {chromium}=require('playwright');const [w,h]=process.argv.slice(2).map(Number);
(async()=>{const b=await chromium.launch();const p=await b.newPage({viewport:{width:w,height:h},locale:'cs-CZ'});
let n=0;const f=async j=>{await p.waitForTimeout(900);await p.screenshot({path:`${w}-${++n}-${j}.png`})};
const cizi=new Set();p.on('request',r=>{if(!r.url().startsWith('http://127.0.0.1:8080')&&r.url().startsWith('http'))cizi.add(new URL(r.url()).host)});
p.on('console',m=>m.type()=='error'&&console.log('konzole:',m.text().slice(0,300)));
const vypis=async j=>{await p.waitForTimeout(800);console.log('['+w+' '+j+']',(await p.evaluate(()=>[...document.querySelectorAll('flt-semantics')].filter(e=>!e.querySelector('flt-semantics')).map(e=>(e.getAttribute('aria-label')||e.textContent||'').trim()).filter(Boolean).join(' ¦ '))).slice(0,1500))};
const btn=(t,o={})=>p.getByRole('button',{name:t,...o}).first();
try{
await p.goto('http://127.0.0.1:8080/');await p.locator('flt-semantics-placeholder').waitFor({state:'attached',timeout:60000});
await p.evaluate(()=>document.querySelector('flt-semantics-placeholder').click());await p.waitForTimeout(1500);await vypis('úvod');
await btn('Nastavení').click();await p.waitForTimeout(800);await vypis('nastavení');
const pole=p.locator('input:not([type=submit]):not([type=checkbox])');console.log('polí',await pole.count());
await pole.last().click();await p.waitForTimeout(300);await p.keyboard.type('zkusebni-heslo-1234');await f('nastaveni');
await btn(/Připojit|Přihlásit|Uložit/).click();await p.waitForTimeout(3000);await vypis('po přihlášení');
await btn('Zpět').click();await p.waitForTimeout(800);
await btn('Přidat',{exact:false}).click();await p.waitForTimeout(800);await btn('Knihu').click();await p.waitForTimeout(500);
await p.locator('input:not([type=submit]):not([type=checkbox])').first().click();await p.keyboard.type(w<500?'Kytice Erben':'Válka s mloky Čapek');await btn('Hledat').click();
await p.getByText('EPUB zdarma ke stažení').first().waitFor({timeout:40000}).catch(()=>console.log('BEZ ŠTÍTKU'));await f('vysledky');await vypis('výsledky');
await p.getByText('EPUB zdarma ke stažení').first().click();await p.waitForTimeout(1000);await f('udaje');await vypis('údaje');
const volba=p.getByRole('checkbox').first();console.log('volba',await volba.getAttribute('aria-checked').catch(()=>'?'));
await btn('Uložit knihu').scrollIntoViewIfNeeded().catch(()=>{});
if(w>=500){await volba.click();await p.waitForTimeout(300)}
await btn('Uložit knihu').click();await p.waitForTimeout(w<500?8000:2500);await f('kniha');await vypis('kniha');
if(w>=500){await btn(/jinde|vložit/).click();await f('jinde');await vypis('jinde');await btn('Stáhnout EPUB').click();await p.waitForTimeout(8000);await f('stazeno');await vypis('staženo');}
await p.mouse.move(w/2,h/2);await p.mouse.wheel(0,1200);await f('dole');
await p.getByRole('button',{name:/EPUB|Kytice|Válka/}).last().click();await p.waitForTimeout(1200);await f('zdroj');await vypis('zdroj');
}catch(e){console.log('CHYBA',e.message.slice(0,600));await f('chyba');await vypis('chyba')}
console.log('cizí servery z prohlížeče:',[...cizi]);await b.close()})();
