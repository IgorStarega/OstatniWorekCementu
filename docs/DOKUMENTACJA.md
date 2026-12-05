# Dokumentacja techniczna — OstatniWorekCementu

Dokument opisuje system rezerwacji usług budowlanych: cel, wymagania, architekturę,
model danych, role, wdrożenie, konfigurację, utrzymanie i znane ograniczenia.
Obiekty bazy (widoki, wyzwalacze, funkcje, procedura) mają osobny, szczegółowy opis:
[`WIDOKI-WYZWALACZE-FUNKCJE.txt`](WIDOKI-WYZWALACZE-FUNKCJE.txt).

---

## 1. Przegląd i cel

**OstatniWorekCementu** to szkolna aplikacja webowa (PHP 8.2 bez frameworka, MySQL 8.0)
do obsługi rezerwacji usług budowlanych. Klient przegląda ofertę, wybiera usługę,
pracownika, datę i godzinę, a następnie zarządza swoimi wizytami. Pracownik widzi
przypisane wizyty i zmienia ich status. Administrator zarządza kategoriami, usługami,
pracownikami, dostępnością, dniami wolnymi, użytkownikami i rezerwacjami oraz
przegląda statystyki i log operacji.

Celem projektu jest pokazanie kompletnego przepływu MVC z realną bazą danych,
bezpieczeństwem (PDO, CSRF, IDOR, role), obsługą dostępności pracowników i wdrożeniem
przez Docker/GHCR. Aplikacja jest celowo prosta: brak Composera, frameworka i SPA.

Najważniejsze założenia:

* jeden punkt wejścia `public/index.php` i jawny routing po `?page=`,
* logika w kontrolerach, zapytania w modelach, HTML w widokach,
* wszystkie dane użytkownika przez PDO prepared statements,
* hasła przez `password_hash()` / `password_verify()`,
* migracje SQL uruchamiane automatycznie przy starcie kontenera aplikacji,
* brak zewnętrznego CDN — Bootstrap i motyw są lokalne.

---

## 2. Wymagania

Tabela mapuje wymagania projektowe/PDF na stan i główne pliki. „Zrealizowane”
oznacza działającą funkcję pokrytą testem automatycznym lub checklistą manualną.

| Wymaganie | Status | Gdzie sprawdzić |
|---|---|---|
| Rejestracja, logowanie, wylogowanie, blokada po 5 próbach | zrealizowane | `app/controllers/AuthController.php`, `app/models/User.php` |
| Weryfikacja e-mail i reset hasła tokenem jednorazowym | zrealizowane | `app/controllers/EmailVerificationController.php`, `PasswordResetController.php` |
| Role klient / pracownik / admin i ochrona tras | zrealizowane | `app/helpers/auth.php`, `public/index.php` |
| Oferta usług z kategoriami i filtrem dostępności | zrealizowane | `app/controllers/OfferController.php`, `app/views/offer/index.php` |
| Rezerwacja krok po kroku z kalendarzem i wolnymi slotami | zrealizowane | `app/controllers/BookingController.php`, `app/services/AvailabilityService.php` |
| Przerwy, dni wolne i okna pracy pracownika | zrealizowane | `employee_availability`, `employee_breaks`, `employee_days_off` |
| Przełożenie i anulowanie wizyty przez klienta | zrealizowane | `app/models/Reservation.php`, `app/controllers/ClientController.php` |
| Panel pracownika ze zmianą statusu | zrealizowane | `app/controllers/DashboardController.php` |
| Panel administratora: CRUD, log, statystyki, eksport CSV | zrealizowane | `app/controllers/AdminController.php` |
| Historia zmian statusów | zrealizowane | `status_history`, triggery `trg_history_after_*` |
| Ochrona przed nakładaniem rezerwacji | zrealizowane | `Reservation::hasConflict()` + triggery `trg_reservations_no_overlap_*` |
| Widoki SQL (5) użyte w kodzie | zrealizowane | sekcja 4, `docs/WIDOKI-WYZWALACZE-FUNKCJE.txt` |
| Wyzwalacze SQL (6) | zrealizowane | migracja `010-widoki-triggery-funkcje.sql` |
| Funkcje SQL (4) i procedura raportu (1) | zrealizowane | migracja 010, `AdminController::dashboard()` |
| CSRF, IDOR, XSS, nagłówki bezpieczeństwa | zrealizowane | `app/helpers/csrf.php`, testy 4/12/47/71/78/91/96 |
| Docker lokalny i produkcyjny GHCR | zrealizowane | `docker-compose.yml`, `deploy/`, `.github/workflows/docker.yml` |
| Dokumentacja techniczna i opis obiektów bazy | zrealizowane | ten plik, `docs/WIDOKI-WYZWALACZE-FUNKCJE.txt` |
| Automatyczny smoke test | zrealizowane | `tools/qa-smoke.sh` — 147/147 PASS, 2 SKIP |

