# Deploy produkcyjny — obraz GHCR

Gotowy stos produkcyjny: aplikacja z `ghcr.io/igorstarega/ostatniworekcementu`,
MySQL 8.0 i opcjonalny phpMyAdmin (profil `tools`, domyślnie wyłączony).
**Nie służy do rozwoju** — do tego jest `docker-compose.yml` w katalogu głównym
(build z kodu i bind mount).

Wszystkie polecenia wykonuj w katalogu `deploy/`.

## Pierwsze uruchomienie

### 1. Konfiguracja

```bash
cp .env.example .env
```

Uzupełnij hasła. **`PMA_PASSWORD` musi być identyczne z `MYSQL_ROOT_PASSWORD`** —
phpMyAdmin loguje się do bazy jako `root`. Ustaw też `APP_URL` (w `prod` musi
zaczynać się od `https://`) oraz `TRUSTED_PROXY_IPS`, jeśli przed aplikacją stoi
kontener reverse proxy (np. `cloudflared`).

### 2. Schemat bazy — obowiązkowo

```bash
cp ../database/database.sql ./database.sql
```

Sprawdź, że to **plik**, a nie katalog:

```bash
test -f database.sql && echo "OK: plik" || echo "BŁĄD: brak pliku"
```

Import wykonuje się **tylko raz**, przy pustym `./data/mysql`.

> **Najczęstsza awaria: `database.sql` jako katalog.** Jeśli plik nie istnieje,
> Docker przy montażu wolumenu tworzy **katalog** o tej nazwie. MySQL dostaje
> katalog zamiast pliku SQL i kończy pracę błędem
> `ERROR: Can't initialize batch_readline`, a baza zostaje pusta.
> Po takiej awarii (tylko na świeżej instalacji!) usuń katalog i wolumen danych,
> skopiuj prawdziwy plik i uruchom ponownie:
>
> ```bash
> docker compose down
> rm -rf database.sql data/mysql
> cp ../database/database.sql ./database.sql
> test -f database.sql
> docker compose up -d
> ```

### 3. Konfiguracja MySQL

Compose montuje `./config/mysql` (kodowanie `utf8mb4`). Plik
`deploy/config/mysql/custom.cnf` jest już w repozytorium, więc nie trzeba go
kopiować ręcznie. Bez tego pliku MySQL użyłby domyślnej konfiguracji.

### 4. Start

```bash
# tylko gdy pakiet GHCR jest prywatny (PAT z read:packages)
docker login ghcr.io -u IgorStarega

docker compose pull
docker compose up -d
```

Sprawdź stan:

```bash
docker compose ps
docker compose logs -f app
```

Aplikacja: `http://127.0.0.1:8082/` (lokalnie) lub `APP_URL` za tunelem.
phpMyAdmin nie startuje domyślnie (profil `tools`). Na czas oceny:
`docker compose --profile tools up -d phpmyadmin`, potem `http://127.0.0.1:8084/`.
Za tunelem ustaw `PMA_ABSOLUTE_URI` z ukośnikiem na końcu, np. `https://php.dziadu.dev/`.

## Sprawdzenie po starcie

```bash
docker compose logs app | grep -i migrate
docker compose exec db sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" "$MYSQL_DATABASE" -e "SHOW TABLES;"'
# 14 tabel domenowych + schema_migrations + 5 widoków (obiekty 010)
docker compose exec app php -r 'var_dump(getenv("DB_PASS"));'
# ma zwrócić wartość, nie false
```

## Co wysłać do oceny

| Co | Wartość / instrukcja |
|---|---|
| Link aplikacji | <https://owc.dziadu.dev> (lokalnie: <http://127.0.0.1:8082/>) |
| Konto klienta | `anna.kowalska@example.com` / `Haslo123!` |
| Konto pracownika | `jan.kowalski@example.com` / `Haslo123!` |
| Konto administratora | `admin@ostatniworekcementu.pl` / `Haslo123!` |
| Link phpMyAdmin | <https://php.dziadu.dev/> (po podniesieniu profilu, patrz niżej) |
| Podniesienie PMA na czas oceny | `cd deploy && docker compose --profile tools up -d phpmyadmin` — logowanie: `root` / `MYSQL_ROOT_PASSWORD` z `.env`. Po ocenie: `docker compose stop phpmyadmin`. W produkcie PMA **nie startuje domyślnie** (`profiles: ["tools"]`, `restart: "no"`). |
| Repozytorium GitHub | <https://github.com/IgorStarega/OstatniWorekCementu> |
| Dokumentacja techniczna | [`../docs/DOKUMENTACJA.md`](../docs/DOKUMENTACJA.md) oraz <https://github.com/IgorStarega/OstatniWorekCementu/blob/main/docs/DOKUMENTACJA.md> |
| Opis widoków, triggerów, funkcji | [`../docs/WIDOKI-WYZWALACZE-FUNKCJE.txt`](../docs/WIDOKI-WYZWALACZE-FUNKCJE.txt) oraz <https://github.com/IgorStarega/OstatniWorekCementu/blob/main/docs/WIDOKI-WYZWALACZE-FUNKCJE.txt> |

Hasła kont testowych są takie same w całym projekcie (hash w bazie to `Haslo123!`).
Konta są potwierdzone, więc logowanie działa od razu.

## Aktualizacja

```bash
docker compose pull
docker compose up -d
```

`latest` w GHCR powstaje **dopiero po smoke teście** w GitHub Actions, więc nie
zawiera nieprzetestowanego kodu. Do rollbacku przypnij konkretny obraz:

```dotenv
IMAGE_TAG=sha-0123abc
```

i ponownie wykonaj `docker compose pull && docker compose up -d`.

## Aktualizacja istniejącej bazy

Nowy `database.sql` **nie** nadpisze istniejących danych — import działa tylko
przy pustym `./data/mysql`. Obraz aplikacji zawiera katalog `database/migrations/`
oraz runner `tools/migrate.php`, który uruchamia się **automatycznie przy każdym
starcie kontenera `app`** (przed startem Apache) i aplikuje brakujące migracje.

Sprawdzenie stanu migracji w logach i w kontenerze:

```bash
docker compose logs app | grep -i migrate
docker compose exec app php /var/www/html/tools/migrate.php --status
```

Po migracjach baza ma **14 tabel domenowych + `schema_migrations` + 5 widoków,
6 wyzwalaczy, 4 funkcje i 1 procedurę** (m.in. `status_history`, `admin_log`,
`employee_days_off`). Automat można wyłączyć zmienną środowiskową `RUN_MIGRATIONS=0`.

Opis migracji i zasady regenerowania `database.sql` są w głównym `README.md`
(sekcja „Aktualizacja istniejącej bazy”).

## Ważne

- `container_name` jest **globalny w obrębie jednego demona Dockera** — nie
  uruchamiaj dwóch kopii tego stosu na tym samym hoście (`owc-app`, `owc-db`,
  `owc-phpmyadmin` się zderzą).
- `deploy/.env`, `database.sql` i `data/` są w `.gitignore` —
  nie commituj haseł ani kopii bazy.
- Nie montuj kodu aplikacji do kontenera `app`; obraz jest samodzielny.
- Po zmianie `.env` odtwórz kontenery: `docker compose up -d --force-recreate`.
