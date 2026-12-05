<?php
// Oferta publiczna: kategorie i usługi dostępne bez logowania.
class OfferController
{
    private $config;

    public function __construct(array $config)
    {
        $this->config = $config;
    }

    // Lista kategorii i usług z opcjonalnym filtrem jednej kategorii.
    // Strona publiczna — celowo bez requireLogin(), gość też ma tu dostęp.
    public function index(): void
    {
        $pdo = Database::connect($this->config['db']);
        $categories = new ServiceCategory($pdo);
        $services = new Service($pdo);

        // Filtr kategorii musi być liczbą; cokolwiek innego ("abc",
        // tablica) traktujemy jak brak filtra i pokazujemy wszystko.
        $categoryId = filter_input(INPUT_GET, 'category', FILTER_VALIDATE_INT);
        if ($categoryId === false || $categoryId < 1) {
            $categoryId = null;
        }

        // Filtr dostępności jest celowo po stronie serwera (GET), tak jak
        // filtr kategorii. Nieznana wartość = brak filtra (pokazujemy wszystko).
        $available = filter_input(INPUT_GET, 'available');
        $available = is_string($available) ? $available : '';
        if (!in_array($available, ['', 'today', '7', '30'], true)) {
            $available = '';
        }

        $pageTitle = 'Oferta usług';
        $categoryList = $categories->allWithActiveServices();
        $serviceList = $services->allActive($categoryId);

        if ($available !== '' && $serviceList !== []) {
            $serviceList = $this->filterByAvailability($pdo, $serviceList, $available);
        }

        require BASE_PATH . '/app/views/layout/header.php';
        require BASE_PATH . '/app/views/offer/index.php';
        require BASE_PATH . '/app/views/layout/footer.php';
    }

    // Zostawia tylko usługi, dla których istnieje choć jeden wolny slot
    // w wybranym oknie. Dla każdej pary pracownik+usługa sprawdzamy tylko
    // dni z oknem pracy i przerywamy na pierwszym wolnym terminie.
    //
    // Wydajność (świadomy kompromis, skala demo): 2 zapytania na mapę par
    // i okien + maks. 7 wywołań slotsFor() na parę. Jedno slotsFor() to
    // ~5 zapytań, więc przy ~12 usługach i ~10 parach najgorszy przypadek
    // (30 dni) to około 350 zapytań na render. Przy tej skali akceptowalne;
    // optymalizacja to jedno zbiorcze zapytanie o zajętość dni.
    private function filterByAvailability(PDO $pdo, array $services, string $range): array
    {
        $days = $range === 'today' ? 1 : ($range === '7' ? 7 : 30);

        $serviceIds = [];
        foreach ($services as $service) {
            $serviceIds[] = (int) $service['id'];
        }
        if ($serviceIds === []) {
            return [];
        }

        // Pary pracownik+usługa jednym zapytaniem, zamiast forService() w pętli.
        $placeholders = implode(',', array_fill(0, count($serviceIds), '?'));
        $statement = $pdo->prepare(
            "SELECT es.service_id, es.employee_id
             FROM employee_services es
             JOIN employees e ON e.id = es.employee_id
             JOIN users u ON u.id = e.user_id
             WHERE es.service_id IN ($placeholders)
               AND e.is_active = 1
               AND u.is_active = 1"
        );
        $statement->execute($serviceIds);

        $pairs = [];
        $employeeIds = [];
        foreach ($statement->fetchAll() as $row) {
            $serviceId = (int) $row['service_id'];
            $employeeId = (int) $row['employee_id'];
            $pairs[$serviceId][] = $employeeId;
            $employeeIds[$employeeId] = true;
        }

        // Dni tygodnia, w których pracownik ma okno. Dzięki temu nie wołamy
        // slotsFor() dla dni bez okna (tylko one mogłyby zwrócić puste).
        $windows = [];
        if ($employeeIds !== []) {
            $employeeList = array_keys($employeeIds);
            $placeholders = implode(',', array_fill(0, count($employeeList), '?'));
            $statement = $pdo->prepare(
                "SELECT employee_id, day_of_week
                 FROM employee_availability
                 WHERE employee_id IN ($placeholders)"
            );
            $statement->execute($employeeList);

            foreach ($statement->fetchAll() as $row) {
                $windows[(int) $row['employee_id']][(int) $row['day_of_week']] = true;
            }
        }

        $availability = new AvailabilityService($pdo);
        $result = [];
        $today = date('Y-m-d');

        foreach ($services as $service) {
            $serviceId = (int) $service['id'];
            $isAvailable = false;

            foreach ($pairs[$serviceId] ?? [] as $employeeId) {
                $checks = 0;

                for ($offset = 0; $offset < $days; $offset++) {
                    $date = date('Y-m-d', strtotime('+' . $offset . ' day', strtotime($today)));
                    $dayOfWeek = (int) date('N', strtotime($date));

                    if (!isset($windows[$employeeId][$dayOfWeek])) {
                        continue;
                    }

                    if ($checks >= 7) {
                        break;
                    }

                    $checks++;
                    if ($availability->slotsFor($employeeId, $serviceId, $date) !== []) {
                        $isAvailable = true;
                        break 2;
                    }
                }
            }

            if ($isAvailable) {
                $result[] = $service;
            }
        }

        return $result;
    }

    // Szczegóły jednej aktywnej usługi; nieaktywna lub nieistniejąca to 404.
    public function show(int $id): void
    {
        $pdo = Database::connect($this->config['db']);
        $service = (new Service($pdo))->findActive($id);

        if ($service === null) {
            http_response_code(404);
            $pageTitle = 'Nie znaleziono usługi';
            require BASE_PATH . '/app/views/layout/header.php';
            require BASE_PATH . '/app/views/errors/404.php';
            require BASE_PATH . '/app/views/layout/footer.php';
            return;
        }

        // Wykonawcy usługi pokazywani pod przyciskiem rezerwacji —
        // klient widzi od razu, kto może wykonać pracę.
        $employeeList = (new Employee($pdo))->forService((int) $service['id']);

        $pageTitle = $service['name'];
        require BASE_PATH . '/app/views/layout/header.php';
        require BASE_PATH . '/app/views/offer/show.php';
        require BASE_PATH . '/app/views/layout/footer.php';
    }
}