---

## 3. Architektura

### 3.1. Front controller i MVC

Wszystkie żądania HTTP wchodzą do `public/index.php`. Plik:

1. ustawia strefę czasową i politykę błędów (`APP_ENV`),
2. wysyła nagłówki bezpieczeństwa (CSP, `nosniff`, `X-Frame-Options`, HSTS w prod),
3. ładuje helpery, modele, serwisy i kontrolery,
4. wczytuje `config/config.php` (zmienne środowiskowe),
5. startuje sesję i odczytuje `?page=`,
6. wybiera kontroler w jawnym `switch` (biała lista tras),
7. kontroler przygotowuje dane i dołącza widok oraz wspólny layout.

Warstwy:

| Warstwa | Katalog | Odpowiedzialność |
|---|---|---|
| Front controller | `public/index.php` | routing, sesja, nagłówki, obsługa 404/500 |
| Kontrolery | `app/controllers/` | walidacja żądania, CSRF, wybór danych, redirect/flash |
| Modele | `app/models/` | PDO, SQL, reguły domenowe (np. `Reservation`) |
| Serwisy | `app/services/` | algorytm slotów (`AvailabilityService`) |
| Widoki | `app/views/` | HTML z `htmlspecialchars()` |
| Helpery | `app/helpers/` | auth, CSRF, walidacja, URL, formatowanie, flash |
| Konfiguracja | `config/` | połączenie z bazą i ustawienia aplikacji |
| Baza | `database/` | schemat, dane demo, migracje |

### 3.2. Przepływ żądania

```text
przeglądarka
   │  GET/POST /?page=...
   ▼
public/index.php  ──►  nagłówki, sesja, config
   │
   ├── ?page=offer        → OfferController::index()   → Service::allActive() → v_service_offer
   ├── ?page=booking      → BookingController::handle()→ AvailabilityService::slotsFor()
   ├── ?page=dashboard    → DashboardController        → Reservation::forEmployee()
   ├── ?page=admin-*      → AdminController::*         → Stats / CRUD / sp_reservation_report
   └── ?page=api-slots    → ApiController::slots()     → AvailabilityService::slotsFor()
   │
   ▼
widok + layout (header/footer lub layout/admin)
```

Zapytania do bazy przechodzą przez `Database::connect()` (PDO, `ERRMODE_EXCEPTION`,
`EMULATE_PREPARES=false`). Modele nie sklejają danych użytkownika z SQL.

---

## 4. Model danych

Baza: MySQL 8.0, `utf8mb4_unicode_ci`. Schemat bazowy: `database/database-bez-rekordow.sql`,
dane demo: `database/database-tylko-rekordy.sql`, scalony import: `database/database.sql`.
Obiekty migracji 010: `database/migrations/010-widoki-triggery-funkcje.sql`.

### 4.1. Tabele (14 + techniczna)

| Tabela | Rola |
|---|---|
| `users` | konta wszystkich ról, hash hasła, blokada, weryfikacja e-mail |
| `employees` | profil pracownika 1:1 z `users` |
| `employee_availability` | tygodniowe okno pracy (1 = poniedziałek) |
| `employee_breaks` | przerwy w obrębie dnia pracy |
| `employee_days_off` | urlopy/dni wolne (blokują cały dzień) |
| `employee_services` | relacja N:M pracownik–usługa |
| `service_categories` | kategorie oferty |
| `services` | usługi: kategoria, czas, cena, aktywność |
| `reservations` | wizyty: klient, pracownik, usługa, termin, status |
| `status_history` | historia statusów (autor, czas, stary → nowy) |
| `admin_log` | dziennik operacji administratora |
| `password_resets` | tokeny resetu hasła (SHA-256) |
| `email_verifications` | tokeny potwierdzenia e-mail (SHA-256) |
| `email_sends` | limity wysyłek (cooldown, maks. 3/h) |
| `schema_migrations` (techniczna) | wersje wykonanych migracji, tworzona przez runner |

