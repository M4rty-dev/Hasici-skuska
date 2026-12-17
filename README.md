# FIREFIGHTING LEARNING


Appka na učenie na teoretickú skúšku DHZO a ZHZ.

Stránka: https://hasici.makol.eu

## Čo tam je

- ústna skúška: losovanie otázok 1 – 20 a porovnanie s vypracovaním
- 240 testových otázok v 6 témach
- test nanečisto s históriou
- materiály k 60 témam
- štatistiky, tmavý režim, funguje aj offline

## Spustenie

```
python3 -m http.server 8000
```

a otvoriť http://localhost:8000

## Účty

Prihlásenie menom a PINom, pokrok sa ukladá do Supabase. SQL je v priečinku `supabase`. PIN je uložený ako bcrypt hash, k tabuľkám sa z appky nedá dostať priamo, len cez funkcie. V appke je iba verejný kľúč.

Pri novej verzii treba zmeniť `CACHE` v `sw.js`.

## Obsah

Otázky sú z dokumentu „Vypracované otázky ZP členov“.
