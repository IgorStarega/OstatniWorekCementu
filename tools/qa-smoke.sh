#!/usr/bin/env bash
# =========================================================================
# Smoke test QA — OstatniWorekCementu
#
# Odpala się przeciw DZIAŁAJĄCEMU stosowi docker compose. Zakłada:
#   * APP_ENV=local (linki weryfikacji i resetu hasła są pokazywane na ekranie),
#   * bazę z danymi testowymi (database/database.sql), w tym konto
#     tomasz.zielinski@example.com do testu blokady.
#
# Uruchomienie:  bash tools/qa-smoke.sh
# Zmiana adresu: BASE_URL=http://127.0.0.1:8082 bash tools/qa-smoke.sh
#
# Wymaga tylko: bash, curl, docker compose, grep. Żadnych dodatkowych zależności.
# Skrypt jest idempotentny i sprząta po sobie (usuwa konto testowe, resetuje blokadę).
# =========================================================================
set -u

cd "$(dirname "$0")/.." || exit 2

BASE_URL=${BASE_URL:-http://localhost:8082}
DB_SERVICE=${DB_SERVICE:-db}
DB_NAME=${DB_NAME:-budowlanka_rezerwacje}
DB_USER=${DB_USER:-app}
DB_PASS=${DB_PASS:-app123}

if [ -t 1 ]; then
    C_G=$'\033[32m'; C_R=$'\033[31m'; C_Y=$'\033[33m'; C_0=$'\033[0m'
else
    C_G=''; C_R=''; C_Y=''; C_0=''
fi

PASS=0
FAIL=0
SKIP=0

pass() { printf '%sPASS%s %s\n' "$C_G" "$C_0" "$1"; PASS=$((PASS + 1)); }
fail() { printf '%sFAIL%s %s — %s\n' "$C_R" "$C_0" "$1" "$2"; FAIL=$((FAIL + 1)); }
skip() { printf '%sSKIP%s %s — %s\n' "$C_Y" "$C_0" "$1" "$2"; SKIP=$((SKIP + 1)); }

TMP=$(mktemp -d)
SMOKE_EMAIL=""

# --- pomocnicze ----------------------------------------------------------

# Zapytanie do bazy (tylko odczyt/zapis po stronie danych testowych).
dbq() {
    docker compose exec -T "$DB_SERVICE" \
        mysql --default-character-set=utf8mb4 -u"$DB_USER" -p"$DB_PASS" "$DB_NAME" -N -B -e "$1" 2>/dev/null
}

# Żądanie HTTP; kod na stdout, ciało w $TMP/body, nagłówki w $TMP/hdr.
req() {
    local method="$1" url="$2"
    shift 2
    curl -s -o "$TMP/body" -D "$TMP/hdr" -w '%{http_code}' -X "$method" "$@" "$url"
}

# Token CSRF ze wskazanej strony (ustawia ciasteczka w podanym slocie).
get_csrf() {
    local url="$1" jar="$2"
    curl -s -c "$jar" -b "$jar" "$url" \
        | grep -oP 'name="csrf_token" value="\K[^"]+' | head -1
}

# Treść alertów z ostatniej odpowiedzi.
alerts() { grep -oP '<p role="alert">\K[^<]*' "$TMP/body" | tr '\n' '|'; }

# Rezerwacja #2 jest używana przez testy 24c/24d. Bez przywrócenia
# zostawała "zrealizowana" na dzień w przyszłości.
restore_reservation_two() {
    dbq "UPDATE reservations SET status = 'oczekująca' WHERE id = 2" >/dev/null 2>&1
    dbq "DELETE FROM status_history WHERE reservation_id = 2" >/dev/null 2>&1
    dbq "INSERT INTO status_history (reservation_id, old_status, new_status, changed_by, changed_at)
         SELECT id, NULL, status, 7, created_at FROM reservations WHERE id = 2" >/dev/null 2>&1
}

cleanup() {
    restore_reservation_two
    # Rezerwacje założone przez testy etapu 4 (gdyby regresja dopuściła zapis).
    dbq "DELETE FROM reservations WHERE comment = 'QA smoke'" >/dev/null 2>&1
    if [ -n "$SMOKE_EMAIL" ]; then
        dbq "DELETE FROM reservations
             WHERE user_id = (SELECT id FROM users WHERE email = '$SMOKE_EMAIL')" >/dev/null 2>&1
        dbq "DELETE FROM email_sends WHERE email = '$SMOKE_EMAIL'" >/dev/null 2>&1
        dbq "DELETE FROM users WHERE email = '$SMOKE_EMAIL'" >/dev/null 2>&1
    fi
    # Test 55 dezaktywuje usługę 12 — po przebiegu musi wrócić do oferty.
    dbq "UPDATE services SET is_active = 1 WHERE id = 12" >/dev/null 2>&1
    # Konto blokowane w teście 16 musi po skrypcie zostać odblokowane.
    dbq "UPDATE users SET failed_attempts = 0, locked_until = NULL
         WHERE email = 'tomasz.zielinski@example.com'" >/dev/null 2>&1
    # Kategoria z testu XSS nie może zostać w bazie po przerwanym przebiegu.
    dbq "DELETE FROM service_categories WHERE name = '<script>alert(1)</script>'" >/dev/null 2>&1
    # Test dni wolnych nie może zostawić wpisu blokującego kolejny przebieg.
    dbq "DELETE FROM employee_days_off WHERE employee_id = 1 AND date = '2026-12-24'" >/dev/null 2>&1
    dbq "DELETE FROM admin_log WHERE details LIKE '%2026-12-24%'" >/dev/null 2>&1
    # Test zmiany roli przywraca konto Anny; własne konto admina zawsze aktywne.
    dbq "UPDATE users SET role = 'klient' WHERE email = 'anna.kowalska@example.com'" >/dev/null 2>&1
    dbq "UPDATE users SET is_active = 1 WHERE email = 'admin@ostatniworekcementu.pl'" >/dev/null 2>&1
    rm -rf "$TMP"
}
trap cleanup EXIT

# --- preflight -----------------------------------------------------------
# Bez działającego stosu testy kończyłyby się dziesiątkami błędów curl (kod 000).
if ! docker compose ps --status running --services 2>/dev/null | grep -qx "$DB_SERVICE"; then
    echo "BŁĄD: usługa '$DB_SERVICE' nie działa. Uruchom: docker compose up -d" >&2
    exit 2
fi

if [ "$(dbq "SHOW TABLES LIKE 'users'")" != "users" ]; then
    echo "BŁĄD: baza nie ma zaimportowanego schematu. Poczekaj na inicjalizację MySQL." >&2
    exit 2
fi

# Baza bez migracji 005–008 nie przejdzie testów nowych modułów — lepiej
# zatrzymać się od razu z czytelnym komunikatem niż dostać serię FAIL.
MISSING_TABLES=""
for table in status_history admin_log employee_days_off employee_breaks; do
    if [ "$(dbq "SHOW TABLES LIKE '$table'")" != "$table" ]; then
        MISSING_TABLES="$MISSING_TABLES $table"
    fi
done

if [ -n "$MISSING_TABLES" ]; then
    echo "BŁĄD: baza nie ma migracji 005–008 (brak tabel:$MISSING_TABLES). Uruchom migracje z database/migrations/." >&2
    exit 1
fi

if ! curl -fsS -o /dev/null "$BASE_URL/?page=home" 2>/dev/null; then
    echo "BŁĄD: aplikacja nie odpowiada pod $BASE_URL. Uruchom: docker compose up -d" >&2
    exit 2
fi

# --- przygotowanie -------------------------------------------------------
# Reset blokady na wypadek, gdyby poprzedni przebieg przerwał się przed cleanupem.
dbq "UPDATE users SET failed_attempts = 0, locked_until = NULL
     WHERE email = 'tomasz.zielinski@example.com'" >/dev/null 2>&1
dbq "UPDATE services SET is_active = 1 WHERE id = 12" >/dev/null 2>&1

STAMP=$(date +%s%N)
SMOKE_EMAIL="qa${STAMP}@example.com"
SMOKE_FIRST="QaSmoke"
JAR_GUEST="$TMP/guest.txt"
JAR_USER="$TMP/user.txt"

# --- 1. Strona główna: przekierowanie ------------------------------------
code=$(req GET "$BASE_URL/")
if [ "$code" = "302" ]; then
    pass "1. GET / przekierowuje (302)"
else
    fail "1. GET / przekierowuje (302)" "otrzymano $code"
fi

# --- 2. Strona główna: 200, bez błędów PHP -------------------------------
code=$(req GET "$BASE_URL/?page=home")
if [ "$code" = "200" ] && ! grep -qE 'Fatal error|Warning|Notice' "$TMP/body"; then
    pass "2. GET /?page=home = 200 bez błędów PHP"
else
    fail "2. GET /?page=home = 200 bez błędów PHP" "kod=$code"
fi

# --- 3. Nieznana strona = 404 -------------------------------------------
code=$(req GET "$BASE_URL/?page=nieistnieje")
if [ "$code" = "404" ]; then
    pass "3. GET /?page=nieistnieje = 404"
else
    fail "3. GET /?page=nieistnieje = 404" "otrzymano $code"
fi

# --- 4. Rejestracja bez CSRF = 403 --------------------------------------
code=$(req POST "$BASE_URL/?page=register" \
    --data-urlencode "first_name=Bez" --data-urlencode "last_name=Tokenu" \
    --data-urlencode "email=bez.csrf@example.com" --data-urlencode "phone=500600700" \
    --data-urlencode "password=Haslo123!" --data-urlencode "password_confirmation=Haslo123!")
if [ "$code" = "403" ]; then
    pass "4. POST register bez CSRF = 403"
else
    fail "4. POST register bez CSRF = 403" "otrzymano $code"
fi

# --- 5. Rejestracja pełna: link na ekranie (local) -----------------------
CSRF=$(get_csrf "$BASE_URL/?page=register" "$JAR_GUEST")
code=$(req POST "$BASE_URL/?page=register" -b "$JAR_GUEST" -c "$JAR_GUEST" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "first_name=$SMOKE_FIRST" --data-urlencode "last_name=Tester" \
    --data-urlencode "email=$SMOKE_EMAIL" --data-urlencode "phone=500600700" \
    --data-urlencode "password=Haslo123!" --data-urlencode "password_confirmation=Haslo123!")
TOKEN=$(grep -oP 'verify-email(?:&amp;|&)token=\K[0-9a-f]+' "$TMP/body" | head -1)
if grep -q 'Link potwierdzający' "$TMP/body" && [ -n "$TOKEN" ]; then
    pass "5. Rejestracja zwraca link potwierdzający (link na ekranie)"
else
    fail "5. Rejestracja zwraca link potwierdzający (link na ekranie)" "kod=$code, token pusty lub brak linku"
fi

# --- 6. Weryfikacja e-mail tokenem --------------------------------------
code=$(req GET "$BASE_URL/?page=verify-email&token=$TOKEN")
if grep -q 'Adres e-mail został potwierdzony' "$TMP/body"; then
    pass "6. Weryfikacja e-mail linkiem"
else
    fail "6. Weryfikacja e-mail linkiem" "kod=$code, brak potwierdzenia"
fi

# --- 7. Token jednorazowy -----------------------------------------------
code=$(req GET "$BASE_URL/?page=verify-email&token=$TOKEN")
if grep -q 'nieprawidłowy, wygasł lub został już użyty' "$TMP/body"; then
    pass "7. Ten sam token drugi raz odrzucony"
else
    fail "7. Ten sam token drugi raz odrzucony" "kod=$code"
fi

# --- 8. Logowanie nowego konta ------------------------------------------
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_USER")
code=$(req POST "$BASE_URL/?page=login" -b "$JAR_USER" -c "$JAR_USER" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=$SMOKE_EMAIL" --data-urlencode "password=Haslo123!")
code2=$(req GET "$BASE_URL/?page=profile" -b "$JAR_USER" -c "$JAR_USER")
if [ "$code" = "302" ] && grep -q 'Zalogowano jako' "$TMP/body"; then
    pass "8. Logowanie nowego konta działa"
else
    fail "8. Logowanie nowego konta działa" "login=$code, profil=$code2"
fi

# --- 8a. Logowanie trzech ról -------------------------------------------
# Każda rola trafia na swoją stronę startową: panel (admin/pracownik) lub profil (klient).
for entry in \
    "admin@ostatniworekcementu.pl|dashboard" \
    "jan.kowalski@example.com|dashboard" \
    "anna.kowalska@example.com|profile"; do
    creds=${entry%%|*}
    page=${entry##*|}
    JAR="$TMP/role_$RANDOM.txt"
    CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR")
    code=$(req POST "$BASE_URL/?page=login" -b "$JAR" -c "$JAR" \
        --data-urlencode "csrf_token=$CSRF" \
        --data-urlencode "email=$creds" --data-urlencode "password=Haslo123!")
    code2=$(req GET "$BASE_URL/?page=$page" -b "$JAR" -c "$JAR")
    if [ "$code" = "302" ] && [ "$code2" = "200" ] \
       && ! grep -qE 'Fatal error|Warning|Uncaught' "$TMP/body"; then
        pass "8a. logowanie $creds -> 200 bez błędów"
    else
        fail "8a. logowanie $creds" "login=$code $page=$code2"
    fi
done

# --- 9. Duplikat e-maila ------------------------------------------------
CSRF=$(get_csrf "$BASE_URL/?page=register" "$JAR_GUEST")
code=$(req POST "$BASE_URL/?page=register" -b "$JAR_GUEST" -c "$JAR_GUEST" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "first_name=Inny" --data-urlencode "last_name=Tester" \
    --data-urlencode "email=$SMOKE_EMAIL" --data-urlencode "phone=500600701" \
    --data-urlencode "password=Haslo123!" --data-urlencode "password_confirmation=Haslo123!")
if grep -q 'już istnieje' "$TMP/body"; then
    pass "9. Duplikat e-maila odrzucony"
else
    fail "9. Duplikat e-maila odrzucony" "kod=$code"
fi

# --- 10. IDOR: profil ignoruje ?id= -------------------------------------
code=$(req GET "$BASE_URL/?page=profile&id=1" -b "$JAR_USER" -c "$JAR_USER")
if grep -q "$SMOKE_FIRST" "$TMP/body"; then
    pass "10. Profil pokazuje dane zalogowanego (ignoruje ?id=1)"
else
    fail "10. Profil pokazuje dane zalogowanego (ignoruje ?id=1)" "kod=$code, brak $SMOKE_FIRST"
fi

# --- 11. XSS: escaping w profilu ----------------------------------------
CSRF=$(get_csrf "$BASE_URL/?page=profile" "$JAR_USER")
req POST "$BASE_URL/?page=profile" -b "$JAR_USER" -c "$JAR_USER" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "first_name=<script>alert(1)</script>" \
    --data-urlencode "last_name=Tester" --data-urlencode "phone=500600700"
req GET "$BASE_URL/?page=profile" -b "$JAR_USER" -c "$JAR_USER" >/dev/null
if grep -q '&lt;script&gt;' "$TMP/body" && ! grep -q '<script>alert(1)</script>' "$TMP/body"; then
    pass "11. XSS w profilu zescapedowany"
else
    fail "11. XSS w profilu zescapedowany" "brak escapowania lub surowy payload"
fi

# --- 12. CSRF na profilu = 403 ------------------------------------------
code=$(req POST "$BASE_URL/?page=profile" -b "$JAR_USER" -c "$JAR_USER" \
    --data-urlencode "first_name=Hakers" --data-urlencode "last_name=Test" \
    --data-urlencode "phone=500600700")
if [ "$code" = "403" ]; then
    pass "12. POST profilu bez CSRF = 403"
else
    fail "12. POST profilu bez CSRF = 403" "otrzymano $code"
fi

# --- 13. Wylogowanie GET = 405 ------------------------------------------
code=$(req GET "$BASE_URL/?page=logout" -b "$JAR_USER" -c "$JAR_USER")
if [ "$code" = "405" ]; then
    pass "13. GET /?page=logout = 405"
else
    fail "13. GET /?page=logout = 405" "otrzymano $code"
fi

# --- 14. Gość na profilu = 302 na login ---------------------------------
code=$(req GET "$BASE_URL/?page=profile")
if [ "$code" = "302" ] && grep -qi 'location:.*page=login' "$TMP/hdr"; then
    pass "14. Gość na profilu przekierowany na login"
else
    fail "14. Gość na profilu przekierowany na login" "kod=$code"
fi

# --- 15. Rola: klient nie wchodzi na dashboard --------------------------
JAR_ANNA="$TMP/anna.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_ANNA")
req POST "$BASE_URL/?page=login" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=anna.kowalska@example.com" --data-urlencode "password=Haslo123!"
code=$(req GET "$BASE_URL/?page=dashboard" -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "403" ]; then
    pass "15. Klient na dashboard = 403"
else
    fail "15. Klient na dashboard = 403" "otrzymano $code"
fi

# --- 16. Blokada konta po 5 próbach -------------------------------------
JAR_LOCK="$TMP/lock.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_LOCK")
for _ in 1 2 3 4 5; do
    req POST "$BASE_URL/?page=login" -b "$JAR_LOCK" -c "$JAR_LOCK" >/dev/null \
        --data-urlencode "csrf_token=$CSRF" \
        --data-urlencode "email=tomasz.zielinski@example.com" --data-urlencode "password=ZleHaslo!"
done
LOCKED_ALERT=$(grep -q 'zablokowane' "$TMP/body" && echo yes || echo no)
req POST "$BASE_URL/?page=login" -b "$JAR_LOCK" -c "$JAR_LOCK" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=tomasz.zielinski@example.com" --data-urlencode "password=Haslo123!"
if [ "$LOCKED_ALERT" = "yes" ] && grep -q 'zablokowane' "$TMP/body"; then
    pass "16. Blokada konta po 5 nieudanych próbach"
else
    fail "16. Blokada konta po 5 nieudanych próbach" "5. próba=$LOCKED_ALERT, poprawne hasło po blokadzie odrzucone?"
fi

# --- 17. Enumeracja: identyczny komunikat -------------------------------
JAR_E1="$TMP/e1.txt"; JAR_E2="$TMP/e2.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_E1")
req POST "$BASE_URL/?page=login" -b "$JAR_E1" -c "$JAR_E1" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=$SMOKE_EMAIL" --data-urlencode "password=ZleHaslo!"
MSG_EXISTING=$(alerts)
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_E2")
req POST "$BASE_URL/?page=login" -b "$JAR_E2" -c "$JAR_E2" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=nie.ma.takiego@example.com" --data-urlencode "password=ZleHaslo!"
MSG_MISSING=$(alerts)
if [ -n "$MSG_EXISTING" ] && [ "$MSG_EXISTING" = "$MSG_MISSING" ]; then
    pass "17. Komunikat dla istniejącego i nieistniejącego konta identyczny"