### 4.2. Widoki (5)

| Widok | Co zwraca | Użycie |
|---|---|---|
| `v_reservation_full` | pełne dane rezerwacji z klientem, pracownikiem i usługą | `Reservation::baseSelect()`, `count()`, `recent()` |
| `v_service_offer` | oferta z kategorią i licznikami | `Service::allActive()` (oferta, strona główna) |
| `v_employee_workload` | obłożenie pracownika | `Stats::workload()` |
| `v_monthly_revenue` | miesięczna liczba rezerwacji i przychód | `Stats::monthlyStats()` |
| `v_upcoming_visits` | przyszłe/dzisiejsze wizyty bez anulowanych | `Reservation::upcoming()` |

### 4.3. Wyzwalacze (6)

| Wyzwalacz | Moment | Działanie |
|---|---|---|
| `trg_reservations_no_overlap_ins` | BEFORE INSERT | `SIGNAL 45000` przy nakładaniu terminu |
| `trg_reservations_no_overlap_upd` | BEFORE UPDATE | to samo, z `id <> NEW.id` |
| `trg_reservations_break_ins` | BEFORE INSERT | blokada terminu nachodzącego na przerwę |
| `trg_history_after_insert` | AFTER INSERT | wpis do `status_history` (`old_status=NULL`) |
| `trg_history_after_update` | AFTER UPDATE | wpis tylko przy zmianie statusu |
| `trg_services_before_delete` | BEFORE DELETE | blokada usunięcia usługi z rezerwacjami |

Autor wpisu historii jest przekazywany zmienną sesji MySQL `@app_user_id`,
ustawianą przez `Reservation::setAppUserId()` przed każdym INSERT/UPDATE rezerwacji.

### 4.4. Funkcje (4) i procedura (1)

| Obiekt | Zwraca / robi |
|---|---|
| `fn_employee_free_minutes(p_employee_id, p_date)` | wolne minuty w oknie pracy minus rezerwacje i przerwy |
| `fn_service_popularity(p_service_id)` | liczba nieanulowanych rezerwacji usługi |
| `fn_client_lifetime_value(p_user_id)` | suma `final_price` zrealizowanych wizyt klienta |
| `fn_category_active_services(p_category_id)` | liczba aktywnych usług w kategorii |
| `sp_reservation_report(p_from, p_to)` | dzienny raport: data, rezerwacje, zrealizowane, przychód |

Procedura jest wywoływana w `AdminController::dashboard()` (`CALL sp_reservation_report(?, ?)`)
i zasila sekcję „Raport dzienny — ostatnie 30 dni”.
Świadomie **nie** dodano `sp_free_slots`: algorytm slotów pozostaje w
`AvailabilityService::slotsFor()`, żeby nie mieć dwóch źródeł prawdy.

### 4.5. Reguły spójności

* `users.email` UNIQUE — jeden login na adres.
* `employees.user_id` UNIQUE — jeden profil na konto.
* `employee_availability.uq_employee_day` — jedno okno na dzień.
* `employee_days_off.uq_employee_date` — jeden powód dnia wolnego.
* `reservations.uq_employee_slot` — twarda blokada identycznego startu.
* Nakładanie szersze niż identyczny start: `Reservation::hasConflict()` + triggery.
* `reservations` mają FK RESTRICT do użytkownika, pracownika i usługi; historia
  `status_history` kaskaduje przy usunięciu rezerwacji.

---

## 5. Role i uprawnienia

