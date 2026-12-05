-- =========================================================================
-- Migracja 010 — widoki, wyzwalacze, funkcje i procedura (etap 5).
--
-- Po co:
--   * widoki zdejmują z PHP powtarzalne JOIN-y i są jednym źródłem definicji
--     kolumn dla list rezerwacji, oferty i statystyk,
--   * wyzwalacze chronią spójność historii statusów i nakładania terminów
--     także przy zapisach poza aplikacją (np. ręczny SQL),
--   * funkcje/procedura liczą popularność, wartość klienta i raport dzienny
--     po stronie bazy; nie duplikują algorytmu slotów z AvailabilityService.
--
-- Idempotentna: widoki przez CREATE OR REPLACE, a wyzwalacze/funkcje/procedura
-- przez DROP IF EXISTS + CREATE (MySQL nie ma CREATE OR REPLACE TRIGGER).
--
-- Uruchomienie:
--   docker compose exec -T app php tools/migrate.php
-- =========================================================================

SET NAMES utf8mb4;

-- =========================================================================
-- A. WIDOKI
-- =========================================================================

-- Pełne dane rezerwacji — dokładnie te kolumny, których używa
-- Reservation::baseSelect(). Dzięki temu filtry i sortowanie zostają w PHP,
-- a definicja JOIN-ów istnieje tylko tutaj.
CREATE OR REPLACE VIEW `v_reservation_full` AS
SELECT
  r.`id`,
  r.`user_id`,
  r.`employee_id`,
  r.`service_id`,
  r.`final_price`,
  r.`reservation_date`,
  r.`start_time`,
  r.`end_time`,
  r.`status`,
  r.`comment`,
  r.`created_at`,
  CONCAT(u.`first_name`, ' ', u.`last_name`) AS `client_name`,
  u.`email` AS `client_email`,
  u.`phone` AS `client_phone`,
  CONCAT(eu.`first_name`, ' ', eu.`last_name`) AS `employee_name`,
  s.`name` AS `service_name`,
  s.`duration_minutes` AS `service_duration`
FROM `reservations` r
JOIN `users` u ON u.`id` = r.`user_id`
JOIN `employees` e ON e.`id` = r.`employee_id`
JOIN `users` eu ON eu.`id` = e.`user_id`
JOIN `services` s ON s.`id` = r.`service_id`;

-- Oferta z licznikami: aktywni pracownicy wykonujący usługę oraz liczba
-- nieanulowanych rezerwacji. Filtr kategorii i is_active robi PHP.
CREATE OR REPLACE VIEW `v_service_offer` AS
SELECT
  s.`id`,
  s.`name`,
  s.`description`,
  s.`price`,
  s.`duration_minutes`,
  s.`is_active`,
  s.`category_id`,
  c.`name` AS `category_name`,
  (
    SELECT COUNT(DISTINCT e.`id`)
    FROM `employee_services` es
    JOIN `employees` e ON e.`id` = es.`employee_id`
    JOIN `users` u ON u.`id` = e.`user_id`
    WHERE es.`service_id` = s.`id`
      AND e.`is_active` = 1
      AND u.`is_active` = 1
  ) AS `employees_count`,
  (
    SELECT COUNT(*)
    FROM `reservations` r
    WHERE r.`service_id` = s.`id`
      AND r.`status` <> 'anulowana'
  ) AS `reservations_total`
FROM `services` s
JOIN `service_categories` c ON c.`id` = s.`category_id`;

-- Obłożenie pracownika: liczba usług, rezerwacji, zrealizowanych wizyt
-- i zajętych minut (bez anulowanych).
CREATE OR REPLACE VIEW `v_employee_workload` AS
SELECT
  e.`id` AS `employee_id`,
  CONCAT(u.`first_name`, ' ', u.`last_name`) AS `employee_name`,
  e.`is_active`,
  (
    SELECT COUNT(*)
    FROM `employee_services` es
    WHERE es.`employee_id` = e.`id`
  ) AS `services_count`,
  (
    SELECT COUNT(*)
    FROM `reservations` r
    WHERE r.`employee_id` = e.`id`
  ) AS `reservations_total`,
  (
    SELECT COUNT(*)
    FROM `reservations` r
    WHERE r.`employee_id` = e.`id`
      AND r.`status` = 'zrealizowana'
  ) AS `reservations_completed`,
  (
    SELECT COALESCE(SUM(TIMESTAMPDIFF(MINUTE, r.`start_time`, r.`end_time`)), 0)
    FROM `reservations` r
    WHERE r.`employee_id` = e.`id`
      AND r.`status` <> 'anulowana'
  ) AS `minutes_booked`
FROM `employees` e
JOIN `users` u ON u.`id` = e.`user_id`;

-- Przychód w podziale na miesiąc utworzenia rezerwacji. Grupowanie po
-- created_at zachowuje dotychczasowe znaczenie Stats::monthlyStats().
CREATE OR REPLACE VIEW `v_monthly_revenue` AS
SELECT
  YEAR(r.`created_at`) AS `rok`,
  DATE_FORMAT(r.`created_at`, '%Y-%m') AS `miesiac`,
  COUNT(*) AS `reservations_count`,
  COALESCE(SUM(CASE WHEN r.`status` = 'zrealizowana' THEN r.`final_price` ELSE 0 END), 0) AS `revenue_completed`,
  COALESCE(SUM(CASE WHEN r.`status` IN ('oczekująca', 'potwierdzona') THEN r.`final_price` ELSE 0 END), 0) AS `revenue_pending`
FROM `reservations` r
GROUP BY YEAR(r.`created_at`), DATE_FORMAT(r.`created_at`, '%Y-%m');

-- Najbliższe wizyty: od dziś, bez anulowanych. Kolumny `date`, `start`
-- i `end` są w backtickach, bo to słowa zarezerwowane w kontekście procedur.
CREATE OR REPLACE VIEW `v_upcoming_visits` AS
SELECT
  r.`id` AS `reservation_id`,
  r.`reservation_date` AS `date`,
  r.`start_time` AS `start`,
  r.`end_time` AS `end`,
  CONCAT(u.`first_name`, ' ', u.`last_name`) AS `client_name`,
  CONCAT(eu.`first_name`, ' ', eu.`last_name`) AS `employee_name`,
  s.`name` AS `service_name`,
  r.`status`
FROM `reservations` r
JOIN `users` u ON u.`id` = r.`user_id`
JOIN `employees` e ON e.`id` = r.`employee_id`
JOIN `users` eu ON eu.`id` = e.`user_id`
JOIN `services` s ON s.`id` = r.`service_id`
WHERE r.`reservation_date` >= CURDATE()
  AND r.`status` <> 'anulowana';
