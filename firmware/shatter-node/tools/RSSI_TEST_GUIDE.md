# Testul de comparare a receptoarelor (RSSI)

**Scop:** cât de bine aude fiecare receptor (A1, A2, telefonul Steward, telefonul Medic) același SOS, din același loc.
**Durată:** ~20 de minute de măsurat, toate stând jos, la o masă la marginea sălii.
**Unelte:** `rssi_log.py` (laptopuri), ecranul **RSSI test** din aplicație (telefoane), `analyze_rssi.py` (analiza).

## Înainte, acasă sau în pauză (10 min)

1. **Flash pe ambele plăci** cu noul firmware, care scrie fiecare pachet primit:
   ```
   cd firmware/shatter-node
   ~/.platformio/penv/bin/pio run -e anchor  -t upload    # placa A1
   ~/.platformio/penv/bin/pio run -e anchor2 -t upload    # placa A2
   ```
2. **Instalează aplicația** din Xcode (▶) pe toate cele 3 telefoane: Attendee, Steward și Medic.
3. **Verifică ceasul telefoanelor:** pe toate e pornit Settings → General → Date & Time → *Set Automatically*. Pe Mac-uri e pornit *Set time automatically*. Analiza aliniază fișierele după oră.

## Așezarea (2 min)

- **Masa:** la marginea sălii, cu laptopul (sau laptopurile) pe ea. Ambele plăci sunt pe USB la laptop.
- **Receptorii:** pe masă, în linie, la 15–20 cm unul de altul, orientați la fel: **A1, A2, telefonul Steward și telefonul Medic**, cu ecranele în sus.
- **Scaunul:** la **3 m** de masă, cu telefonul **Attendee** pe el, pornit, cu **SOS activ** și ecranul aprins.
- **Între scaun și masă** nu stă nimeni. Voi stați **în spatele mesei**.

## Pornirea (1 min)

1. **Pe laptop**, din `firmware/shatter-node`:
   ```
   ~/.platformio/penv/bin/python tools/rssi_log.py
   ```
   La fiecare 5 s scrie câte pachete a primit fiecare placă. Lasă-l să meargă până la final.
2. **Pe telefonul Steward:** rolul Steward, zona **Floor** (butonul cu pin din bara de sus). Apoi **⋯ → RSSI test → Record RSSI** pornit. Lasă ecranul deschis.
3. **Pe telefonul Medic:** rolul Medic, apoi **⋯ → RSSI test**. Telefonul Medic conduce testul.

## Testul (~20 min, stând jos)

Pe telefonul Medic apare pasul curent cu instrucțiunea lui. Pentru fiecare pas:

1. Faceți ce scrie (mutați receptorii sau scaunul).
2. Apăsați **Start**.
3. Nu atingeți nimic până **vibrează**.
4. Trece singur la pasul următor, care așteaptă din nou **Start**.

| Pași | Ce faceți | Timp |
|---|---|---|
| **A-3m-p1…p4** | După fiecare pas, mutați toți receptorii cu un loc la stânga (cel din stânga trece în capătul din dreapta) | 4 × 60 s |
| **B-0…B-270** | Rotiți **ambele plăci** cu câte 90° (0° = capătul cu antena spre scaun) | 4 × 30 s |
| **C-hand, C-pocket** | Cineva stă **pe scaun**, cu telefonul Attendee în mână, apoi în buzunar | 2 × 60 s |
| **C-steward-hand** | Telefonul Attendee înapoi pe scaun. Cineva de la masă ține telefonul Steward în mână | 60 s |
| **D-1m, D-6m, D-10m** | Mutați scaunul la 1 m, la 6 m, apoi la 10 m | 3 × 45 s |
| **E-static** | Scaunul înapoi la 3 m. 5 minute nu umblă nimeni lângă el (puteți sta liniștiți la masă) | 300 s |

- **Dacă a mișcat cineva în timpul unui pas:** **Back**, apoi refaceți pasul. Analiza folosește ultima rulare.
- **Ce nu poate fi făcut:** **Skip**.

## La final (2 min)

1. **Laptop:** **Ctrl-C** în terminal. Fișierul e în `firmware/shatter-node/rssi-logs/`.
2. **Medic și Steward:** în RSSI test, **Prepare export**, apoi **Send CSV** și AirDrop către laptop (ajunge în Downloads).
3. **Analiza:**
   ```
   cd firmware/shatter-node
   python3 tools/analyze_rssi.py rssi-logs/*.csv ~/Downloads/rssi-*.csv --out rssi-logs/summary.csv
   ```

## Cum citești rezultatul

| Coloană | Înseamnă | Ce e bine |
|---|---|---|
| `median` | nivelul tipic (dBm) | – |
| `offset` | cât aude receptorul mai tare (+) sau mai slab (−) decât media grupului, la același loc | aproape de 0 |
| `sd`, `iqr` | cât sar citirile cu totul nemișcat | mic (sub 3 dB) |
| `pkt/s` | pachete primite pe secundă | mare și la fel ca la ceilalți |
| `max gap` | cea mai lungă pauză fără niciun pachet | sub 1–2 s |

- **„Receiver offsets (test A)"** e corecția de pus în aplicație pentru fiecare receptor, ca toți să măsoare la fel.
- **„Board orientation (test B)"** arată cât pierde fiecare placă la fiecare unghi. Montați plăcile la unghiul cu pierderea cea mai mică.
- **Receptorii notați `A1~`, `A2~`** sunt aceleași plăci văzute prin telefonul Medic, cu valori netezite. Contează doar dacă un laptop n-a înregistrat.

Trimite tabelul (sau fișierele CSV), iar corecțiile intră apoi în aplicație.