| Rola | Dostęp |
|---|---|
| Gość | strona główna, oferta, szczegóły usługi, logowanie, rejestracja, reset hasła, weryfikacja e-mail |
| Klient | dodatkowo: rezerwacja, `my-reservations`, szczegóły własnej rezerwacji, przełożenie, anulowanie, profil |
| Pracownik | dodatkowo: `dashboard` z wizytami, zmiana statusu przypisanych wizyt, profil |
| Administrator | pełny panel `admin-*`: kategorie, usługi, pracownicy, przypisania, dostępność, dni wolne, użytkownicy, rezerwacje, log, eksport CSV |

Mechanizmy:

* `requireLogin()` i `requireRole()` w `app/helpers/auth.php`,
* każda publiczna metoda `AdminController` zaczyna się od `requireRole('admin')`,
* `ClientController` używa `findForUser()` — cudze ID wygląda jak 404 (IDOR),
* własne konto administratora nie może zostać zablokowane ani pozbawione roli,
* CSRF jest wymagany na wszystkich formularzach POST (`csrf_verify()`),
* hasła nie są zapisywane w sesji; sesja ma `httponly`, `samesite=Lax`, a w prod
  po HTTPS także `secure`.

---

## 6. Instalacja i wdrożenie

### 6.1. Lokalnie (Docker Compose)

Wymagania: Docker + Docker Compose, wolne porty `8082` (app) i `8084` (phpMyAdmin).

```bash
cp .env.example .env
docker compose up -d --build
```

Adresy:

* aplikacja: <http://localhost:8082/>
* phpMyAdmin: <http://localhost:8084/> (root / `MYSQL_ROOT_PASSWORD`)

Przy pierwszym starcie MySQL importuje `database/database.sql`. Entrypoint `app`
uruchamia `tools/migrate.php`, który dokłada brakujące migracje (w tym 010:
widoki, triggery, funkcje, procedura). Stan migracji:

```bash
docker compose exec -T app php /var/www/html/tools/migrate.php --status
```

Testy:

```bash
bash tools/qa-smoke.sh
docker compose exec -T app php tools/check-slots.php
docker compose exec -T app php tools/test-conflicts.php
docker compose exec -T app php tools/test-reservations.php
php tools/test-sqlsplit.php
```

### 6.2. Obraz GHCR

Workflow `.github/workflows/docker.yml` działa w trzech krokach:

1. **lint** — `php -l`, `node --check`, `bash -n`, `docker compose config`,
2. **test** — start stosu z `.env.example` i pełny `tools/qa-smoke.sh`,
3. **publish** — dopiero po teście: `latest`, `main`, `sha-<skrót>`, a dla tagów
   `vX.Y.Z` także `X.Y.Z` i `X.Y`.

Obraz: `ghcr.io/igorstarega/ostatniworekcementu`.

### 6.3. Serwer produkcyjny (deploy/)

```bash
cd deploy
cp .env.example .env        # uzupełnij hasła, APP_URL, TRUSTED_PROXY_IPS
cp ../database/database.sql ./database.sql
docker compose pull
docker compose up -d
```

W produkcie phpMyAdmin **nie startuje domyślnie** (profil `tools`, `restart: "no"`).
Na czas oceny można go podnieść:

```bash
docker compose --profile tools up -d phpmyadmin
```

### 6.4. Cloudflare Tunnel

Zalecany układ: Cloudflare Tunnel (`cloudflared`) jako osobny kontener w tej samej
sieci, aplikacja zbindowana do `127.0.0.1` (lub IP Tailscale), brak publicznego
portu origin. W `.env` ustaw:

```dotenv
APP_ENV=prod
APP_URL=https://owc.dziadu.dev
TRUSTED_PROXY_IPS=<IP kontenera cloudflared lub CIDR>
PMA_ABSOLUTE_URI=https://php.dziadu.dev/
```

`TRUSTED_PROXY_IPS` jest puste domyślnie — aplikacja nie ufa całej puli Dockera.
Po HTTPS w prod wysyłane są cookie `secure` i nagłówek HSTS
(`Strict-Transport-Security: max-age=31536000; includeSubDomains`).

---

## 7. Konfiguracja

### 7.1. Zmienne lokalne (`.env`)

