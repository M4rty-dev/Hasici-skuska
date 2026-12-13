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

## Účty a ukladanie pokroku (Supabase)

V Nastaveniach sa dá zaregistrovať a prihlásiť **menom a 4-miestnym PINom**. Pokrok sa potom automaticky ukladá do databázy a je dostupný na každom zariadení.

- `supabase/schema.sql` – tabuľka `ucty` a funkcie `registracia`, `prihlasenie`, `nacitaj`, `uloz` (PL/pgSQL, `security definer`).
- `supabase/admin.sql` – migrácia na verziu 1.9: príznak `admin`, tabuľka `zariadenia` (anonymný pokrok podľa ID zariadenia) a admin funkcie `admin_prehlad`, `admin_pin`, `admin_zmaz`. Oprávnenie admina overuje server cez token, appka ho len zobrazuje.
- `supabase/bezpecnost.sql` – migrácia na verziu 2.0: zmena PINu používateľom (`zmen_pin`), odhlásenie z ostatných zariadení (`odhlas_vsade`), nový token pri zmene PINu, limit veľkosti pokroku 300 kB, limity počtu nových účtov a zariadení za hodinu a deň, strop veľkosti databázy, mazanie zariadení neaktívnych 120 dní a postupne dlhší zámok admin účtu.
- K tabuľke sa cez API nedostane nikto (RLS bez pravidiel, odobraté práva). Appka smie volať len tieto štyri funkcie.
- PIN sa ukladá ako **bcrypt hash** (`pgcrypto`). Po 5 zlých pokusoch sa účet na 15 minút zamkne.
- Po prihlásení appka dostane náhodný token a ďalej pracuje len s ním. Pokrok z telefónu a z účtu sa pri ukladaní **zlučuje**.
- V appke je len verejná adresa projektu a **publishable key**, žiadne tajné údaje.

## Aktualizácia

Pri zmene aplikácie zvýš číslo verzie v `sw.js` (`hasicska-skuska-v1` → `v2`), aby si nainštalované telefóny stiahli novú verziu.

## Zdroj obsahu

Testové otázky sú zostavené z dokumentu „Vypracované otázky ZP členov“ (teoretická časť DHZO a ZHZ). Správne odpovede vychádzajú z tohto dokumentu. Nesprávne možnosti sú doplnené na účely testu.
