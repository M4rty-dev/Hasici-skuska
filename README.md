# Hasičská skúška DHZO a ZHZ

Webová aplikácia na prípravu na teoretickú skúšku členov hasičských jednotiek (DHZO, ZHZ) v štýle aplikácie Autoškola. Dá sa nainštalovať na plochu telefónu a funguje aj bez internetu.

## Funkcie

- **Ústna skúška**: vylosovanie otázky 1–20 s animáciou, čas na prípravu, vlastná osnova k podotázkam a, b, c, porovnanie s vypracovaním po bodoch a sebahodnotenie (Viem / Čiastočne / Neviem).
- **Prehľad 1–20**: farebný stav každej podotázky, losovanie zo všetkých, z neovládnutých alebo z ešte nevylosovaných otázok.
- **Testové otázky**: 240 otázok s výberom z 3 možností v 6 témach, stavy *nové / učím sa / neviem / viem*, inteligentné učenie, chybné otázky sa opakujú ešte v tom istom kole.
- **Test nanečisto**: nastaviteľný počet otázok, časový limit a hranica úspešnosti, vyhodnotenie a história s grafom.
- **Materiály**: 60 vypracovaných tém s režimom „Učiť sa“ (odkrývanie po bodoch), slovníček skratiek, odkazy na legislatívu (Slov-Lex).
- **Štatistiky a nastavenia**: pokrok podľa tém, aktivita, séria dní, záloha a obnova pokroku cez kód, nulovanie po častiach.

## Technológie

- Čisté HTML, CSS a JavaScript v jednom súbore, bez frameworkov a bez závislostí.
- PWA: `manifest.webmanifest` (inštalácia na plochu) a `sw.js` (service worker na offline režim).
- Dáta sa ukladajú len v `localStorage` prehliadača. Nič sa neposiela na server.
- Svetlý aj tmavý režim podľa nastavenia telefónu.

## Spustenie

Stačí otvoriť `index.html` v prehliadači. Inštalácia na plochu a offline režim fungujú len cez `https`, napríklad na GitHub Pages.

Lokálne cez webový server:

```bash
python3 -m http.server 8000
```

Potom otvor `http://localhost:8000`.

## Cloudová záloha (Supabase)

Pokrok sa dá synchronizovať medzi zariadeniami cez [Supabase](https://supabase.com) (bezplatný plán).

- `supabase/schema.sql` – tabuľka `progress` (jeden riadok JSON na používateľa) a Row Level Security, takže každý prihlásený vidí len svoje dáta.
- Appka komunikuje priamo s REST API Supabase (`/auth/v1` na prihlásenie e-mailom a heslom, `/rest/v1/progress` na dáta), bez ďalších knižníc.
- V appke sa používa iba **publishable key** (`sb_publishable_…`), ktorý je určený na verejné použitie. Secret key sa do appky nikdy nedáva.
- Pri synchronizácii sa lokálny a cloudový pokrok **zlučujú** (napr. pri otázke vyhrá záznam s viac odpoveďami, hviezdičky a história sa spoja), takže sa nič nestratí.

## Aktualizácia

Pri zmene aplikácie zvýš číslo verzie v `sw.js` (`hasicska-skuska-v1` → `v2`), aby si nainštalované telefóny stiahli novú verziu.

## Zdroj obsahu

Testové otázky sú zostavené z dokumentu „Vypracované otázky ZP členov“ (teoretická časť DHZO a ZHZ). Správne odpovede vychádzajú z tohto dokumentu. Nesprávne možnosti sú doplnené na účely testu.