else
    fail "17. Komunikat identyczny" "istniejące='$MSG_EXISTING' brak='$MSG_MISSING'"
fi

# --- 18. Schemat bazy ----------------------------------------------------
TABLES_LIST=$(dbq "SHOW TABLES")
COLS=$(dbq "SHOW COLUMNS FROM users" | cut -f1)
MISSING_SCHEMA_TABLES=""
for t in users service_categories services employees employee_services \
         employee_availability employee_breaks employee_days_off reservations \
         status_history admin_log password_resets email_verifications email_sends \
         schema_migrations; do
    if ! printf '%s\n' "$TABLES_LIST" | grep -qx "$t"; then
        MISSING_SCHEMA_TABLES="$MISSING_SCHEMA_TABLES $t"
    fi
done

if [ -z "$MISSING_SCHEMA_TABLES" ] \
    && printf '%s\n' "$COLS" | grep -q '^failed_attempts$' \
    && printf '%s\n' "$COLS" | grep -q '^locked_until$' \
    && printf '%s\n' "$COLS" | grep -q '^email_verified_at$'; then
    pass "18. Schemat: 14 tabel domenowych + schema_migrations + kolumny users"
else
    fail "18. Schemat: 14 tabel domenowych + schema_migrations + kolumny users" "brak:$MISSING_SCHEMA_TABLES"
fi