| Zmienna | Znaczenie | Domyślnie |
|---|---|---|
| `APP_ENV` | `local` albo `prod` (błędy, cookie secure, HSTS) | `local` |
| `APP_URL` | publiczny adres bez końcowego `/`; źródło linków absolutnych | `http://localhost:8082` |
| `TRUSTED_PROXY_IPS` | zaufane IP/CIDR reverse proxy, po przecinku | puste |
| `BIND_ADDR` | interfejs publikacji portów | `127.0.0.1` |
| `MYSQL_ROOT_PASSWORD` | hasło root MySQL, używane też przez PMA | — |
| `MYSQL_DATABASE` | nazwa bazy | `budowlanka_rezerwacje` |
| `MYSQL_USER` | konto aplikacji | `app` |
| `MYSQL_PASSWORD` | hasło konta aplikacji | `app123` |
| `PMA_USER` | użytkownik phpMyAdmin | `root` |
| `PMA_PASSWORD` | hasło phpMyAdmin (musi = root) | — |

### 7.2. Zmienne produkcyjne (dodatkowe w `deploy/.env`)

| Zmienna | Znaczenie |
|---|---|
| `PMA_ABSOLUTE_URI` | publiczny URL phpMyAdmin za tunelem, z ukośnikiem na końcu |
| `IMAGE_TAG` | `latest` albo konkretny `sha-...` do rollbacku |
| `RUN_MIGRATIONS` | `0` wyłącza automatyczne migracje w entrypoint (domyślnie `1`) |

### 7.3. Zmienne przekazywane do aplikacji

`config/config.php` wymaga `DB_HOST`, `DB_NAME`, `DB_USER`, `DB_PASS`; opcjonalnie
`DB_PORT`, `APP_ENV`, `APP_URL`, `TRUSTED_PROXY_IPS`. Compose wyprowadza `DB_*`
z `MYSQL_*`, więc w `.env` nie ma dwóch zestawów haseł.

### 7.4. MySQL

`config/mysql/custom.cnf` ustawia `utf8mb4` i `log_bin_trust_function_creators = 1`.
To ostatnie jest potrzebne, bo migracja 010 tworzy funkcje i wyzwalacze jako konto
aplikacji (`app`), a MySQL z binlogiem wymagałby inaczej `SUPER`.

---

## 8. Utrzymanie

### 8.1. Migracje

* Pliki: `database/migrations/NNN-opis.sql`, stosowane rosnąco.
* Runner: `tools/migrate.php` (PDO, `schema_migrations`).
* Uruchamiane automatycznie przez `docker/php/entrypoint.sh` przy starcie `app`.
* Ręcznie: `docker compose exec -T app php /var/www/html/tools/migrate.php`.
* Runner rozumie `DELIMITER` i bloki `BEGIN...END` (test `tools/test-sqlsplit.php`, 8/8).
* Migracje są idempotentne; QA wykonuje 002–010 dwa razy.

### 8.2. Backup

```bash
docker compose exec -T db sh -c \
  'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction "$MYSQL_DATABASE"' \
  > backup-$(date +%F).sql
```

Odtworzenie na czystej bazie: zatrzymaj stos, usuń `data/mysql`, wstaw backup jako
`database/database.sql` (lub zaimportuj ręcznie przez `mysql`), uruchom stos.
Kopia `data/mysql` jest możliwa tylko po zatrzymaniu MySQL (spójność InnoDB).

### 8.3. Typowe awarie

| Objaw | Przyczyna | Rozwiązanie |
|---|---|---|
| `database.sql` to katalog | montaż brakującego pliku | usuń katalog, skopiuj plik, odtwórz wolumen |
| `Can't initialize batch_readline` | jw. | jw. |
| puste tabele po starcie | import tylko przy pustym `data/mysql` | usuń `data/mysql` i uruchom ponownie |
| `Access denied ... SYSTEM_USER` przy migracji 010 | obiekty utworzone wcześniej jako root | usuń je jako root albo odtwórz bazę; runner tworzy je jako `app` |
| `1419 ... SUPER privilege` | brak `log_bin_trust_function_creators` | ustaw `1` w `config/mysql/custom.cnf` i restarcie MySQL |
| PMA nie startuje w prod | profil `tools` | `docker compose --profile tools up -d phpmyadmin` |
| błędne linki w e-mailach | zły `APP_URL` | popraw `.env`, `docker compose up -d --force-recreate` |
| brak HSTS | `APP_ENV != prod` lub brak HTTPS | ustaw prod i poprawny `TRUSTED_PROXY_IPS` |

