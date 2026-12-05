<?php
// Operacje bazodanowe na rezerwacjach (odczyt z JOIN-ami i zmiana statusu).
class Reservation
{
    // Jedyne dozwolone statusy — zgodne z enumem w bazie.
    public const STATUSES = ['oczekująca', 'potwierdzona', 'zrealizowana', 'anulowana'];

    // Dozwolone przejścia statusów. Administrator podlega tej samej mapie —
    // zmiana wstecz (np. zrealizowana → potwierdzona) nie jest dozwolona.
    private const ALLOWED_TRANSITIONS = [
        'oczekująca'   => ['potwierdzona', 'anulowana'],
        'potwierdzona' => ['zrealizowana'],
    ];

    // Wspólny warunek "wizyta już się rozpoczęła", liczony zegarem bazy.
    // Dzięki temu widok klienta i cancel() nie rozjadą się, gdy PHP i MySQL
    // będą miały inną strefę czasową.
    private const ALREADY_STARTED_SQL =
        '(reservation_date < CURDATE()
          OR (reservation_date = CURDATE() AND start_time <= CURTIME()))';

    private $pdo;

    public function __construct(PDO $pdo)
    {
        $this->pdo = $pdo;
    }

    // Lista rezerwacji z danymi klienta, pracownika i usługi.
    // Filtry trafiają wyłącznie jako placeholdery — nigdy do treści SQL.
    public function list(array $filters, int $limit = 0, int $offset = 0): array
    {
        [$where, $params] = $this->buildWhere($filters);

        $sql = $this->baseSelect()
            . $where
            . ' ORDER BY r.reservation_date DESC, r.start_time DESC, r.id DESC';

        if ($limit > 0) {
            $sql .= ' LIMIT :limit OFFSET :offset';
        }

        $statement = $this->pdo->prepare($sql);

        foreach ($params as $name => $value) {
            $statement->bindValue(
                ':' . $name,
                $value,
                is_int($value) ? PDO::PARAM_INT : PDO::PARAM_STR
            );
        }

        if ($limit > 0) {
            $statement->bindValue(':limit', $limit, PDO::PARAM_INT);
            $statement->bindValue(':offset', max(0, $offset), PDO::PARAM_INT);
        }

        $statement->execute();

        return $statement->fetchAll();
    }

    public function count(array $filters): int
    {
        [$where, $params] = $this->buildWhere($filters);

        // Widok ma te same kolumny i JOIN-y co baseSelect(), więc WHERE
        // zbudowany przez buildWhere() działa bez zmian.
        $statement = $this->pdo->prepare(
            'SELECT COUNT(*) FROM v_reservation_full r'
            . $where
        );
        $statement->execute($params);

        return (int) $statement->fetchColumn();
    }

    // Pełne szczegóły jednej rezerwacji (te same JOIN-y co na liście).
    public function find(int $id): ?array
    {
        $statement = $this->pdo->prepare(
            $this->baseSelect() . ' WHERE r.id = :id LIMIT 1'
        );
        $statement->execute(['id' => $id]);
        $reservation = $statement->fetch();

        return $reservation ?: null;
    }

    // Najbliższe rezerwacje na pulpit: od dziś, bez anulowanych.
    // Widok zwraca własne nazwy kolumn, więc aliasujemy je do kluczy,
    // których oczekuje widok panelu (id, reservation_date, start_time).
    public function upcoming(int $limit = 5): array
    {
        $statement = $this->pdo->prepare(
            "SELECT reservation_id AS id,
                    `date` AS reservation_date,
                    `start` AS start_time,
                    status, client_name, service_name
             FROM v_upcoming_visits
             ORDER BY `date` ASC, `start` ASC
             LIMIT :limit"
        );
        $statement->bindValue(':limit', $limit, PDO::PARAM_INT);
        $statement->execute();

        return $statement->fetchAll();
    }

    // Ostatnie rezerwacje — używane na pulpicie, gdy nie ma nadchodzących.
    // v_upcoming_visits celowo zawiera tylko przyszłość i dziś, więc pełna
    // historia (także anulowane i przeszłe) pochodzi z v_reservation_full.
    public function recent(int $limit = 5): array
    {
        $statement = $this->pdo->prepare(
            "SELECT r.id, r.reservation_date, r.start_time, r.status,
                    r.client_name, r.service_name
             FROM v_reservation_full r
             ORDER BY r.reservation_date DESC, r.start_time DESC, r.id DESC
             LIMIT :limit"
        );
        $statement->bindValue(':limit', max(1, $limit), PDO::PARAM_INT);
        $statement->execute();

        return $statement->fetchAll();
    }

    // Zmiana statusu z whitelistą wartości — walidacja należy do modelu,
    // bo sam kontroler nie może być jedyną barierą. SELECT ... FOR UPDATE
    // blokuje wiersz, więc dwa równoległe kliknięcia nie zapiszą sprzecznej historii.
    public function updateStatus(int $id, string $status, ?int $changedBy = null): bool
    {
        if (!in_array($status, self::STATUSES, true)) {
            return false;
        }

        $this->pdo->beginTransaction();

        try {
            $statement = $this->pdo->prepare(
                'SELECT status FROM reservations WHERE id = :id FOR UPDATE'
            );
            $statement->execute(['id' => $id]);
            $oldStatus = $statement->fetchColumn();

            if ($oldStatus === false) {
                $this->pdo->rollBack();
                return false;
            }

            $oldStatus = (string) $oldStatus;

            // Bez zmiany nie ma wpisu — historia ma opisywać faktyczne operacje.
            if ($oldStatus === $status) {
                $this->pdo->rollBack();
                return true;
            }

            // Dozwolone są tylko przejścia z mapy. Admin nie ma osobnej,
            // szerszej ścieżki — każda zmiana statusu przechodzi tę kontrolę.
            $allowed = self::ALLOWED_TRANSITIONS[$oldStatus] ?? [];
            if (!in_array($status, $allowed, true)) {
                $this->pdo->rollBack();
                return false;
            }

            // Trigger trg_history_after_update zapisuje wpis z @app_user_id.
            $this->setAppUserId($changedBy);

            $statement = $this->pdo->prepare(
                'UPDATE reservations SET status = :status WHERE id = :id'
            );
            $statement->execute([
                'status' => $status,
                'id'     => $id,
            ]);

            $this->pdo->commit();

            return true;
        } catch (Throwable $exception) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }

            throw $exception;
        }
    }

    // Nowa rezerwacja klienta. Cała sekwencja w JEDNEJ transakcji, bo między
    // odczytem ceny/usługi a INSERT-em ktoś może zmienić dane. Zwraca wynik
    // zamiast rzucać wyjątkiem — kontroler pokazuje klientowi 'error',
    // a szczegóły trafiają do error_log().
    public function create(
        int $userId,
        int $serviceId,
        int $employeeId,
        string $date,
        string $startTime,
        string $comment
    ): array {
        try {
            $this->pdo->beginTransaction();

            // Data i godzina są walidowane również tutaj — model nie może
            // zakładać, że przyszedł poprawny formularz.
            $parsedDate = DateTime::createFromFormat('Y-m-d', $date);
            if ($parsedDate === false || $parsedDate->format('Y-m-d') !== $date) {
                $this->pdo->rollBack();

                return ['ok' => false, 'id' => null, 'error' => 'Nieprawidłowa data rezerwacji.'];
            }

            $normalizedStart = self::normalizeTime($startTime);
            $parsedStart = DateTime::createFromFormat('H:i:s', $normalizedStart);
            if ($parsedStart === false || $parsedStart->format('H:i:s') !== $normalizedStart) {
                $this->pdo->rollBack();

                return ['ok' => false, 'id' => null, 'error' => 'Nieprawidłowa godzina rezerwacji.'];
            }

            // Cena i czas trwania zablokowane do końca transakcji (FOR UPDATE),
            // żeby final_price pochodził z odczytu, który właśnie zatwierdzamy.
            $statement = $this->pdo->prepare(
                'SELECT duration_minutes, price, is_active FROM services
                 WHERE id = :id FOR UPDATE'
            );
            $statement->execute(['id' => $serviceId]);
            $service = $statement->fetch();

            if ($service === false || (int) $service['is_active'] !== 1) {
                $this->pdo->rollBack();

                return ['ok' => false, 'id' => null, 'error' => 'Usługa jest niedostępna.'];
            }

            // Koniec rezerwacji liczy SERWER z czasu trwania usługi —
            // formularz nigdy nie dostarcza end_time.
            $endTime = (clone $parsedStart)
                ->modify('+' . (int) $service['duration_minutes'] . ' minutes')
                ->format('H:i:s');

            // Pracownik musi faktycznie wykonywać usługę i mieć aktywne
            // konto — sprawdzamy w bazie, a nie tylko w formularzu.
            $statement = $this->pdo->prepare(
                'SELECT COUNT(*)
                 FROM employee_services es
                 JOIN employees e ON e.id = es.employee_id
                 JOIN users u ON u.id = e.user_id
                 WHERE es.employee_id = :employee_id
                   AND es.service_id = :service_id
                   AND e.is_active = 1
                   AND u.is_active = 1'
            );
            $statement->execute([
                'employee_id' => $employeeId,
                'service_id'  => $serviceId,
            ]);

            if ((int) $statement->fetchColumn() === 0) {
                $this->pdo->rollBack();

                return ['ok' => false, 'id' => null, 'error' => 'Ten pracownik nie wykonuje wybranej usługi.'];
            }

            // Okno pracy pracownika w dniu tygodnia rezerwacji. Brak wiersza
            // oznacza, że pracownik wtedy nie pracuje — formularz nie może
            // być jedyną barierą.
            $statement = $this->pdo->prepare(
                'SELECT start_time, end_time
                 FROM employee_availability
                 WHERE employee_id = :employee_id AND day_of_week = :day_of_week
                 LIMIT 1'
            );
            $statement->execute([
                'employee_id' => $employeeId,
                'day_of_week' => (int) $parsedDate->format('N'),
            ]);
            $window = $statement->fetch();

            if ($window === false) {
                $this->pdo->rollBack();

                return ['ok' => false, 'id' => null, 'error' => 'Pracownik nie pracuje w wybranym dniu.'];
            }

            // Urlop/dzień wolny blokuje cały dzień, niezależnie od okna.
            $statement = $this->pdo->prepare(
                'SELECT COUNT(*) FROM employee_days_off
                 WHERE employee_id = :employee_id AND date = :date'
            );
            $statement->execute([
                'employee_id' => $employeeId,
                'date'        => $date,
            ]);

            if ((int) $statement->fetchColumn() > 0) {
                $this->pdo->rollBack();

                return ['ok' => false, 'id' => null, 'error' => 'Pracownik ma dzień wolny w wybranym dniu.'];
            }

            // Start i koniec muszą zmieścić się w oknie pracy. End <= start
            // oznacza przejście przez północ, czyli wyjście poza okno.
            $startMinutes = self::timeToMinutes($startTime);
            $endMinutes = self::timeToMinutes($endTime);

            if ($endMinutes <= $startMinutes
                || $startMinutes < self::timeToMinutes($window['start_time'])
                || $endMinutes > self::timeToMinutes($window['end_time'])) {
                $this->pdo->rollBack();

                return ['ok' => false, 'id' => null, 'error' => 'Termin nie mieści się w godzinach pracy pracownika.'];
            }

            // Blokada wierszy rezerwacji pracownika z tego dnia: dwa równoległe
            // zapisy nie przejdą obok kontroli konfliktów (wyścig na hasConflict).
            $statement = $this->pdo->prepare(
                'SELECT id FROM reservations
                 WHERE employee_id = :employee_id AND reservation_date = :date
                 FOR UPDATE'
            );
            $statement->execute([
                'employee_id' => $employeeId,
                'date'        => $date,
            ]);

            // Nakładanie się na istniejącą rezerwację — UNIQUE w bazie łapie
            // tylko identyczny start, nakładanie wykrywa wyłącznie ta reguła.
            if ($this->hasConflict($employeeId, $date, $startTime, $endTime)) {
                $this->pdo->rollBack();

                return ['ok' => false, 'id' => null, 'error' => 'Ten termin został właśnie zajęty. Wybierz inny.'];
            }

            // Trigger trg_history_after_insert zapisze utworzenie rezerwacji;
            // @app_user_id wskazuje autora wpisu w status_history.
            $this->setAppUserId($userId);

            // final_price zamrożony: zapisujemy cenę z chwili rezerwacji.
            $statement = $this->pdo->prepare(
                "INSERT INTO reservations
                    (user_id, employee_id, service_id, final_price, reservation_date,
                     start_time, end_time, status, comment)
                 VALUES (:user_id, :employee_id, :service_id, :final_price, :date,
                         :start_time, :end_time, 'oczekująca', :comment)"
            );
            $statement->execute([
                'user_id'     => $userId,
                'employee_id' => $employeeId,
                'service_id'  => $serviceId,
                'final_price' => $service['price'],
                'date'        => $date,
                'start_time'  => $startTime,
                'end_time'    => $endTime,
                'comment'    => $comment,
            ]);
            $reservationId = (int) $this->pdo->lastInsertId();

            $this->pdo->commit();

            return ['ok' => true, 'id' => $reservationId, 'error' => null];
        } catch (PDOException $exception) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }

            // SQLSTATE 45000 to nasz własny SIGNAL z triggera (nakładanie
            // terminu / przerwa). MESSAGE_TEXT jest bezpieczny dla klienta,
            // więc nie logujemy go jako błędu serwera.
            if ((string) $exception->getCode() === '45000') {
                $message = trim((string) ($exception->errorInfo[2] ?? ''));
                if ($message === '') {
                    $message = 'Ten termin jest niedostępny. Wybierz inny.';
                }

                return ['ok' => false, 'id' => null, 'error' => $message];
            }

            // Szczegóły tylko do logu — klientowi komunikat bez SQLSTATE.
            error_log('Reservation::create: ' . $exception->getMessage());

            // Duplikat uq_employee_slot (23000) albo deadlock InnoDB (SQLSTATE 40001,
            // driver 1213) oznacza, że równoległy zapis wyprzedził ten request.
            // Klient dostaje ten sam komunikat o zajętym terminie.
            $driverCode = (int) ($exception->errorInfo[1] ?? 0);
            if ($exception->getCode() === '23000'
                || $exception->getCode() === '40001'
                || $driverCode === 1213) {
                return ['ok' => false, 'id' => null, 'error' => 'Ten termin został właśnie zajęty. Wybierz inny.'];
            }

            return ['ok' => false, 'id' => null, 'error' => 'Nie udało się zapisać rezerwacji.'];
        } catch (Throwable $exception) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }

            error_log('Reservation::create: ' . $exception->getMessage());

            return ['ok' => false, 'id' => null, 'error' => 'Nie udało się zapisać rezerwacji.'];
        }
    }

    // Czy nowa rezerwacja nakłada się na istniejącą rezerwację pracownika
    // w danym dniu. UNIQUE w bazie łapie wyłącznie identyczny start_time —
    // nakładanie się (np. 10:00-11:00 wobec 10:30-11:30) musi wykryć
    // ta metoda, inaczej podwójna rezerwacja przejdzie przez bazę.
    // Stykające się końce (09:00-10:00 i 10:00-11:00) NIE są konfliktem.
    public function hasConflict(
        int $employeeId,
        string $date,
        string $start,
        string $end,
        ?int $excludeId = null
    ): bool {
        // Kolumny są typu TIME, więc ujednolicamy format na H:i:s.
        $start = self::normalizeTime($start);
        $end = self::normalizeTime($end);

        $sql = "SELECT COUNT(*) FROM reservations
                WHERE employee_id = :employee_id
                  AND reservation_date = :date
                  AND status != 'anulowana'
                  AND start_time < :new_end
                  AND end_time > :new_start";

        $params = [
            'employee_id' => $employeeId,
            'date'        => $date,
            'new_start'   => $start,
            'new_end'     => $end,
        ];

        // Przy edycji rezerwacja nie koliduje sama ze sobą.
        if ($excludeId !== null) {
            $sql .= ' AND id != :exclude_id';
            $params['exclude_id'] = $excludeId;
        }

        $statement = $this->pdo->prepare($sql);
        $statement->execute($params);

        return (int) $statement->fetchColumn() > 0;
    }

    // Zmienna sesji MySQL czytana przez triggery historii (trg_history_after_*).
    // Ustawiamy ją przed każdym INSERT/UPDATE rezerwacji, bo PDO trzyma jedno
    // połączenie przez cały request i wartość z poprzedniej operacji zostałaby.
    private function setAppUserId(?int $userId): void
    {
        $statement = $this->pdo->prepare('SET @app_user_id = ?');
        $statement->execute([$userId]);
    }

    // 'H:i' albo 'H:i:s' -> zawsze 'H:i:s'; niepoprawna godzina -> bez zmian
    // (zapytanie wtedy nic nie znajdzie, co jest bezpieczniejsze niż błąd).
    private static function normalizeTime(string $time): string
    {
        if (preg_match('/^\d{2}:\d{2}$/', $time) === 1) {
            return $time . ':00';
        }

        return $time;
    }

    // 'HH:MM[:SS]' -> minuty od północy (do porównań z oknem pracy).
    private static function timeToMinutes(string $time): int
    {
        $parts = explode(':', self::normalizeTime($time));

        return ((int) $parts[0]) * 60 + (int) ($parts[1] ?? 0);
    }

    // Definicja JOIN-ów i kolumn jest w widoku v_reservation_full. Alias `r`
    // pozwala zostawić buildWhere() i ORDER BY bez zmian.
    private function baseSelect(): string
    {
        return 'SELECT * FROM v_reservation_full r';
    }

    // Buduje WHERE i parametry. Każdy warunek ma własny placeholder.
    private function buildWhere(array $filters): array
    {
        $conditions = [];
        $params = [];

        if (isset($filters['date_from']) && is_string($filters['date_from'])) {
            $conditions[] = 'r.reservation_date >= :date_from';
            $params['date_from'] = $filters['date_from'];
        }

        if (isset($filters['date_to']) && is_string($filters['date_to'])) {
            $conditions[] = 'r.reservation_date <= :date_to';
            $params['date_to'] = $filters['date_to'];
        }

        if (isset($filters['status'])
            && is_string($filters['status'])
            && in_array($filters['status'], self::STATUSES, true)) {
            $conditions[] = 'r.status = :status';
            $params['status'] = $filters['status'];
        }

        if (isset($filters['employee_id']) && (int) $filters['employee_id'] > 0) {
            $conditions[] = 'r.employee_id = :employee_id';
            $params['employee_id'] = (int) $filters['employee_id'];
        }

        // Trzy osobne placeholdery — MySQL z natywnymi prepared statements
        // nie pozwala użyć tego samego nazwanego parametru kilka razy.
        // Widok nie eksponuje u.first_name/u.last_name/s.name, dlatego
        // korzystamy z gotowych kolumn client_name i service_name.
        if (isset($filters['q']) && is_string($filters['q']) && $filters['q'] !== '') {
            $conditions[] = '(r.client_name LIKE :q_first OR r.client_name LIKE :q_last OR r.service_name LIKE :q_service)';
            $like = '%' . $filters['q'] . '%';
            $params['q_first'] = $like;
            $params['q_last'] = $like;
            $params['q_service'] = $like;
        }

        return [
            $conditions === [] ? '' : ' WHERE ' . implode(' AND ', $conditions),
            $params,
        ];
    }

    // Rezerwacje jednego klienta (panel klienta). Widok dostaje gotowe
    // nazwy usługi i pracownika, żeby nie robić zapytań w pętli.
    public function forUser(int $userId): array
    {
        $statement = $this->pdo->prepare(
            "SELECT r.id, r.reservation_date, r.start_time, r.end_time, r.status,
                    r.final_price, r.comment,
                    s.name AS service_name, s.duration_minutes,
                    CONCAT(eu.first_name, ' ', eu.last_name) AS employee_name
             FROM reservations r
             JOIN services s ON s.id = r.service_id
             JOIN employees e ON e.id = r.employee_id
             JOIN users eu ON eu.id = e.user_id
             WHERE r.user_id = :user_id
             ORDER BY r.reservation_date DESC, r.start_time DESC, r.id DESC"
        );
        $statement->execute(['user_id' => $userId]);

        return $statement->fetchAll();
    }

    // Jedna rezerwacja właściciela. Cudze ID ma wyglądać jak nieistniejące,
    // dlatego kontroler klienta używa wyłącznie tej metody.
    public function findForUser(int $id, int $userId): ?array
    {
        $statement = $this->pdo->prepare(
            "SELECT r.id, r.user_id, r.employee_id, r.service_id,
                    r.reservation_date, r.start_time, r.end_time, r.status,
                    r.final_price, r.comment,
                    s.name AS service_name, s.duration_minutes,
                    CONCAT(eu.first_name, ' ', eu.last_name) AS employee_name
             FROM reservations r
             JOIN services s ON s.id = r.service_id
             JOIN employees e ON e.id = r.employee_id
             JOIN users eu ON eu.id = e.user_id
             WHERE r.id = :id AND r.user_id = :user_id
             LIMIT 1"
        );
        $statement->execute([
            'id'      => $id,
            'user_id' => $userId,
        ]);
        $reservation = $statement->fetch();

        return $reservation ?: null;
    }

    // Czy wizyta już się rozpoczęła? Decyduje zegar bazy, nie PHP —
    // ten sam warunek stosuje cancel(). Używane przez UI klienta.
    public function isStarted(int $id): bool
    {
        $statement = $this->pdo->prepare(
            'SELECT ' . self::ALREADY_STARTED_SQL . '
             FROM reservations
             WHERE id = :id
             LIMIT 1'
        );
        $statement->execute(['id' => $id]);
        $started = $statement->fetchColumn();

        return $started !== false && (int) $started === 1;
    }

    // Anulowanie przez właściciela: zmiana statusu, nigdy DELETE.
    // Wiersz blokujemy FOR UPDATE, a historię dopisuje trigger w tej samej
    // transakcji (nie ma ręcznego INSERT-a, więc nie powstają duplikaty).
    public function cancel(int $id, int $userId): array
    {
        try {
            $this->pdo->beginTransaction();

            $statement = $this->pdo->prepare(
                'SELECT id, status, ' . self::ALREADY_STARTED_SQL . ' AS already_started
                 FROM reservations
                 WHERE id = :id AND user_id = :user_id
                 FOR UPDATE'
            );
            $statement->execute([
                'id'      => $id,
                'user_id' => $userId,
            ]);
            $reservation = $statement->fetch();

            if ($reservation === false) {
                $this->pdo->rollBack();

                return ['ok' => false, 'error' => 'Nie znaleziono rezerwacji.'];
            }

            $oldStatus = (string) $reservation['status'];

            if ($oldStatus === 'anulowana') {
                $this->pdo->rollBack();

                return ['ok' => false, 'error' => 'Ta rezerwacja jest już anulowana.'];
            }

            if ((int) $reservation['already_started'] === 1) {
                $this->pdo->rollBack();

                return ['ok' => false, 'error' => 'Nie można anulować wizyty, która już się rozpoczęła.'];
            }

            // Trigger trg_history_after_update zapisze zmianę statusu.
            $this->setAppUserId($userId);

            $statement = $this->pdo->prepare(
                "UPDATE reservations
                 SET status = 'anulowana'
                 WHERE id = :id AND user_id = :user_id"
            );
            $statement->execute([
                'id'      => $id,
                'user_id' => $userId,
            ]);

            $this->pdo->commit();

            return ['ok' => true, 'error' => null];
        } catch (Throwable $exception) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }

            error_log('Reservation::cancel: ' . $exception->getMessage());

            return ['ok' => false, 'error' => 'Nie udało się anulować rezerwacji.'];
        }
    }

    // Przełożenie wizyty przez właściciela. Całość w jednej transakcji:
    // blokada wiersza, sprawdzenie konfliktu z excludeId i UPDATE muszą
    // widzieć ten sam stan, inaczej dwa kliknięcia zapiszą nachodzące terminy.
    public function reschedule(int $id, int $userId, string $date, string $startTime): array
    {
        $parsedDate = DateTime::createFromFormat('Y-m-d', $date);
        if ($parsedDate === false || $parsedDate->format('Y-m-d') !== $date) {
            return ['ok' => false, 'error' => 'Nieprawidłowa data wizyty.'];
        }

        if ($date < date('Y-m-d')) {
            return ['ok' => false, 'error' => 'Data nie może być z przeszłości.'];
        }

        $normalizedStart = self::normalizeTime($startTime);
        $parsedStart = DateTime::createFromFormat('H:i:s', $normalizedStart);
        if ($parsedStart === false || $parsedStart->format('H:i:s') !== $normalizedStart) {
            return ['ok' => false, 'error' => 'Nieprawidłowa godzina wizyty.'];
        }

        try {
            $this->pdo->beginTransaction();

            $statement = $this->pdo->prepare(
                'SELECT id, status, employee_id, service_id
                 FROM reservations
                 WHERE id = :id AND user_id = :user_id
                 FOR UPDATE'
            );
            $statement->execute([
                'id'      => $id,
                'user_id' => $userId,
            ]);
            $reservation = $statement->fetch();

            if ($reservation === false) {
                $this->pdo->rollBack();

                return ['ok' => false, 'error' => 'Nie znaleziono rezerwacji.'];
            }

            $status = (string) $reservation['status'];
            if (in_array($status, ['anulowana', 'zrealizowana'], true)) {
                $this->pdo->rollBack();

                return ['ok' => false, 'error' => 'Tej wizyty nie można już zmienić.'];
            }

            if ($this->isStarted($id)) {
                $this->pdo->rollBack();

                return ['ok' => false, 'error' => 'Wizyta już się rozpoczęła.'];
            }

            // Czas trwania usługi blokujemy do końca transakcji — end_time
            // musi wynikać z danych, które właśnie zatwierdzamy.
            $statement = $this->pdo->prepare(
                'SELECT duration_minutes FROM services WHERE id = :id FOR UPDATE'
            );
            $statement->execute(['id' => (int) $reservation['service_id']]);
            $duration = $statement->fetchColumn();

            if ($duration === false) {
                $this->pdo->rollBack();

                return ['ok' => false, 'error' => 'Usługa jest niedostępna.'];
            }

            $endTime = (clone $parsedStart)
                ->modify('+' . (int) $duration . ' minutes')
                ->format('H:i:s');

            // Blokada wierszy pracownika w nowym dniu — tak samo jak create().
            $statement = $this->pdo->prepare(
                'SELECT id FROM reservations
                 WHERE employee_id = :employee_id AND reservation_date = :date
                 FOR UPDATE'
            );
            $statement->execute([
                'employee_id' => (int) $reservation['employee_id'],
                'date'        => $date,
            ]);

            // Własny wiersz nie jest konfliktem — excludeId jest kluczowe.
            if ($this->hasConflict(
                (int) $reservation['employee_id'],
                $date,
                $normalizedStart,
                $endTime,
                $id
            )) {
                $this->pdo->rollBack();

                return ['ok' => false, 'error' => 'Ten termin jest zajęty.'];
            }

            // Trigger after-update zapisze wpis tylko przy zmianie statusu —
            // przełożenie samo w sobie nie tworzy nowej pozycji historii.
            $this->setAppUserId($userId);

            $statement = $this->pdo->prepare(
                'UPDATE reservations
                 SET reservation_date = :date, start_time = :start_time, end_time = :end_time
                 WHERE id = :id AND user_id = :user_id'
            );
            $statement->execute([
                'date'       => $date,
                'start_time' => $normalizedStart,
                'end_time'   => $endTime,
                'id'         => $id,
                'user_id'    => $userId,
            ]);

            $this->pdo->commit();

            return ['ok' => true, 'id' => $id, 'error' => null];
        } catch (PDOException $exception) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }

            // SIGNAL z triggera (np. przerwa pracownika) ma bezpieczny tekst.
            if ((string) $exception->getCode() === '45000') {
                $message = trim((string) ($exception->errorInfo[2] ?? ''));
                if ($message === '') {
                    $message = 'Ten termin jest zajęty. Wybierz inny.';
                }

                return ['ok' => false, 'error' => $message];
            }

            error_log('Reservation::reschedule: ' . $exception->getMessage());

            $driverCode = (int) ($exception->errorInfo[1] ?? 0);
            if ($exception->getCode() === '23000'
                || $exception->getCode() === '40001'
                || $driverCode === 1213) {
                return ['ok' => false, 'error' => 'Ten termin jest zajęty. Wybierz inny.'];
            }

            return ['ok' => false, 'error' => 'Nie udało się zmienić terminu wizyty.'];
        } catch (Throwable $exception) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }

            error_log('Reservation::reschedule: ' . $exception->getMessage());

            return ['ok' => false, 'error' => 'Nie udało się zmienić terminu wizyty.'];
        }
    }

    // Rezerwacje przypisane pracownikowi (panel pracownika), od najbliższej.
    public function forEmployee(int $employeeId): array
    {
        $statement = $this->pdo->prepare(
            "SELECT r.id, r.reservation_date, r.start_time, r.end_time, r.status,
                    r.final_price, r.comment,
                    CONCAT(u.first_name, ' ', u.last_name) AS client_name,
                    u.phone AS client_phone,
                    s.name AS service_name, s.duration_minutes
             FROM reservations r
             JOIN users u ON u.id = r.user_id
             JOIN services s ON s.id = r.service_id
             WHERE r.employee_id = :employee_id
             ORDER BY r.reservation_date ASC, r.start_time ASC, r.id ASC"
        );
        $statement->execute(['employee_id' => $employeeId]);

        return $statement->fetchAll();
    }
}