# --- 18b. schema_migrations zawiera wszystkie migracje z katalogu --------
APPLIED_MIGS=$(dbq "SELECT version FROM schema_migrations ORDER BY version")
EXPECTED_MIGS=$(ls database/migrations/*.sql | xargs -n1 basename | LC_ALL=C sort)
if [ -n "$EXPECTED_MIGS" ] && [ "$APPLIED_MIGS" = "$EXPECTED_MIGS" ]; then
    pass "18b. schema_migrations zawiera wszystkie migracje z katalogu"
else
    fail "18b. schema_migrations zawiera wszystkie migracje z katalogu" "w bazie: $(printf '%s' "$APPLIED_MIGS" | tr '\n' ' ')"
fi

# --- 19. Migracje idempotentne (002–010, dwa razy) -----------------------
# 010 zawiera DELIMITER i bloki BEGIN...END, więc test sprawdza też, że
# plik działa przez zwykłego klienta mysql (nie tylko przez migrate.php).
MIG_OUT="$TMP/mig.txt"
for _ in 1 2; do
    for migration in \
        002-etap2.sql \
        003-etap2.sql \
        004-poprawka-kodowania.sql \
        005-historia-statusow.sql \
        006-log-administratora.sql \
        007-dni-wolne.sql \
        008-przerwy.sql \
        009-indeksy.sql \
        010-widoki-triggery-funkcje.sql; do
        # Te same uprawnienia co runner w kontenerze app (konto aplikacji,
        # nie root) — inaczej test nie wykryłby braku SUPER przy funkcjach.
        docker compose exec -T "$DB_SERVICE" \
            mysql -u"$DB_USER" -p"$DB_PASS" "$DB_NAME" \
            < "database/migrations/$migration" >>"$MIG_OUT" 2>&1
    done
done
if ! grep -qi 'ERROR' "$MIG_OUT"; then
    pass "19. Migracje 002–010 idempotentne (dwa przebiegi)"
else
    fail "19. Migracje 002–010 idempotentne (dwa przebiegi)" "$(grep -i 'ERROR' "$MIG_OUT" | head -1)"
fi

# --- 20. Retencja email_sends -------------------------------------------
OLD=$(dbq "SELECT COUNT(*) FROM email_sends
           WHERE created_at < DATE_SUB(NOW(), INTERVAL 24 HOUR)")
if [ "$OLD" = "0" ]; then
    pass "20. email_sends bez wpisów starszych niż 24 h"
else
    fail "20. email_sends bez wpisów starszych niż 24 h" "starych wpisów: $OLD"
fi

# --- 21. Panel admina: dostęp tylko dla administratora -------------------
JAR_ADMIN="$TMP/admin.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_ADMIN")
req POST "$BASE_URL/?page=login" -b "$JAR_ADMIN" -c "$JAR_ADMIN" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=admin@ostatniworekcementu.pl" --data-urlencode "password=Haslo123!"

for admin_page in admin-dashboard admin-categories admin-services \
                  admin-employees admin-employee-services admin-availability \
                  admin-days-off admin-users admin-reservations admin-log; do
    # Gość: 302 na logowanie.
    code=$(req GET "$BASE_URL/?page=$admin_page")
    if [ "$code" = "302" ] && grep -qi 'location:.*page=login' "$TMP/hdr"; then
        pass "21. gość $admin_page -> 302 login"
    else
        fail "21. gość $admin_page -> 302 login" "otrzymano $code"
    fi

    # Klient: 403, nigdy panel.
    code=$(req GET "$BASE_URL/?page=$admin_page" -b "$JAR_ANNA" -c "$JAR_ANNA")
    if [ "$code" = "403" ]; then
        pass "21. klient $admin_page -> 403"
    else
        fail "21. klient $admin_page -> 403" "otrzymano $code"
    fi

    # Administrator: 200 i wyrenderowany panel.
    code=$(req GET "$BASE_URL/?page=$admin_page" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
    if [ "$code" = "200" ] && grep -q 'Panel administratora' "$TMP/body" \
       && ! grep -qE 'Fatal error|Warning|Notice|Uncaught' "$TMP/body"; then
        pass "21. admin $admin_page -> 200 panel"
    else
        fail "21. admin $admin_page -> 200 panel" "otrzymano $code"
    fi
done

# --- 21b. Polskie znaki z bazy bez podwójnego kodowania ------------------
code=$(req GET "$BASE_URL/?page=admin-categories" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && grep -q 'Ocieplanie budynków' "$TMP/body" \
   && ! grep -q 'Ã³' "$TMP/body"; then
    pass "21b. Polskie znaki z bazy wyświetlają się poprawnie"
else
    fail "21b. Polskie znaki z bazy wyświetlają się poprawnie" "kod=$code, podwójne kodowanie?"
fi

# --- 22. Link do panelu tylko dla administratora ------------------------
req GET "$BASE_URL/?page=home" -b "$JAR_ADMIN" -c "$JAR_ADMIN" >/dev/null
if grep -q 'page=admin-dashboard' "$TMP/body"; then
    pass "22. administrator widzi link do panelu"
else
    fail "22. administrator widzi link do panelu" "brak linku"
fi

req GET "$BASE_URL/?page=home" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null
if ! grep -q 'page=admin-dashboard' "$TMP/body"; then
    pass "22. klient nie widzi linku do panelu"
else
    fail "22. klient nie widzi linku do panelu" "link widoczny"
fi

req GET "$BASE_URL/?page=home" >/dev/null
if ! grep -q 'page=admin-dashboard' "$TMP/body"; then
    pass "22. gość nie widzi linku do panelu"
else
    fail "22. gość nie widzi linku do panelu" "link widoczny"
fi

# --- 24. Rezerwacje: lista i filtry ------------------------------------
JAR_RES="$TMP/res.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_RES")
req POST "$BASE_URL/?page=login" -b "$JAR_RES" -c "$JAR_RES" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=admin@ostatniworekcementu.pl" \
    --data-urlencode "password=Haslo123!"

code=$(req GET "$BASE_URL/?page=admin-reservations" -b "$JAR_RES" -c "$JAR_RES")
if [ "$code" = "200" ] && grep -q 'Rezerwacje' "$TMP/body" \
   && ! grep -qE 'Fatal error|Warning|Notice|Uncaught' "$TMP/body"; then
    pass "24. admin-reservations lista -> 200"
else
    fail "24. admin-reservations lista -> 200" "kod=$code"
fi

# wstrzyknięte filtry nie mogą wywalić SQL
code=$(req GET "$BASE_URL/?page=admin-reservations&status=xss&employee_id=abc&date_from=2026-13-99" \
    -b "$JAR_RES" -c "$JAR_RES")
if [ "$code" = "200" ] && ! grep -qE 'Fatal error|SQLSTATE|Uncaught' "$TMP/body"; then
    pass "24b. Rezerwacje: wstrzyknięte filtry zignorowane"
else
    fail "24b. Rezerwacje: wstrzyknięte filtry zignorowane" "kod=$code"
fi

# zmiana statusu na przygotowanej rezerwacji (id=2 z seeda). Model dopuszcza
# tylko oczekująca -> potwierdzona -> zrealizowana, więc przed testem
# przywracamy stan początkowy i usuwamy historię z poprzedniego przebiegu.
dbq "UPDATE reservations SET status = 'oczekująca' WHERE id = 2" >/dev/null 2>&1
dbq "DELETE FROM status_history WHERE reservation_id = 2" >/dev/null 2>&1

CSRF=$(get_csrf "$BASE_URL/?page=admin-reservations&id=2" "$JAR_RES")
code=$(req POST "$BASE_URL/?page=admin-reservations" -b "$JAR_RES" -c "$JAR_RES" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "action=status" \
    --data-urlencode "id=2" \
    --data-urlencode "status=potwierdzona")
STATUS_NOW=$(dbq "SELECT status FROM reservations WHERE id = 2")
if [ "$code" = "302" ] && [ "$STATUS_NOW" = "potwierdzona" ]; then
    pass "24c. Rezerwacje: zmiana statusu -> 302"
else
    fail "24c. Rezerwacje: zmiana statusu -> 302" "kod=$code status=$STATUS_NOW"
fi

# --- 24d. Historia statusu zapisuje zmianę ------------------------------
CSRF=$(get_csrf "$BASE_URL/?page=admin-reservations&id=2" "$JAR_RES")
req POST "$BASE_URL/?page=admin-reservations" -b "$JAR_RES" -c "$JAR_RES" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "action=status" --data-urlencode "id=2" \
    --data-urlencode "status=zrealizowana"
HIST=$(dbq "SELECT COUNT(*) FROM status_history WHERE reservation_id = 2 AND new_status = 'zrealizowana'")
STATUS_FINAL=$(dbq "SELECT status FROM reservations WHERE id = 2")
if [ "${HIST:-0}" -ge 1 ] && [ "$STATUS_FINAL" = "zrealizowana" ]; then
    pass "24d. Historia statusu zapisuje zmianę"
else
    fail "24d. Historia statusu zapisuje zmianę" "wpisów: ${HIST:-0}, status=$STATUS_FINAL"
fi

# --- 24e. Eksport CSV zwraca plik ---------------------------------------
code=$(req GET "$BASE_URL/?page=admin-reservations-export" -b "$JAR_RES" -c "$JAR_RES")
if [ "$code" = "200" ] && grep -qi 'content-type: text/csv' "$TMP/hdr" \
   && grep -q ';' "$TMP/body" \
   && grep -q $'\xEF\xBB\xBF' "$TMP/body" \
   && ! grep -qE 'Fatal error|Uncaught' "$TMP/body"; then
    pass "24e. Eksport CSV"
else
    fail "24e. Eksport CSV" "kod=$code"
fi

# --- 25. Dashboard: kafelki z realnymi danymi ---------------------------
JAR_DASH="$TMP/dash.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_DASH")
req POST "$BASE_URL/?page=login" -b "$JAR_DASH" -c "$JAR_DASH" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=admin@ostatniworekcementu.pl" \
    --data-urlencode "password=Haslo123!"

code=$(req GET "$BASE_URL/?page=admin-dashboard" -b "$JAR_DASH" -c "$JAR_DASH")
if [ "$code" = "200" ] \
   && grep -q 'Klienci' "$TMP/body" \
   && grep -q 'Na dziś' "$TMP/body" \
   && ! grep -q 'w budowie' "$TMP/body" \
   && ! grep -qE 'Fatal error|Warning|Notice|Uncaught' "$TMP/body"; then
    pass "25. dashboard renders counters, no placeholder"
else
    fail "25. dashboard renders counters, no placeholder" "kod=$code"
fi

# --- 25b. Dashboard: sekcja statystyk -----------------------------------
code=$(req GET "$BASE_URL/?page=admin-dashboard" -b "$JAR_DASH" -c "$JAR_DASH")
if [ "$code" = "200" ] && grep -q 'Przychód' "$TMP/body" \
   && grep -q 'Najczęściej' "$TMP/body" \
   && grep -q 'Wartość w toku' "$TMP/body" \
   && grep -q 'W tym miesiącu' "$TMP/body" \
   && grep -q 'Najbliższe dni wolne' "$TMP/body" \
   && grep -q 'Ostatnie operacje' "$TMP/body" \
   && ! grep -qE 'Fatal error|Warning|Uncaught' "$TMP/body"; then
    pass "25b. dashboard renders statistics"
else
    fail "25b. dashboard renders statistics" "kod=$code"
fi

# --- 26. Dostępność pracownika: render tygodnia --------------------------
JAR_AVAIL="$TMP/avail.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_AVAIL")
req POST "$BASE_URL/?page=login" -b "$JAR_AVAIL" -c "$JAR_AVAIL" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=admin@ostatniworekcementu.pl" \
    --data-urlencode "password=Haslo123!"

code=$(req GET "$BASE_URL/?page=admin-availability&employee_id=1" -b "$JAR_AVAIL" -c "$JAR_AVAIL")
if [ "$code" = "200" ] && grep -q 'Poniedziałek' "$TMP/body" \
   && ! grep -qE 'Fatal error|Warning|Notice|Uncaught' "$TMP/body"; then
    pass "26. admin-availability renders week table"
else
    fail "26. admin-availability renders week table" "kod=$code"
fi

# --- 26b. Dni wolne: dodanie i blokada duplikatu -------------------------
CSRF=$(get_csrf "$BASE_URL/?page=admin-days-off&employee_id=1" "$JAR_AVAIL")
code=$(req POST "$BASE_URL/?page=admin-days-off" -b "$JAR_AVAIL" -c "$JAR_AVAIL" \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "action=add" \
    --data-urlencode "employee_id=1" --data-urlencode "date=2026-12-24" \
    --data-urlencode "reason=Wigilia")
ADDED=$(dbq "SELECT COUNT(*) FROM employee_days_off WHERE employee_id = 1 AND date = '2026-12-24'")
if [ "${ADDED:-0}" -ge 1 ]; then
    pass "26b. Dni wolne: dodanie działa"
else
    fail "26b. Dni wolne: dodanie działa" "kod=$code"
fi

CSRF=$(get_csrf "$BASE_URL/?page=admin-days-off&employee_id=1" "$JAR_AVAIL")
code=$(req POST "$BASE_URL/?page=admin-days-off" -b "$JAR_AVAIL" -c "$JAR_AVAIL" \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "action=add" \
    --data-urlencode "employee_id=1" --data-urlencode "date=2026-12-24" \
    --data-urlencode "reason=Wigilia")
if [ "$code" = "200" ] && grep -q 'już oznaczony jako wolny' "$TMP/body" \
   && ! grep -qE 'SQLSTATE|Fatal error|Uncaught' "$TMP/body"; then
    pass "26c. Dni wolne: duplikat daty odrzucony komunikatem"
else
    fail "26c. Dni wolne: duplikat daty odrzucony komunikatem" "kod=$code"
fi

DAYOFF_LOGGED=$(dbq "SELECT COUNT(*) FROM admin_log
                     WHERE entity = 'employee' AND details LIKE '%2026-12-24%'")
if [ "${DAYOFF_LOGGED:-0}" -ge 1 ]; then
    pass "26d. Dni wolne trafiają do logu operacji"
else
    fail "26d. Dni wolne trafiają do logu operacji" "wpisów: ${DAYOFF_LOGGED:-0}"
fi

dbq "DELETE FROM employee_days_off WHERE employee_id = 1 AND date = '2026-12-24'" >/dev/null 2>&1
dbq "DELETE FROM admin_log WHERE entity = 'employee' AND details LIKE '%2026-12-24%'" >/dev/null 2>&1

# --- 27. Użytkownicy: lista i filtr --------------------------------------
JAR_USR="$TMP/usr.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_USR")
req POST "$BASE_URL/?page=login" -b "$JAR_USR" -c "$JAR_USR" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=admin@ostatniworekcementu.pl" \
    --data-urlencode "password=Haslo123!"

code=$(req GET "$BASE_URL/?page=admin-users" -b "$JAR_USR" -c "$JAR_USR")
if [ "$code" = "200" ] && grep -q 'admin@ostatniworekcementu.pl' "$TMP/body" \
   && ! grep -q 'w budowie' "$TMP/body"; then
    pass "27. admin-users lista bez placeholdera"
else
    fail "27. admin-users lista bez placeholdera" "kod=$code"
fi

# wstrzyknięta rola nie może wywalić SQL
code=$(req GET "$BASE_URL/?page=admin-users&role=haker&active=abc" -b "$JAR_USR" -c "$JAR_USR")
if [ "$code" = "200" ] && ! grep -qE 'Fatal error|SQLSTATE|Uncaught' "$TMP/body"; then
    pass "27b. admin-users: wstrzyknięte filtry zignorowane"
else
    fail "27b. admin-users: wstrzyknięte filtry zignorowane" "kod=$code"
fi

# --- 28. Operacje destrukcyjne tylko przez POST --------------------------
# GET na akcję usuwania nie może niczego usunąć (brak action=delete w URL).
code=$(req GET "$BASE_URL/?page=admin-categories&action=delete&id=1" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && ! grep -qi 'usunięt' "$TMP/body"; then
    pass "28. GET nie usuwa kategorii"
else
    fail "28. GET nie usuwa kategorii" "kod=$code"
fi

# --- 29. XSS w formularzu admina ----------------------------------------
CSRF=$(get_csrf "$BASE_URL/?page=admin-categories" "$JAR_ADMIN")
req POST "$BASE_URL/?page=admin-categories" -b "$JAR_ADMIN" -c "$JAR_ADMIN" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "action=create" \
    --data-urlencode "name=<script>alert(1)</script>" \
    --data-urlencode "description=xss-test"
req GET "$BASE_URL/?page=admin-categories" -b "$JAR_ADMIN" -c "$JAR_ADMIN" >/dev/null
if grep -q '&lt;script&gt;' "$TMP/body" && ! grep -q '<script>alert(1)</script>' "$TMP/body"; then
    pass "29. XSS w kategorii zescapedowany"
else
    fail "29. XSS w kategorii zescapedowany" "brak escapowania"
fi
# sprzątanie: usuń kategorię testową przez POST
XSS_CATEGORY_ID=$(dbq "SELECT id FROM service_categories
                       WHERE name = '<script>alert(1)</script>'
                       ORDER BY id DESC LIMIT 1")
if [ -n "$XSS_CATEGORY_ID" ]; then
    CSRF=$(get_csrf "$BASE_URL/?page=admin-categories" "$JAR_ADMIN")
    req POST "$BASE_URL/?page=admin-categories" -b "$JAR_ADMIN" -c "$JAR_ADMIN" >/dev/null \
        --data-urlencode "csrf_token=$CSRF" \
        --data-urlencode "action=delete" \
        --data-urlencode "id=$XSS_CATEGORY_ID"
fi

# --- 30. Paginacja: nieprawidłowe parametry -----------------------------
code=$(req GET "$BASE_URL/?page=admin-reservations&p=abc" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && ! grep -qE 'Fatal error|SQLSTATE' "$TMP/body"; then
    pass "30. paginacja: p=abc -> strona 1"
else
    fail "30. paginacja: p=abc -> strona 1" "kod=$code"
fi

code=$(req GET "$BASE_URL/?page=admin-reservations&p=-5" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && ! grep -qE 'Fatal error|SQLSTATE' "$TMP/body"; then
    pass "31. paginacja: p=-5 -> strona 1"
else
    fail "31. paginacja: p=-5 -> strona 1" "kod=$code"
fi

# --- 32. Wyszukiwanie: wstrzyknięcie ------------------------------------
code=$(req GET "$BASE_URL/?page=admin-reservations&q=%27%20OR%201%3D1--" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && ! grep -qE 'SQLSTATE|Fatal error' "$TMP/body"; then
    pass "32. wyszukiwanie odporne na wstrzyknięcie"
else
    fail "32. wyszukiwanie odporne na wstrzyknięcie" "kod=$code"
fi

# --- 33. Favicon dostępny -----------------------------------------------
code=$(req GET "$BASE_URL/favicon.svg")
if [ "$code" = "200" ] && grep -qi 'svg' "$TMP/hdr"; then
    pass "33. favicon.svg -> 200"
else
    fail "33. favicon.svg -> 200" "kod=$code"
fi

# --- 34. Paginacja użytkowników -----------------------------------------
code=$(req GET "$BASE_URL/?page=admin-users&p=1" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && ! grep -qE 'Fatal error|SQLSTATE' "$TMP/body"; then
    pass "34. admin-users paginacja p=1 -> 200"
else
    fail "34. admin-users paginacja p=1 -> 200" "kod=$code"
fi

# --- 35. Wyszukiwanie użytkowników --------------------------------------
code=$(req GET "$BASE_URL/?page=admin-users&q=admin" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && grep -q 'admin@ostatniworekcementu.pl' "$TMP/body"; then
    pass "35. admin-users q=admin znajduje konto"
else
    fail "35. admin-users q=admin znajduje konto" "kod=$code"
fi

# --- 36. Zmiana roli cudzego konta --------------------------------------
# bierzemy konto klienta (id z seeda) i zmieniamy na pracownika, potem wracamy
ANNA_ID=$(dbq "SELECT id FROM users WHERE email = 'anna.kowalska@example.com'")
CSRF=$(get_csrf "$BASE_URL/?page=admin-users" "$JAR_ADMIN")
code=$(req POST "$BASE_URL/?page=admin-users" -b "$JAR_ADMIN" -c "$JAR_ADMIN" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "action=role" \
    --data-urlencode "id=$ANNA_ID" \
    --data-urlencode "role=pracownik")
ROLE=$(dbq "SELECT role FROM users WHERE id = $ANNA_ID")
if [ "$ROLE" = "pracownik" ]; then
    pass "36. admin zmienia rolę cudzego konta"
else
    fail "36. admin zmienia rolę cudzego konta" "rola=$ROLE"
fi
# przywróć rolę klient
dbq "UPDATE users SET role = 'klient' WHERE id = $ANNA_ID" >/dev/null 2>&1

# --- 37. Ochrona własnego konta -----------------------------------------
ADMIN_ID=$(dbq "SELECT id FROM users WHERE email = 'admin@ostatniworekcementu.pl'")
CSRF=$(get_csrf "$BASE_URL/?page=admin-users" "$JAR_ADMIN")
req POST "$BASE_URL/?page=admin-users" -b "$JAR_ADMIN" -c "$JAR_ADMIN" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "action=toggle" \
    --data-urlencode "id=$ADMIN_ID"
ACTIVE=$(dbq "SELECT is_active FROM users WHERE id = $ADMIN_ID")
if [ "$ACTIVE" = "1" ]; then
    pass "37. własne konto nie da się zablokować"
else
    fail "37. własne konto nie da się zablokować" "is_active=$ACTIVE"
fi

# --- 38. Log administratora zapisuje operację ---------------------------
JAR_LOG="$TMP/log.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_LOG")
req POST "$BASE_URL/?page=login" -b "$JAR_LOG" -c "$JAR_LOG" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=admin@ostatniworekcementu.pl" --data-urlencode "password=Haslo123!"

CSRF=$(get_csrf "$BASE_URL/?page=admin-categories" "$JAR_LOG")
req POST "$BASE_URL/?page=admin-categories" -b "$JAR_LOG" -c "$JAR_LOG" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "action=create" \
    --data-urlencode "name=Log Test" --data-urlencode "description=test"

LOGGED=$(dbq "SELECT COUNT(*) FROM admin_log WHERE entity = 'category' AND details LIKE '%Log Test%'")
if [ "${LOGGED:-0}" -ge 1 ]; then
    pass "38. admin_log zapisuje operację"
else
    fail "38. admin_log zapisuje operację" "wpisów: ${LOGGED:-0}"
fi

code=$(req GET "$BASE_URL/?page=admin-log" -b "$JAR_LOG" -c "$JAR_LOG")
if [ "$code" = "200" ] && grep -q 'Log Test' "$TMP/body"; then
    pass "38b. admin-log renders entries"
else
    fail "38b. admin-log renders entries" "kod=$code"
fi

# sprzątanie po teście logu
dbq "DELETE FROM service_categories WHERE name = 'Log Test'" >/dev/null 2>&1
dbq "DELETE FROM admin_log WHERE details LIKE '%Log Test%'" >/dev/null 2>&1

# --- 39. Eksport CSV ------------------------------------------------------
code=$(req GET "$BASE_URL/?page=admin-reservations-export" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
ctype=$(grep -i '^content-type:' "$TMP/hdr" | head -1)
if [ "$code" = "200" ] && printf '%s' "$ctype" | grep -qi 'csv'; then
    pass "39. eksport CSV -> 200 + Content-Type text/csv"
else
    fail "39. eksport CSV" "kod=$code, ctype=$ctype"
fi

# --- 40. Dostępność: render tygodnia -------------------------------------
code=$(req GET "$BASE_URL/?page=admin-availability&employee_id=1" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && grep -q 'Poniedziałek' "$TMP/body" \
   && ! grep -qE 'Fatal error|Warning|Notice|Uncaught' "$TMP/body"; then
    pass "40. admin-availability -> 200 z tabelą tygodnia"
else
    fail "40. admin-availability -> 200 z tabelą tygodnia" "kod=$code"
fi

# --- 41. Dni wolne: render ------------------------------------------------
code=$(req GET "$BASE_URL/?page=admin-days-off&employee_id=1" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && ! grep -qE 'Fatal error|Warning|Notice|Uncaught' "$TMP/body"; then
    pass "41. admin-days-off -> 200"
else
    fail "41. admin-days-off -> 200" "kod=$code"
fi

# --- 42. Log operacji: render ---------------------------------------------
code=$(req GET "$BASE_URL/?page=admin-log" -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && ! grep -qE 'Fatal error|Warning|Notice|Uncaught' "$TMP/body"; then
    pass "42. admin-log -> 200"
else
    fail "42. admin-log -> 200" "kod=$code"
fi

# --- 43. Użytkownicy: filtr z wstrzyknięciem ------------------------------
code=$(req GET "$BASE_URL/?page=admin-users&role=haker&active=abc&q=%3Cscript%3E" \
    -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && ! grep -qE 'Fatal error|SQLSTATE|Uncaught' "$TMP/body"; then
    pass "43. admin-users: wstrzyknięte filtry zignorowane"
else
    fail "43. admin-users: wstrzyknięte filtry zignorowane" "kod=$code"
fi

# --- 44. Rezerwacje: filtr z wstrzyknięciem -------------------------------
code=$(req GET "$BASE_URL/?page=admin-reservations&status=xss&employee_id=abc&date_from=2026-13-99" \
    -b "$JAR_ADMIN" -c "$JAR_ADMIN")
if [ "$code" = "200" ] && ! grep -qE 'Fatal error|SQLSTATE|Uncaught' "$TMP/body"; then
    pass "44. admin-reservations: wstrzyknięte filtry zignorowane"
else
    fail "44. admin-reservations: wstrzyknięte filtry zignorowane" "kod=$code"
fi

# --- 45. Panel klienta: dostęp tylko dla klienta -------------------------
JAR_EMP="$TMP/emp.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_EMP")
req POST "$BASE_URL/?page=login" -b "$JAR_EMP" -c "$JAR_EMP" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=jan.kowalski@example.com" --data-urlencode "password=Haslo123!"

for entry in "klient|$JAR_ANNA|200" "pracownik|$JAR_EMP|403" "admin|$JAR_ADMIN|403"; do
    role=${entry%%|*}
    rest=${entry#*|}
    jar=${rest%%|*}
    expected=${rest##*|}
    code=$(req GET "$BASE_URL/?page=my-reservations" -b "$jar" -c "$jar")
    if [ "$code" = "$expected" ] && ! grep -qE 'Fatal error|Warning|Notice|Uncaught' "$TMP/body"; then
        pass "45. my-reservations jako $role -> $expected"
    else
        fail "45. my-reservations jako $role -> $expected" "otrzymano $code"
    fi
done

# --- 46. Regres: klient nie wchodzi na panel pracownika -----------------
code=$(req GET "$BASE_URL/?page=dashboard" -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "403" ]; then
    pass "46. klient na dashboard = 403"
else
    fail "46. klient na dashboard = 403" "otrzymano $code"
fi

# --- 47. IDOR: cudza rezerwacja to 404, nie 403 -------------------------
TOMASZ_RES=$(dbq "SELECT id FROM reservations
                  WHERE user_id = (SELECT id FROM users WHERE email = 'tomasz.zielinski@example.com')
                  LIMIT 1")
if [ -n "$TOMASZ_RES" ]; then
    code=$(req GET "$BASE_URL/?page=reservation&id=$TOMASZ_RES" -b "$JAR_ANNA" -c "$JAR_ANNA")
    if [ "$code" = "404" ]; then
        pass "47. IDOR: cudza rezerwacja GET = 404"
    else
        fail "47. IDOR: cudza rezerwacja GET = 404" "otrzymano $code"
    fi
else
    fail "47. IDOR: cudza rezerwacja GET = 404" "brak rezerwacji Tomasza w bazie"
fi

# --- 48. IDOR POST: anulowanie cudzej rezerwacji nic nie zmienia --------
if [ -n "$TOMASZ_RES" ]; then
    STATUS_BEFORE=$(dbq "SELECT status FROM reservations WHERE id = $TOMASZ_RES")
    CSRF=$(get_csrf "$BASE_URL/?page=my-reservations" "$JAR_ANNA")
    req POST "$BASE_URL/?page=reservation" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
        --data-urlencode "csrf_token=$CSRF" \
        --data-urlencode "action=cancel" \
        --data-urlencode "id=$TOMASZ_RES"
    STATUS_AFTER=$(dbq "SELECT status FROM reservations WHERE id = $TOMASZ_RES")
    if [ "$STATUS_BEFORE" = "$STATUS_AFTER" ]; then
        pass "48. IDOR POST: cudza rezerwacja bez zmian ($STATUS_BEFORE)"
    else
        fail "48. IDOR POST: cudza rezerwacja bez zmian" "przed=$STATUS_BEFORE po=$STATUS_AFTER"
    fi
else
    fail "48. IDOR POST: cudza rezerwacja bez zmian" "brak rezerwacji Tomasza w bazie"
fi

# --- 49. Ręczne wejście na potwierdzenie bez stanu = redirect ----------
req GET "$BASE_URL/?page=booking&step=service&back=1" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null
code=$(req GET "$BASE_URL/?page=booking&step=confirm" -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "302" ] && grep -qi 'location:.*page=booking' "$TMP/hdr"; then
    pass "49. booking&step=confirm bez sesji -> 302 na booking"
else
    fail "49. booking&step=confirm bez sesji -> 302 na booking" "kod=$code"
fi

# --- 50. POST booking bez CSRF = 403 -----------------------------------
code=$(req POST "$BASE_URL/?page=booking&step=service" -b "$JAR_ANNA" -c "$JAR_ANNA" \
    --data-urlencode "service_id=1")
if [ "$code" = "403" ]; then
    pass "50. POST booking bez CSRF = 403"
else
    fail "50. POST booking bez CSRF = 403" "otrzymano $code"
fi

# --- 51. Booking: data wczorajsza nie tworzy rezerwacji -----------------
COUNT_BEFORE=$(dbq "SELECT COUNT(*) FROM reservations")
CSRF=$(get_csrf "$BASE_URL/?page=booking&step=service" "$JAR_ANNA")
req POST "$BASE_URL/?page=booking&step=service" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "service_id=1"
req POST "$BASE_URL/?page=booking&step=employee" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "employee_id=1"
YESTERDAY=$(date -d 'yesterday' +%F)
req POST "$BASE_URL/?page=booking&step=date" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "date=$YESTERDAY"
COUNT_AFTER=$(dbq "SELECT COUNT(*) FROM reservations")
if [ "${COUNT_BEFORE:-0}" = "${COUNT_AFTER:-x}" ]; then
    pass "51. booking z datą wczorajszą bez nowej rezerwacji"
else
    fail "51. booking z datą wczorajszą bez nowej rezerwacji" "przed=$COUNT_BEFORE po=$COUNT_AFTER"
fi

# --- 52. Booking: godzina poza slotami nie tworzy rezerwacji ------------
# Test sprawdza odrzucenie godziny spoza listy slotów, a nie dostępność
# konkretnej usługi. Adam + usługa 5 (240 min) ma realne terminy, np.
# poniedziałek 08:00, mimo przerwy 12:00-12:30.
req POST "$BASE_URL/?page=booking&step=service" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "service_id=5"
req POST "$BASE_URL/?page=booking&step=employee" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "employee_id=3"
BOOK_DATE=""
for offset in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do
    candidate=$(date -d "+$offset day" +%F)
    req POST "$BASE_URL/?page=booking&step=date" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
        --data-urlencode "csrf_token=$CSRF" --data-urlencode "date=$candidate"
    if grep -qi 'location:.*page=booking&step=time' "$TMP/hdr"; then
        BOOK_DATE="$candidate"
        break
    fi
done
COUNT_BEFORE=$(dbq "SELECT COUNT(*) FROM reservations")
req POST "$BASE_URL/?page=booking&step=time" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "start_time=20:00"
COUNT_AFTER=$(dbq "SELECT COUNT(*) FROM reservations")
if [ -n "$BOOK_DATE" ] && [ "${COUNT_BEFORE:-0}" = "${COUNT_AFTER:-x}" ]; then
    pass "52. start_time poza slotami bez nowej rezerwacji"
else
    fail "52. start_time poza slotami bez nowej rezerwacji" "data=$BOOK_DATE przed=$COUNT_BEFORE po=$COUNT_AFTER"
fi

# --- 53. Booking: pracownik nieprzypisany do usługi odrzucony -----------
req POST "$BASE_URL/?page=booking&step=service" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "service_id=1"
COUNT_BEFORE=$(dbq "SELECT COUNT(*) FROM reservations")
code=$(req POST "$BASE_URL/?page=booking&step=employee" -b "$JAR_ANNA" -c "$JAR_ANNA" \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "employee_id=4")
COUNT_AFTER=$(dbq "SELECT COUNT(*) FROM reservations")
if [ "${COUNT_BEFORE:-0}" = "${COUNT_AFTER:-x}" ] \
   && grep -q 'Wybierz pracownika z listy' "$TMP/body"; then
    pass "53. pracownik nieprzypisany do usługi odrzucony"
else
    fail "53. pracownik nieprzypisany do usługi odrzucony" "kod=$code przed=$COUNT_BEFORE po=$COUNT_AFTER"
fi

# --- 54. Pracownik nie zmienia statusu cudzej wizyty -------------------
FOREIGN=$(dbq "SELECT id, status FROM reservations
               WHERE employee_id <> 1
                 AND status IN ('oczekująca', 'potwierdzona')
               ORDER BY id ASC LIMIT 1")
if [ -n "$FOREIGN" ]; then
    FOREIGN_ID=${FOREIGN%%$'\t'*}
    FOREIGN_STATUS=${FOREIGN##*$'\t'}
    if [ "$FOREIGN_STATUS" = "oczekująca" ]; then
        FOREIGN_TARGET="potwierdzona"
    else
        FOREIGN_TARGET="zrealizowana"
    fi
    CSRF=$(get_csrf "$BASE_URL/?page=dashboard" "$JAR_EMP")
    STATUS_BEFORE=$(dbq "SELECT status FROM reservations WHERE id = $FOREIGN_ID")
    code=$(req POST "$BASE_URL/?page=dashboard" -b "$JAR_EMP" -c "$JAR_EMP" \
        --data-urlencode "csrf_token=$CSRF" \
        --data-urlencode "action=status" \
        --data-urlencode "id=$FOREIGN_ID" \
        --data-urlencode "status=$FOREIGN_TARGET")
    STATUS_AFTER=$(dbq "SELECT status FROM reservations WHERE id = $FOREIGN_ID")
    if [ "$code" = "403" ] && [ "$STATUS_BEFORE" = "$STATUS_AFTER" ]; then
        pass "54. pracownik nie zmienia statusu cudzej wizyty (#$FOREIGN_ID)"
    else
        fail "54. pracownik nie zmienia statusu cudzej wizyty" "kod=$code przed=$STATUS_BEFORE po=$STATUS_AFTER"
    fi
else
    fail "54. pracownik nie zmienia statusu cudzej wizyty" "brak cudzej rezerwacji do testu"
fi

# --- 55. Nieaktywna usługa znika z oferty i szczegółów -----------------
CSRF=$(get_csrf "$BASE_URL/?page=admin-services" "$JAR_ADMIN")
code=$(req POST "$BASE_URL/?page=admin-services" -b "$JAR_ADMIN" -c "$JAR_ADMIN" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "action=toggle" \
    --data-urlencode "id=12")
req GET "$BASE_URL/?page=offer" >/dev/null
if [ "$code" = "302" ] && ! grep -q 'page=service&amp;id=12' "$TMP/body"; then
    pass "55. nieaktywna usługa znika z oferty"
else
    fail "55. nieaktywna usługa znika z oferty" "toggle=$code, link nadal widoczny"
fi
code=$(req GET "$BASE_URL/?page=service&id=12")
if [ "$code" = "404" ]; then
    pass "55b. nieaktywna usługa -> szczegóły 404"
else
    fail "55b. nieaktywna usługa -> szczegóły 404" "otrzymano $code"
fi
dbq "UPDATE services SET is_active = 1 WHERE id = 12" >/dev/null 2>&1

# --- 56. Dane testowe: wizyta na dziś albo brak okien w ten dzień --------
# Seed dodaje wizytę "na dziś" tylko wtedy, gdy ktoś pracuje w bieżącym
# dniu tygodnia. W weekend test nie może wymagać rezerwacji na CURDATE().
TODAY_RES=$(dbq "SELECT COUNT(*) FROM reservations WHERE reservation_date = CURDATE() AND status <> 'anulowana'")
TODAY_WINDOW=$(dbq "SELECT COUNT(*) FROM employee_availability WHERE day_of_week = ((DAYOFWEEK(CURDATE()) + 5) % 7) + 1")
if [ "${TODAY_RES:-0}" -ge 1 ] || [ "${TODAY_WINDOW:-0}" -eq 0 ]; then
    pass "56. Dane testowe: wizyta na dziś albo brak okien pracowników"
else
    fail "56. Dane testowe: wizyta na dziś albo brak okien pracowników" \
        "0 rezerwacji na CURDATE(), choć są okna pracy"
fi

# --- 56b. Każda rezerwacja wypada w dzień z oknem pracy pracownika -------
NO_WINDOW=$(dbq "SELECT COUNT(*) FROM reservations r WHERE NOT EXISTS (SELECT 1 FROM employee_availability a WHERE a.employee_id = r.employee_id AND a.day_of_week = ((DAYOFWEEK(r.reservation_date)+5)%7)+1)")
if [ "${NO_WINDOW:-0}" -eq 0 ]; then
    pass "56b. każda rezerwacja w dzień z oknem pracownika"
else
    fail "56b. każda rezerwacja w dzień z oknem pracownika" "$NO_WINDOW rezerwacji poza oknem"
fi

# --- 57. Strona główna: realna oferta z bazy ----------------------------
HOME_SERVICE=$(dbq "SELECT name FROM services WHERE is_active = 1 ORDER BY id LIMIT 1")
code=$(req GET "$BASE_URL/?page=home")
if [ "$code" = "200" ] && [ -n "$HOME_SERVICE" ] \
   && grep -qF "$HOME_SERVICE" "$TMP/body" \
   && ! grep -q 'kolejnym etapie' "$TMP/body"; then
    pass "57. strona główna pokazuje usługi z bazy bez placeholdera"
else
    fail "57. strona główna pokazuje usługi z bazy bez placeholdera" "kod=$code, usługa='$HOME_SERVICE'"
fi

# --- 58. Karta usługi: klient widzi aktywną rezerwację ------------------
code=$(req GET "$BASE_URL/?page=service&id=1" -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "200" ] && grep -q 'page=booking' "$TMP/body" \
   && ! grep -q 'Rezerwacje składa klient' "$TMP/body"; then
    pass "58. karta usługi jako klient ma aktywny przycisk Zarezerwuj"
else
    fail "58. karta usługi jako klient ma aktywny przycisk Zarezerwuj" "kod=$code"
fi

# --- 58b. Karta usługi: gość dostaje link do logowania -------------------
code=$(req GET "$BASE_URL/?page=service&id=1")
if [ "$code" = "200" ] && grep -q 'Zaloguj się, aby zarezerwować' "$TMP/body"; then
    pass "58b. karta usługi jako gość prowadzi do logowania"
else
    fail "58b. karta usługi jako gość prowadzi do logowania" "kod=$code"
fi

# --- 59. Preselekcja usługi z karty -> krok pracownika -------------------
code=$(req GET "$BASE_URL/?page=booking&step=service&service_id=2" -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "302" ] && grep -qi 'location:.*step=employee' "$TMP/hdr"; then
    pass "59. service_id z karty ustawia usługę i przechodzi do pracownika"
else
    fail "59. service_id z karty ustawia usługę i przechodzi do pracownika" "kod=$code"
fi

# --- 60-63. API terminów ------------------------------------------------
TOMORROW=$(date -d 'tomorrow' +%F)
YESTERDAY=$(date -d 'yesterday' +%F)

code=$(req GET "$BASE_URL/?page=api-slots&employee_id=1&service_id=1&date=$TOMORROW" \
    -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "200" ] \
   && grep -qi 'content-type:.*application/json' "$TMP/hdr" \
   && grep -q '"ok":true' "$TMP/body"; then
    pass "60. api-slots zwraca JSON z ok=true"
else
    fail "60. api-slots zwraca JSON z ok=true" "kod=$code"
fi

code=$(req GET "$BASE_URL/?page=api-slots&employee_id=1&service_id=1&date=$TOMORROW")
if [ "$code" = "403" ] && grep -q '"ok":false' "$TMP/body" && ! grep -qi '<html' "$TMP/body"; then
    pass "61. api-slots bez sesji = 403 JSON, nie HTML"
else
    fail "61. api-slots bez sesji = 403 JSON, nie HTML" "kod=$code"
fi

code=$(req GET "$BASE_URL/?page=api-slots&employee_id=1&service_id=99999&date=$TOMORROW" \
    -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "422" ]; then
    pass "62. api-slots z nieistniejącą usługą = 422"
else
    fail "62. api-slots z nieistniejącą usługą = 422" "kod=$code"
fi

code=$(req GET "$BASE_URL/?page=api-slots&employee_id=1&service_id=1&date=$YESTERDAY" \
    -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "422" ] && grep -q 'Data nie może być z przeszłości' "$TMP/body"; then
    pass "63. api-slots z datą wczorajszą = 422"
else
    fail "63. api-slots z datą wczorajszą = 422" "kod=$code"
fi

# --- 64. Przerwa realnie odejmuje sloty ---------------------------------
# Dokładamy Piotrowi tymczasową przerwę 12:00-12:30 we wtorek (poniedziałek
# ma w seedzie aktywną rezerwację 09:00-13:00) i sprawdzamy, że 4-godzinna
# usługa nie startuje w jej środku.
NEXT_TUESDAY=$(date -d 'next tuesday' +%F)
dbq "DELETE FROM employee_breaks WHERE label = 'QA przerwa'" >/dev/null 2>&1
dbq "INSERT INTO employee_breaks (employee_id, day_of_week, start_time, end_time, label)
     VALUES (2, 2, '12:00:00', '12:30:00', 'QA przerwa')" >/dev/null 2>&1
code=$(req GET "$BASE_URL/?page=api-slots&employee_id=2&service_id=3&date=$NEXT_TUESDAY" \
    -b "$JAR_ANNA" -c "$JAR_ANNA")
BREAK_OK=no
if [ "$code" = "200" ] \
   && grep -q '"12:30"' "$TMP/body" \
   && ! grep -q '"11:45"' "$TMP/body" \
   && ! grep -q '"12:00"' "$TMP/body" \
   && ! grep -q '"12:15"' "$TMP/body"; then
    BREAK_OK=yes
fi
dbq "DELETE FROM employee_breaks WHERE label = 'QA przerwa'" >/dev/null 2>&1
if [ "$BREAK_OK" = "yes" ]; then
    pass "64. przerwa 12:00-12:30 usuwa nachodzące sloty"
else
    fail "64. przerwa 12:00-12:30 usuwa nachodzące sloty" "kod=$code"
fi

# --- 65-66. Przełożenie wizyty przez klienta ----------------------------
ANNA_ID=$(dbq "SELECT id FROM users WHERE email = 'anna.kowalska@example.com'")
RES_ROW=$(dbq "SELECT id, reservation_date, start_time, end_time FROM reservations
               WHERE user_id = $ANNA_ID
                 AND reservation_date > CURDATE()
                 AND status IN ('oczekująca', 'potwierdzona')
               ORDER BY id LIMIT 1")
RES_ID=$(printf '%s' "$RES_ROW" | cut -f1)
RES_DATE=$(printf '%s' "$RES_ROW" | cut -f2)
RES_START=$(printf '%s' "$RES_ROW" | cut -f3)
RES_END=$(printf '%s' "$RES_ROW" | cut -f4)

TARGET_DATE=""
TARGET_SLOT=""
TARGET_CSRF=""
if [ -n "$RES_ID" ]; then
    for offset in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do
        candidate=$(date -d "+$offset day" +%F)
        [ "$candidate" = "$RES_DATE" ] && continue

        req GET "$BASE_URL/?page=reschedule&id=$RES_ID&date=$candidate" \
            -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null
        # Wartość radio jest w następnej linii, więc grep działa po samym value.
        candidate_slot=$(grep -oP 'value="\K[0-9]{2}:[0-9]{2}' "$TMP/body" | head -1)
        if [ -n "$candidate_slot" ]; then
            TARGET_DATE="$candidate"
            TARGET_SLOT="$candidate_slot"
            TARGET_CSRF=$(grep -oP 'name="csrf_token" value="\K[^"]+' "$TMP/body" | head -1)
            break
        fi
    done
fi

if [ -n "$TARGET_DATE" ] && [ -n "$TARGET_SLOT" ]; then
    code=$(req POST "$BASE_URL/?page=reschedule&id=$RES_ID" -b "$JAR_ANNA" -c "$JAR_ANNA" \
        --data-urlencode "csrf_token=$TARGET_CSRF" \
        --data-urlencode "id=$RES_ID" \
        --data-urlencode "date=$TARGET_DATE" \
        --data-urlencode "start_time=$TARGET_SLOT")
    NEW_TERM=$(dbq "SELECT CONCAT(reservation_date, ' ', start_time) FROM reservations WHERE id = $RES_ID")
    EXPECTED_TERM="$TARGET_DATE $TARGET_SLOT:00"
    if [ "$code" = "302" ] && [ "$NEW_TERM" = "$EXPECTED_TERM" ]; then
        pass "65. przełożenie wizyty zapisuje nowy termin"
    else
        fail "65. przełożenie wizyty zapisuje nowy termin" "kod=$code termin='$NEW_TERM'"
    fi

    # Ten sam dzień, godzina spoza slotów: 422 albo redirect bez zmiany daty.
    req GET "$BASE_URL/?page=reschedule&id=$RES_ID&date=$TARGET_DATE" \
        -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null
    BAD_CSRF=$(grep -oP 'name="csrf_token" value="\K[^"]+' "$TMP/body" | head -1)
    code=$(req POST "$BASE_URL/?page=reschedule&id=$RES_ID" -b "$JAR_ANNA" -c "$JAR_ANNA" \
        --data-urlencode "csrf_token=$BAD_CSRF" \
        --data-urlencode "id=$RES_ID" \
        --data-urlencode "date=$TARGET_DATE" \
        --data-urlencode "start_time=20:00")
    AFTER_INVALID=$(dbq "SELECT CONCAT(reservation_date, ' ', start_time) FROM reservations WHERE id = $RES_ID")
    if { [ "$code" = "422" ] || [ "$code" = "302" ]; } \
       && [ "$AFTER_INVALID" = "$EXPECTED_TERM" ]; then
        pass "66. przełożenie poza slotami nie zmienia terminu"
    else
        fail "66. przełożenie poza slotami nie zmienia terminu" "kod=$code termin='$AFTER_INVALID'"
    fi

    # Przywrócenie danych demonstracyjnych po teście.
    dbq "UPDATE reservations SET reservation_date = '$RES_DATE',
             start_time = '$RES_START', end_time = '$RES_END'
         WHERE id = $RES_ID" >/dev/null 2>&1
    dbq "DELETE FROM status_history WHERE reservation_id = $RES_ID
             AND old_status = new_status" >/dev/null 2>&1
else
    fail "65. przełożenie wizyty zapisuje nowy termin" "brak przyszłej rezerwacji Anny lub wolnego terminu"
    fail "66. przełożenie poza slotami nie zmienia terminu" "brak danych do testu"
fi

# --- 67. IDOR: cudza rezerwacja w formularzu przełożenia = 404 ----------
if [ -n "${TOMASZ_RES:-}" ]; then
    code=$(req GET "$BASE_URL/?page=reschedule&id=$TOMASZ_RES" -b "$JAR_ANNA" -c "$JAR_ANNA")
    if [ "$code" = "404" ]; then
        pass "67. IDOR: przełożenie cudzej wizyty GET = 404"
    else
        fail "67. IDOR: przełożenie cudzej wizyty GET = 404" "otrzymano $code"
    fi
else
    fail "67. IDOR: przełożenie cudzej wizyty GET = 404" "brak rezerwacji Tomasza w bazie"
fi

# --- 68. Kalendarz miesiąca w kroku daty --------------------------------
req GET "$BASE_URL/?page=booking&step=service&service_id=1" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null
CAL_CSRF=$(get_csrf "$BASE_URL/?page=booking&step=employee" "$JAR_ANNA")
req POST "$BASE_URL/?page=booking&step=employee" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
    --data-urlencode "csrf_token=$CAL_CSRF" --data-urlencode "employee_id=1"
code=$(req GET "$BASE_URL/?page=booking&step=date" -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "200" ] && grep -q 'class="calendar"' "$TMP/body" \
   && grep -q '>Pon<' "$TMP/body"; then
    pass "68. krok daty pokazuje kalendarz miesiąca"
else
    fail "68. krok daty pokazuje kalendarz miesiąca" "kod=$code"
fi

# --- 69. Kontrola cleanupu: rezerwacja #2 wraca do stanu początkowego ---
restore_reservation_two
STATUS_2=$(dbq "SELECT status FROM reservations WHERE id = 2")
if [ "$STATUS_2" = "oczekująca" ]; then
    pass "69. cleanup przywraca rezerwację #2 do statusu oczekująca"
else
    fail "69. cleanup przywraca rezerwację #2 do statusu oczekująca" "status=$STATUS_2"
fi

# --- 70. Każda para pracownik+usługa ma wolny termin w 14 dniach --------
# Test łapie regresję danych: przerwa, urlop albo brak okna nie może
# odebrać wszystkich slotów parze z employee_services.
if RESULT=$(docker compose exec -T app php <<'PHP'
<?php
require '/var/www/html/app/models/Database.php';
require '/var/www/html/app/models/EmployeeAvailability.php';
require '/var/www/html/app/models/EmployeeBreak.php';
require '/var/www/html/app/models/EmployeeDayOff.php';
require '/var/www/html/app/services/AvailabilityService.php';

date_default_timezone_set('Europe/Warsaw');

$config = require '/var/www/html/config/config.php';
$pdo = Database::connect($config['db']);
$availability = new AvailabilityService($pdo);

$rows = $pdo->query(
    'SELECT es.employee_id, es.service_id, s.name
     FROM employee_services es
     JOIN services s ON s.id = es.service_id AND s.is_active = 1'
)->fetchAll();

$bad = [];
foreach ($rows as $row) {
    $total = 0;
    for ($i = 0; $i < 14; $i++) {
        $date = date('Y-m-d', strtotime('+' . $i . ' day'));
        $total += count($availability->slotsFor(
            (int) $row['employee_id'],
            (int) $row['service_id'],
            $date
        ));
    }

    if ($total === 0) {
        $bad[] = sprintf(
            'emp %d + usługa %d (%s)',
            (int) $row['employee_id'],
            (int) $row['service_id'],
            (string) $row['name']
        );
    }
}

if ($bad === []) {
    echo "OK: wszystkie pary pracownik+usługa mają sloty\n";
    exit(0);
}

echo 'BRAK SLOTÓW: ' . implode('; ', $bad) . "\n";
exit(1);
PHP
); then
    pass "70. każda para pracownik+usługa ma min. 1 wolny termin w 14 dniach"
else
    fail "70. każda para pracownik+usługa ma min. 1 wolny termin w 14 dniach" \
        "$(printf '%s' "$RESULT" | tr '\n' ' ')"
fi

# --- 71-94. Etap 5: przypadki brzegowe, CSRF, IDOR, walidacja -------------
# Każdy test jest idempotentny i sprząta po sobie (tymczasowe wpisy mają
# komentarz 'QA smoke' i są usuwane w cleanup()).

# 71. POST bez CSRF na pięciu najważniejszych trasach = 403, bez zmian w bazie.
RES_BEFORE_CSRF=$(dbq "SELECT COUNT(*) FROM reservations")
CSRF_FAIL=0
ANNAS_FUT_ID=$(dbq "SELECT id FROM reservations
    WHERE user_id = $ANNA_ID AND reservation_date > CURDATE()
      AND status IN ('oczekująca','potwierdzona')
    ORDER BY id LIMIT 1")
for entry in \
    "profile|$JAR_ANNA" \
    "booking&step=service|$JAR_ANNA" \
    "reservation|$JAR_ANNA" \
    "reschedule&id=$ANNAS_FUT_ID|$JAR_ANNA" \
    "admin-services|$JAR_ADMIN"; do
    target=${entry%%|*}
    jar=${entry##*|}
    code=$(req POST "$BASE_URL/?page=$target" -b "$jar" -c "$jar" \
        --data-urlencode "id=$ANNAS_FUT_ID" \
        --data-urlencode "action=cancel" \
        --data-urlencode "service_id=1" \
        --data-urlencode "date=$(date -d 'tomorrow' +%F)" \
        --data-urlencode "start_time=08:00")
    [ "$code" = "403" ] || CSRF_FAIL=$((CSRF_FAIL + 1))
done
RES_AFTER_CSRF=$(dbq "SELECT COUNT(*) FROM reservations")
if [ "$CSRF_FAIL" = "0" ] && [ "$RES_BEFORE_CSRF" = "$RES_AFTER_CSRF" ]; then
    pass "71. POST bez CSRF na 5 trasach = 403 i baza bez zmian"
else
    fail "71. POST bez CSRF na 5 trasach = 403 i baza bez zmian" \
        "odrzucone=${CSRF_FAIL}/5, rezerwacje $RES_BEFORE_CSRF -> $RES_AFTER_CSRF"
fi

# 72. Wszystkie trasy admin-* jako klient = 403.
ADMIN_LEAK=0
for admin_page in admin-dashboard admin-categories admin-services admin-employees \
                  admin-employee-services admin-availability admin-days-off \
                  admin-users admin-reservations admin-log; do
    code=$(req GET "$BASE_URL/?page=$admin_page" -b "$JAR_ANNA" -c "$JAR_ANNA")
    [ "$code" = "403" ] || ADMIN_LEAK=$((ADMIN_LEAK + 1))
done
if [ "$ADMIN_LEAK" = "0" ]; then
    pass "72. każda trasa admin-* jako klient = 403"
else
    fail "72. każda trasa admin-* jako klient = 403" "przepuszczone: $ADMIN_LEAK"
fi

# 73. Klient na dashboardzie pracownika = 403.
code=$(req GET "$BASE_URL/?page=dashboard" -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "403" ]; then
    pass "73. klient na dashboardzie = 403"
else
    fail "73. klient na dashboardzie = 403" "otrzymano $code"
fi

# 74. Gość na my-reservations = 302 na login.
code=$(req GET "$BASE_URL/?page=my-reservations")
if [ "$code" = "302" ] && grep -qi 'location:.*page=login' "$TMP/hdr"; then
    pass "74. gość na my-reservations = 302 na login"
else
    fail "74. gość na my-reservations = 302 na login" "kod=$code"
fi

# 75-77. Nieistniejące ID usługi, rezerwacji i przełożenia = 404.
code=$(req GET "$BASE_URL/?page=service&id=99999")
if [ "$code" = "404" ]; then
    pass "75. nieistniejąca usługa = 404"
else
    fail "75. nieistniejąca usługa = 404" "otrzymano $code"
fi

code=$(req GET "$BASE_URL/?page=reservation&id=99999" -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "404" ]; then
    pass "76. nieistniejąca rezerwacja klienta = 404"
else
    fail "76. nieistniejąca rezerwacja klienta = 404" "otrzymano $code"
fi

code=$(req GET "$BASE_URL/?page=reschedule&id=99999" -b "$JAR_ANNA" -c "$JAR_ANNA")
if [ "$code" = "404" ]; then
    pass "77. nieistniejące przełożenie = 404"
else
    fail "77. nieistniejące przełożenie = 404" "otrzymano $code"
fi

# 78. IDOR: POST przełożenia cudzej wizyty = 404 i termin bez zmian.
TOMASZ_RES2=$(dbq "SELECT id FROM reservations
    WHERE user_id = (SELECT id FROM users WHERE email = 'tomasz.zielinski@example.com')
    ORDER BY id LIMIT 1")
if [ -n "$TOMASZ_RES2" ] && [ -n "$ANNAS_FUT_ID" ]; then
    BEFORE_TERM=$(dbq "SELECT CONCAT(reservation_date, ' ', start_time) FROM reservations WHERE id = $TOMASZ_RES2")
    code=$(req POST "$BASE_URL/?page=reschedule&id=$TOMASZ_RES2" -b "$JAR_ANNA" -c "$JAR_ANNA" \
        --data-urlencode "id=$TOMASZ_RES2" \
        --data-urlencode "date=$(date -d 'tomorrow' +%F)" \
        --data-urlencode "start_time=08:00")
    AFTER_TERM=$(dbq "SELECT CONCAT(reservation_date, ' ', start_time) FROM reservations WHERE id = $TOMASZ_RES2")
    if [ "$code" = "404" ] && [ "$BEFORE_TERM" = "$AFTER_TERM" ]; then
        pass "78. IDOR: POST przełożenia cudzej wizyty = 404, termin bez zmian"
    else
        fail "78. IDOR: POST przełożenia cudzej wizyty = 404, termin bez zmian" \
            "kod=$code termin='$BEFORE_TERM' -> '$AFTER_TERM'"
    fi
else
    fail "78. IDOR: POST przełożenia cudzej wizyty = 404, termin bez zmian" "brak danych"
fi

# 79. Rejestracja z duplikatem e-maila = 200 + błąd, liczba kont bez zmian.
USERS_BEFORE=$(dbq "SELECT COUNT(*) FROM users")
CSRF=$(get_csrf "$BASE_URL/?page=register" "$JAR_GUEST")
code=$(req POST "$BASE_URL/?page=register" -b "$JAR_GUEST" -c "$JAR_GUEST" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "first_name=Duplikat" --data-urlencode "last_name=Testowy" \
    --data-urlencode "email=anna.kowalska@example.com" --data-urlencode "phone=500700800" \
    --data-urlencode "password=Haslo123!" --data-urlencode "password_confirmation=Haslo123!")
USERS_AFTER=$(dbq "SELECT COUNT(*) FROM users")
if [ "$code" = "200" ] && grep -q 'już istnieje' "$TMP/body" \
   && [ "$USERS_BEFORE" = "$USERS_AFTER" ]; then
    pass "79. duplikat e-maila = 200 z błędem, liczba kont bez zmian"
else
    fail "79. duplikat e-maila = 200 z błędem, liczba kont bez zmian" \
        "kod=$code konta $USERS_BEFORE -> $USERS_AFTER"
fi

# 80. Rejestracja z niepoprawnym e-mailem = 200 + błąd, bez nowego konta.
USERS_BEFORE=$(dbq "SELECT COUNT(*) FROM users")
CSRF=$(get_csrf "$BASE_URL/?page=register" "$JAR_GUEST")
code=$(req POST "$BASE_URL/?page=register" -b "$JAR_GUEST" -c "$JAR_GUEST" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "first_name=Zly" --data-urlencode "last_name=Email" \
    --data-urlencode "email=niepoprawny-email" --data-urlencode "phone=500700801" \
    --data-urlencode "password=Haslo123!" --data-urlencode "password_confirmation=Haslo123!")
USERS_AFTER=$(dbq "SELECT COUNT(*) FROM users")
if [ "$code" = "200" ] && grep -q 'poprawny adres e-mail' "$TMP/body" \
   && [ "$USERS_BEFORE" = "$USERS_AFTER" ]; then
    pass "80. rejestracja z błędnym e-mailem = 200 + błąd, bez konta"
else
    fail "80. rejestracja z błędnym e-mailem = 200 + błąd, bez konta" \
        "kod=$code konta $USERS_BEFORE -> $USERS_AFTER"
fi

# 81. Rejestracja ze zbyt krótkim hasłem = 200 + błąd.
USERS_BEFORE=$(dbq "SELECT COUNT(*) FROM users")
CSRF=$(get_csrf "$BASE_URL/?page=register" "$JAR_GUEST")
code=$(req POST "$BASE_URL/?page=register" -b "$JAR_GUEST" -c "$JAR_GUEST" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "first_name=Krotkie" --data-urlencode "last_name=Haslo" \
    --data-urlencode "email=qa.krotkie.${STAMP}@example.com" --data-urlencode "phone=500700802" \
    --data-urlencode "password=abc" --data-urlencode "password_confirmation=abc")
USERS_AFTER=$(dbq "SELECT COUNT(*) FROM users")
if [ "$code" = "200" ] && grep -q 'co najmniej 8 znaków' "$TMP/body" \
   && [ "$USERS_BEFORE" = "$USERS_AFTER" ]; then
    pass "81. rejestracja z krótkim hasłem = 200 + błąd"
else
    fail "81. rejestracja z krótkim hasłem = 200 + błąd" \
        "kod=$code konta $USERS_BEFORE -> $USERS_AFTER"
fi

# 82. Rejestracja z niezgodnymi hasłami = 200 + błąd.
USERS_BEFORE=$(dbq "SELECT COUNT(*) FROM users")
CSRF=$(get_csrf "$BASE_URL/?page=register" "$JAR_GUEST")
code=$(req POST "$BASE_URL/?page=register" -b "$JAR_GUEST" -c "$JAR_GUEST" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "first_name=Inne" --data-urlencode "last_name=Hasla" \
    --data-urlencode "email=qa.inne.${STAMP}@example.com" --data-urlencode "phone=500700803" \
    --data-urlencode "password=Haslo123!" --data-urlencode "password_confirmation=Haslo321!")
USERS_AFTER=$(dbq "SELECT COUNT(*) FROM users")
if [ "$code" = "200" ] && grep -q 'Hasła nie są takie same' "$TMP/body" \
   && [ "$USERS_BEFORE" = "$USERS_AFTER" ]; then
    pass "82. rejestracja z niezgodnymi hasłami = 200 + błąd"
else
    fail "82. rejestracja z niezgodnymi hasłami = 200 + błąd" \
        "kod=$code konta $USERS_BEFORE -> $USERS_AFTER"
fi

# 83. Logowanie z błędnym hasłem = 200 + komunikat, sesja nieustawiona.
JAR_BADLOGIN="$TMP/badlogin.txt"
CSRF=$(get_csrf "$BASE_URL/?page=login" "$JAR_BADLOGIN")
code=$(req POST "$BASE_URL/?page=login" -b "$JAR_BADLOGIN" -c "$JAR_BADLOGIN" \
    --data-urlencode "csrf_token=$CSRF" \
    --data-urlencode "email=anna.kowalska@example.com" --data-urlencode "password=ZleHaslo!")
LOGIN_MSG=$(grep -c 'Nieprawidłowy e-mail lub hasło' "$TMP/body")
code2=$(req GET "$BASE_URL/?page=profile" -b "$JAR_BADLOGIN" -c "$JAR_BADLOGIN")
if [ "$code" = "200" ] && [ "$LOGIN_MSG" -gt 0 ] && [ "$code2" = "302" ]; then
    pass "83. błędne hasło = 200 z komunikatem i bez sesji"
else
    fail "83. błędne hasło = 200 z komunikatem i bez sesji" "login=$code profil=$code2"
fi

# 84-86. Walidacja formularza usługi: cena ujemna, duration 0, puste pole.
CSRF_ADMIN=$(get_csrf "$BASE_URL/?page=admin-services" "$JAR_ADMIN")
QA_SERVICE_NAME="QA walidacja ${STAMP}"
code=$(req POST "$BASE_URL/?page=admin-services" -b "$JAR_ADMIN" -c "$JAR_ADMIN" \
    --data-urlencode "csrf_token=$CSRF_ADMIN" --data-urlencode "action=create" \
    --data-urlencode "name=$QA_SERVICE_NAME" --data-urlencode "category_id=1" \
    --data-urlencode "duration_minutes=60" --data-urlencode "price=-10")
QA_ROW=$(dbq "SELECT COUNT(*) FROM services WHERE name = '$QA_SERVICE_NAME'")
if [ "$code" = "200" ] && grep -q 'Cena musi być' "$TMP/body" && [ "$QA_ROW" = "0" ]; then
    pass "84. usługa z ceną ujemną = 200 + błąd, bez wiersza"
else
    fail "84. usługa z ceną ujemną = 200 + błąd, bez wiersza" "kod=$code wiersze=$QA_ROW"
fi

code=$(req POST "$BASE_URL/?page=admin-services" -b "$JAR_ADMIN" -c "$JAR_ADMIN" \
    --data-urlencode "csrf_token=$CSRF_ADMIN" --data-urlencode "action=create" \
    --data-urlencode "name=$QA_SERVICE_NAME" --data-urlencode "category_id=1" \
    --data-urlencode "duration_minutes=0" --data-urlencode "price=100")
QA_ROW=$(dbq "SELECT COUNT(*) FROM services WHERE name = '$QA_SERVICE_NAME'")
if [ "$code" = "200" ] && grep -q 'Czas trwania' "$TMP/body" && [ "$QA_ROW" = "0" ]; then
    pass "85. usługa z duration 0 = 200 + błąd, bez wiersza"
else
    fail "85. usługa z duration 0 = 200 + błąd, bez wiersza" "kod=$code wiersze=$QA_ROW"
fi

code=$(req POST "$BASE_URL/?page=admin-services" -b "$JAR_ADMIN" -c "$JAR_ADMIN" \
    --data-urlencode "csrf_token=$CSRF_ADMIN" --data-urlencode "action=create" \
    --data-urlencode "name=" --data-urlencode "category_id=1" \
    --data-urlencode "duration_minutes=60" --data-urlencode "price=100")
if [ "$code" = "200" ] && grep -q 'Nazwa usługi jest wymagana' "$TMP/body"; then
    pass "86. usługa bez nazwy = 200 + błąd"
else
    fail "86. usługa bez nazwy = 200 + błąd" "kod=$code"
fi

# 87. Rezerwacja z niepoprawną datą 2026-13-45 = odrzucona, bez wiersza.
req GET "$BASE_URL/?page=booking&step=service&service_id=1" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null
CSRF=$(get_csrf "$BASE_URL/?page=booking&step=employee" "$JAR_ANNA")
req POST "$BASE_URL/?page=booking&step=employee" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "employee_id=1"
CSRF=$(get_csrf "$BASE_URL/?page=booking&step=date" "$JAR_ANNA")
RES_BEFORE=$(dbq "SELECT COUNT(*) FROM reservations")
code=$(req POST "$BASE_URL/?page=booking&step=date" -b "$JAR_ANNA" -c "$JAR_ANNA" \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "date=2026-13-45")
RES_AFTER=$(dbq "SELECT COUNT(*) FROM reservations")
if [ "$code" = "200" ] && grep -q 'Podaj poprawną datę' "$TMP/body" \
   && [ "$RES_BEFORE" = "$RES_AFTER" ]; then
    pass "87. rezerwacja z datą 2026-13-45 odrzucona, bez wiersza"
else
    fail "87. rezerwacja z datą 2026-13-45 odrzucona, bez wiersza" \
        "kod=$code rezerwacje $RES_BEFORE -> $RES_AFTER"
fi

# 88. Rezerwacja nieaktywnej usługi = odrzucona.
dbq "UPDATE services SET is_active = 0 WHERE id = 12" >/dev/null 2>&1
CSRF=$(get_csrf "$BASE_URL/?page=booking&step=service" "$JAR_ANNA")
code=$(req POST "$BASE_URL/?page=booking&step=service" -b "$JAR_ANNA" -c "$JAR_ANNA" \
    --data-urlencode "csrf_token=$CSRF" --data-urlencode "service_id=12")
dbq "UPDATE services SET is_active = 1 WHERE id = 12" >/dev/null 2>&1
if [ "$code" = "200" ] && grep -q 'Usługa jest niedostępna' "$TMP/body"; then
    pass "88. rezerwacja nieaktywnej usługi odrzucona"
else
    fail "88. rezerwacja nieaktywnej usługi odrzucona" "kod=$code"
fi

# 89. Przełożenie na termin zajęty przez inną rezerwację = odrzucone.
RES_ROW2=$(dbq "SELECT id, employee_id, service_id, reservation_date, start_time
    FROM reservations
    WHERE user_id = $ANNA_ID AND reservation_date > CURDATE()
      AND status IN ('oczekująca','potwierdzona')
    ORDER BY id LIMIT 1")
RES_ID2=$(printf '%s' "$RES_ROW2" | cut -f1)
RES_EMP2=$(printf '%s' "$RES_ROW2" | cut -f2)
RES_SRV2=$(printf '%s' "$RES_ROW2" | cut -f3)
RES_DATE2=$(printf '%s' "$RES_ROW2" | cut -f4)
RES_START2=$(printf '%s' "$RES_ROW2" | cut -f5)
TMP_SLOT=""
TARGET_DATE=""
if [ -n "$RES_ID2" ]; then
    # Termin docelowy musi mieć wolny slot dla pary pracownik+usługa, ale nie
    # może być to obecna data rezerwacji (tam może nie być już miejsca).
    for offset in $(seq 1 14); do
        candidate=$(date -d "+$offset day" +%F)
        [ "$candidate" = "$RES_DATE2" ] && continue
        req GET "$BASE_URL/?page=api-slots&employee_id=$RES_EMP2&service_id=$RES_SRV2&date=$candidate" \
            -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null
        candidate_slot=$(grep -oP '"slots":\["\K[0-9]{2}:[0-9]{2}' "$TMP/body" | head -1)
        if [ -n "$candidate_slot" ]; then
            TARGET_DATE="$candidate"
            TMP_SLOT="$candidate_slot"
            break
        fi
    done
fi
if [ -n "$TMP_SLOT" ]; then
    dbq "INSERT INTO reservations
         (user_id, employee_id, service_id, final_price, reservation_date,
          start_time, end_time, status, comment)
         SELECT $ANNA_ID, $RES_EMP2, $RES_SRV2, 0.00, '$TARGET_DATE',
                '$TMP_SLOT:00', ADDTIME('$TMP_SLOT:00', SEC_TO_TIME(duration_minutes * 60)),
                'potwierdzona', 'QA smoke'
         FROM services WHERE id = $RES_SRV2" >/dev/null 2>&1
    BEFORE_TERM=$(dbq "SELECT CONCAT(reservation_date, ' ', start_time) FROM reservations WHERE id = $RES_ID2")
    CSRF=$(get_csrf "$BASE_URL/?page=reschedule&id=$RES_ID2&date=$TARGET_DATE" "$JAR_ANNA")
    code=$(req POST "$BASE_URL/?page=reschedule&id=$RES_ID2" -b "$JAR_ANNA" -c "$JAR_ANNA" \
        --data-urlencode "csrf_token=$CSRF" --data-urlencode "id=$RES_ID2" \
        --data-urlencode "date=$TARGET_DATE" --data-urlencode "start_time=$TMP_SLOT")
    AFTER_TERM=$(dbq "SELECT CONCAT(reservation_date, ' ', start_time) FROM reservations WHERE id = $RES_ID2")
    dbq "DELETE FROM reservations WHERE comment = 'QA smoke'" >/dev/null 2>&1
    if { [ "$code" = "422" ] || [ "$code" = "200" ] || [ "$code" = "302" ]; } \
       && [ "$BEFORE_TERM" = "$AFTER_TERM" ]; then
        pass "89. przełożenie na zajęty termin odrzucone, data bez zmian"
    else
        fail "89. przełożenie na zajęty termin odrzucone, data bez zmian" \
            "kod=$code termin '$BEFORE_TERM' -> '$AFTER_TERM'"
    fi
else
    fail "89. przełożenie na zajęty termin odrzucone, data bez zmian" "brak wolnego slotu do testu"
fi

# 90. Przełożenie wizyty anulowanej = odrzucone (302 na szczegóły).
CANCELLED_ID=$(dbq "SELECT id FROM reservations
    WHERE user_id = $ANNA_ID AND status = 'anulowana' ORDER BY id LIMIT 1")
if [ -n "$CANCELLED_ID" ]; then
    code=$(req GET "$BASE_URL/?page=reschedule&id=$CANCELLED_ID" -b "$JAR_ANNA" -c "$JAR_ANNA")
    if [ "$code" = "302" ] && grep -qi 'location:.*page=reservation' "$TMP/hdr"; then
        pass "90. przełożenie wizyty anulowanej odrzucone"
    else
        fail "90. przełożenie wizyty anulowanej odrzucone" "kod=$code"
    fi
else
    fail "90. przełożenie wizyty anulowanej odrzucone" "brak anulowanej rezerwacji Anny"
fi

# 91. Odpowiedzi 4xx/5xx nie zdradzają SQL, ścieżek ani stack trace.
LEAK=0
for leak_url in \
    "?page=service&id=99999" \
    "?page=reservation&id=99999" \
    "?page=api-slots&employee_id=1&service_id=1&date=2026-13-45" \
    "?page=admin-services"; do
    if [ "$leak_url" = "?page=admin-services" ]; then
        req GET "$BASE_URL/$leak_url" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null
    else
        req GET "$BASE_URL/$leak_url" -b "$JAR_ANNA" -c "$JAR_ANNA" >/dev/null
    fi
    if grep -qE 'SQLSTATE|PDOException|/var/www|Stack trace|Fatal error' "$TMP/body"; then
        LEAK=$((LEAK + 1))
    fi
done
if [ "$LEAK" = "0" ]; then
    pass "91. odpowiedzi 4xx nie zawierają SQL, ścieżek ani stack trace"
else
    fail "91. odpowiedzi 4xx nie zawierają SQL, ścieżek ani stack trace" "wycieki: $LEAK"
fi

# 92. .env nie jest śledzony przez Git.
if git ls-files | grep -qx '.env'; then
    fail "92. .env nie jest w repozytorium" "plik .env jest śledzony"
else
    pass "92. .env nie jest w repozytorium"
fi

# 93. Liczba obiektów: 14 tabel bazowych (bez schema_migrations),
# 5 widoków, 6 wyzwalaczy, 4 funkcje i 1 procedura z migracji 010.
APP_TABLES=$(dbq "SELECT COUNT(*) FROM information_schema.TABLES
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME <> 'schema_migrations'
      AND TABLE_TYPE = 'BASE TABLE'")
APP_VIEWS=$(dbq "SELECT COUNT(*) FROM information_schema.VIEWS
    WHERE TABLE_SCHEMA = DATABASE()")
APP_TRIGGERS=$(dbq "SELECT COUNT(*) FROM information_schema.TRIGGERS
    WHERE TRIGGER_SCHEMA = DATABASE()")
APP_FUNCTIONS=$(dbq "SELECT COUNT(*) FROM information_schema.ROUTINES
    WHERE ROUTINE_SCHEMA = DATABASE() AND ROUTINE_TYPE = 'FUNCTION'")
APP_PROCEDURES=$(dbq "SELECT COUNT(*) FROM information_schema.ROUTINES
    WHERE ROUTINE_SCHEMA = DATABASE() AND ROUTINE_TYPE = 'PROCEDURE'")
DDL_TABLES=$(grep -c 'CREATE TABLE' database/database-bez-rekordow.sql)
if [ "$APP_TABLES" = "14" ] && [ "$DDL_TABLES" = "14" ] \
   && [ "$APP_VIEWS" = "5" ] && [ "$APP_TRIGGERS" = "6" ] \
   && [ "$APP_FUNCTIONS" = "4" ] && [ "$APP_PROCEDURES" = "1" ]; then
    pass "93. baza: 14 tabel, 5 widoków, 6 triggerów, 4 funkcje, 1 procedura"
else
    fail "93. baza: 14 tabel, 5 widoków, 6 triggerów, 4 funkcje, 1 procedura" \
        "tabele=$APP_TABLES DDL=$DDL_TABLES widoki=$APP_VIEWS triggery=$APP_TRIGGERS funkcje=$APP_FUNCTIONS procedury=$APP_PROCEDURES"
fi

# 94. Każda tabela bazowa ma klucz główny (widoki nie mają PK).
NO_PK=$(dbq "SELECT COUNT(*) FROM information_schema.TABLES t
    WHERE t.TABLE_SCHEMA = DATABASE()
      AND t.TABLE_TYPE = 'BASE TABLE'
      AND NOT EXISTS (SELECT 1 FROM information_schema.STATISTICS s
                      WHERE s.TABLE_SCHEMA = t.TABLE_SCHEMA
                        AND s.TABLE_NAME = t.TABLE_NAME
                        AND s.INDEX_NAME = 'PRIMARY')")
if [ "$NO_PK" = "0" ]; then
    pass "94. każda tabela ma klucz główny"
else
    fail "94. każda tabela ma klucz główny" "tabele bez PK: $NO_PK"
fi

# 95. Kolumny *_id w tabelach bazowych mają FK (widoki tylko dziedziczą nazwy).
NO_FK=$(dbq "SELECT COUNT(*) FROM information_schema.COLUMNS c
    JOIN information_schema.TABLES t
      ON t.TABLE_SCHEMA = c.TABLE_SCHEMA AND t.TABLE_NAME = c.TABLE_NAME
    WHERE c.TABLE_SCHEMA = DATABASE()
      AND t.TABLE_TYPE = 'BASE TABLE'
      AND c.COLUMN_NAME LIKE '%\\_id'
      AND NOT EXISTS (SELECT 1 FROM information_schema.KEY_COLUMN_USAGE k
                      WHERE k.TABLE_SCHEMA = c.TABLE_SCHEMA
                        AND k.TABLE_NAME = c.TABLE_NAME
                        AND k.COLUMN_NAME = c.COLUMN_NAME
                        AND k.REFERENCED_TABLE_NAME IS NOT NULL)
      AND NOT (c.TABLE_NAME = 'admin_log' AND c.COLUMN_NAME = 'entity_id')")
if [ "$NO_FK" = "0" ]; then
    pass "95. każda kolumna *_id ma klucz obcy (poza admin_log.entity_id)"
else
    fail "95. każda kolumna *_id ma klucz obcy" "bez FK: $NO_FK"
fi

# 96. Nagłówki bezpieczeństwa obecne na stronie publicznej.
req GET "$BASE_URL/?page=home" >/dev/null
if grep -qi '^x-content-type-options: nosniff' "$TMP/hdr" \
   && grep -qi '^content-security-policy:' "$TMP/hdr" \
   && grep -qi '^referrer-policy:' "$TMP/hdr"; then
    pass "96. nagłówki bezpieczeństwa (CSP, nosniff, referrer) są wysyłane"
else
    fail "96. nagłówki bezpieczeństwa (CSP, nosniff, referrer) są wysyłane" "brak nagłówka"
fi

# 97. Filtr dostępności oferty: 200, a każda pokazana usługa ma wolny slot
# w ciągu 7 dni. Sprawdzamy panel po stronie serwera (GET), nie JS.
code=$(req GET "$BASE_URL/?page=offer&available=7")
SERVICE_IDS=$(grep -oP 'page=service&amp;id=\K[0-9]+' "$TMP/body" | sort -u | tr '\n' ',' | sed 's/,$//')
if [ "$code" = "200" ] && [ -n "$SERVICE_IDS" ] \
   && ! grep -qE 'Fatal error|Warning|Notice' "$TMP/body"; then
    SLOT_RESULT=$(docker compose exec -T -e OFFER_SERVICE_IDS="$SERVICE_IDS" app php <<'PHP'
<?php
require '/var/www/html/app/models/Database.php';
require '/var/www/html/app/models/EmployeeAvailability.php';
require '/var/www/html/app/models/EmployeeBreak.php';
require '/var/www/html/app/models/EmployeeDayOff.php';
require '/var/www/html/app/services/AvailabilityService.php';

date_default_timezone_set('Europe/Warsaw');
$config = require '/var/www/html/config/config.php';
$pdo = Database::connect($config['db']);
$availability = new AvailabilityService($pdo);

$ids = array_filter(array_map('intval', explode(',', (string) getenv('OFFER_SERVICE_IDS'))));
$bad = [];

foreach ($ids as $serviceId) {
    $statement = $pdo->prepare(
        'SELECT es.employee_id
         FROM employee_services es
         JOIN employees e ON e.id = es.employee_id
         JOIN users u ON u.id = e.user_id
         WHERE es.service_id = :service_id AND e.is_active = 1 AND u.is_active = 1'
    );
    $statement->execute(['service_id' => $serviceId]);
    $employees = $statement->fetchAll(PDO::FETCH_COLUMN);

    $hasSlot = false;
    foreach ($employees as $employeeId) {
        for ($offset = 0; $offset < 7; $offset++) {
            $date = date('Y-m-d', strtotime('+' . $offset . ' day'));
            if ($availability->slotsFor((int) $employeeId, $serviceId, $date) !== []) {
                $hasSlot = true;
                break 2;
            }
        }
    }

    if (!$hasSlot) {
        $bad[] = (string) $serviceId;
    }
}

if ($bad === []) {
    echo "OK\n";
    exit(0);
}

echo 'BRAK SLOTÓW: ' . implode(',', $bad) . "\n";
exit(1);
PHP
)
    if [ "$SLOT_RESULT" = "OK" ]; then
        pass "97. oferta available=7: każda usługa ma wolny slot w 7 dniach"
    else
        fail "97. oferta available=7: każda usługa ma wolny slot w 7 dniach" \
            "$(printf '%s' "$SLOT_RESULT" | tr '\n' ' ')"
    fi
else
    fail "97. oferta available=7: każda usługa ma wolny slot w 7 dniach" \
        "kod=$code usługi='${SERVICE_IDS:-brak}'"
fi

# --- testy wymagające przeglądarki lub restartu kontenera ----------------
skip "Widok 500 przy błędnym DB_PASS" "wymaga restartu kontenera z innym DB_PASS (environment w compose); nie testujemy w tym przebiegu"
skip "Wizualna ocena formularzy / responsywność / czytelność błędów" "wymaga przeglądarki — patrz tools/qa-manual.md"

# --- podsumowanie --------------------------------------------------------
TOTAL=$((PASS + FAIL))
printf '\n%s/%s PASS, %s FAIL, %s SKIP\n' "$PASS" "$TOTAL" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ] || exit 1