---

## 9. Rozwiązywanie problemów

### 9.1. Sprawdzenie stanu

```bash
docker compose ps
docker compose logs --tail=200 app db
docker compose exec -T app php /var/www/html/tools/migrate.php --status
docker compose exec -T db sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" "$MYSQL_DATABASE" -e "SHOW TABLES;"'
```

### 9.2. Aplikacja zwraca 500

1. `docker compose logs app` — szczegóły wyjątku są w logu, nie w HTML.
2. Sprawdź `DB_*` w `.env` i czy baza jest healthy.
3. Sprawdź, czy migracje 002–010 są `ZASTOSOWANA`.
4. W trybie lokalnym `display_errors` może pokazać ostrzeżenia; w prod jest wyłączone.

### 9.3. Brak wolnych slotów

* Sprawdź okno `employee_availability` dla dnia tygodnia (`1 = poniedziałek`).
* Sprawdź `employee_days_off` (blokuje cały dzień).
* Sprawdź `employee_breaks` (nakładanie odcina slot).
* Sprawdź rezerwacje `status <> 'anulowana'`.
* Uruchom `docker compose exec -T app php tools/check-slots.php` (13/13).

### 9.4. Historia statusów pusta lub zdublowana

* Historia jest zapisywana przez triggery, nie w PHP.
* Sprawdź, czy `Reservation::setAppUserId()` jest wywoływane przed UPDATE/INSERT.
* Duplikaty: `SELECT reservation_id, COUNT(*) FROM status_history GROUP BY reservation_id HAVING COUNT(*) > 1;`
  — wynik musi być pusty.
* Brak wpisu przy zmianie statusu: sprawdź, czy `trg_history_after_update` istnieje
  (`SHOW TRIGGERS`).

### 9.5. phpMyAdmin za tunelem

Ustaw `PMA_ABSOLUTE_URI` z ukośnikiem na końcu i pamiętaj, że PMA w prod jest
wyłączony domyślnie (profil `tools`). Otwieraj go tylko na czas oceny.

---

## 10. Znane ograniczenia

| Ograniczenie | Dlaczego / co dalej |
|---|---|
| Brak SMTP i prawdziwych e-maili | Cloudflare Tunnel nie przepuszcza SMTP; linki weryfikacji/resetu są pokazywane na ekranie w `local`. |
| Brak SMS/push i płatności | Wymagałyby zewnętrznego dostawcy i sekretów; poza zakresem projektu szkolnego. |
| Brak REST API poza `api-slots` | Aplikacja jest serwerowa (MVC + formularze); JSON obsługuje tylko AJAX wolnych terminów. |
| Filtr dostępności oferty jest kosztowny | Dla każdej pary pracownik+usługa do 7 wywołań `slotsFor()`; przy skali demo ~350 zapytań w najgorszym przypadku 30 dni. Optymalizacja: jedno zbiorcze zapytanie o zajętość. |
| Kalendarz miesiąca woła `slotsFor()` na dzień | ~150–160 zapytań na render kroku daty; akceptowalne przy skali demo, opisane w README. |
| Brak `sp_free_slots` | Świadoma decyzja: algorytm slotów ma jedno źródło prawdy w `AvailabilityService`. |
| Funkcje SQL nie są wszystkie używane w PHP | Są dostępne dla raportów i przyszłych widoków; aktywne użycie mają widoki, triggery i procedura raportu. |
| Brak kolejki i zadań w tle | Projekt nie wymaga cronów; migracje i retencja `email_sends` są proste. |
| Tylko MySQL 8.0 | Użyto widoków, `SIGNAL`, funkcji i `CREATE OR REPLACE VIEW`; MariaDB/MySQL 5.7 wymagałyby korekt. |
| Brak testów jednostkowych PHP | Testy są integracyjne (smoke, sloty, konflikty, splitter SQL), bo projekt nie ma Composera/PHPUnit. |
