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

-- =========================================================================
-- B. WYZWALACZE
--
-- MySQL nie ma CREATE OR REPLACE TRIGGER, więc najpierw DROP IF EXISTS.
-- Bloki BEGIN...END są otoczone DELIMITER $$, żeby plik działał zarówno
-- przez tools/migrate.php, jak i przez klienta mysql (tools/migrate.sh).
-- =========================================================================

DROP TRIGGER IF EXISTS `trg_reservations_no_overlap_ins`;
DROP TRIGGER IF EXISTS `trg_reservations_no_overlap_upd`;
DROP TRIGGER IF EXISTS `trg_reservations_break_ins`;
DROP TRIGGER IF EXISTS `trg_history_after_insert`;
DROP TRIGGER IF EXISTS `trg_history_after_update`;
DROP TRIGGER IF EXISTS `trg_services_before_delete`;

DELIMITER $$

-- 1) Nakładanie terminów przy INSERT. SELECT z tej samej tabeli jest
-- dozwolony w BEFORE INSERT; UPDATE/INSERT na reservations spowodowałby 1442.
CREATE TRIGGER `trg_reservations_no_overlap_ins`
BEFORE INSERT ON `reservations`
FOR EACH ROW
BEGIN
  IF EXISTS (
    SELECT 1
    FROM `reservations` r
    WHERE r.`employee_id` = NEW.`employee_id`
      AND r.`reservation_date` = NEW.`reservation_date`
      AND r.`status` <> 'anulowana'
      AND NEW.`start_time` < r.`end_time`
      AND NEW.`end_time` > r.`start_time`
  ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Termin nachodzi na inną rezerwację pracownika.';
  END IF;
END$$

-- 2) To samo przy UPDATE; własny wiersz nie jest konfliktem.
CREATE TRIGGER `trg_reservations_no_overlap_upd`
BEFORE UPDATE ON `reservations`
FOR EACH ROW
BEGIN
  IF EXISTS (
    SELECT 1
    FROM `reservations` r
    WHERE r.`employee_id` = NEW.`employee_id`
      AND r.`reservation_date` = NEW.`reservation_date`
      AND r.`id` <> NEW.`id`
      AND r.`status` <> 'anulowana'
      AND NEW.`start_time` < r.`end_time`
      AND NEW.`end_time` > r.`start_time`
  ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Termin nachodzi na inną rezerwację pracownika.';
  END IF;
END$$

-- 3) Przerwa pracownika. WEEKDAY() zwraca 0 = poniedziałek, a baza używa
-- 1 = poniedziałek (PHP date('N')), dlatego dodajemy 1.
CREATE TRIGGER `trg_reservations_break_ins`
BEFORE INSERT ON `reservations`
FOR EACH ROW
BEGIN
  IF EXISTS (
    SELECT 1
    FROM `employee_breaks` b
    WHERE b.`employee_id` = NEW.`employee_id`
      AND b.`day_of_week` = WEEKDAY(NEW.`reservation_date`) + 1
      AND NEW.`start_time` < b.`end_time`
      AND NEW.`end_time` > b.`start_time`
  ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Termin nachodzi na przerwę pracownika.';
  END IF;
END$$

-- 4) Historia przy utworzeniu rezerwacji. Zmienna @app_user_id jest
-- ustawiana przez Reservation::setAppUserId(); poza aplikacją może być NULL.
CREATE TRIGGER `trg_history_after_insert`
AFTER INSERT ON `reservations`
FOR EACH ROW
BEGIN
  IF EXISTS (
    SELECT 1
    FROM information_schema.`TABLES`
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'status_history'
  ) THEN
    INSERT INTO `status_history`
      (`reservation_id`, `old_status`, `new_status`, `changed_by`, `changed_at`)
    VALUES
      (NEW.`id`, NULL, NEW.`status`, @app_user_id, NOW());
  END IF;
END$$

-- 5) Historia tylko przy faktycznej zmianie statusu.
CREATE TRIGGER `trg_history_after_update`
AFTER UPDATE ON `reservations`
FOR EACH ROW
BEGIN
  IF OLD.`status` <> NEW.`status` THEN
    IF EXISTS (
      SELECT 1
      FROM information_schema.`TABLES`
      WHERE TABLE_SCHEMA = DATABASE()
        AND TABLE_NAME = 'status_history'
    ) THEN
      INSERT INTO `status_history`
        (`reservation_id`, `old_status`, `new_status`, `changed_by`, `changed_at`)
      VALUES
        (NEW.`id`, OLD.`status`, NEW.`status`, @app_user_id, NOW());
    END IF;
  END IF;
END$$

-- 6) Usługa z rezerwacjami nie może zniknąć. Kontrola w PHP zostaje,
-- ale trigger jest siatką bezpieczeństwa dla zapisów poza aplikacją.
CREATE TRIGGER `trg_services_before_delete`
BEFORE DELETE ON `services`
FOR EACH ROW
BEGIN
  IF EXISTS (
    SELECT 1
    FROM `reservations` r
    WHERE r.`service_id` = OLD.`id`
  ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Nie można usunąć usługi, która ma rezerwacje.';
  END IF;
END$$

DELIMITER ;

-- =========================================================================
-- C. FUNKCJE I PROCEDURA
--
-- Wszystkie funkcje są DETERMINISTIC READS SQL DATA, żeby nie wymagały
-- SUPER przy włączonym binlogu (log_bin_trust_function_creators = 1).
-- =========================================================================

DROP FUNCTION IF EXISTS `fn_employee_free_minutes`;
DROP FUNCTION IF EXISTS `fn_service_popularity`;
DROP FUNCTION IF EXISTS `fn_client_lifetime_value`;
DROP FUNCTION IF EXISTS `fn_category_active_services`;
DROP PROCEDURE IF EXISTS `sp_reservation_report`;

DELIMITER $$

-- Wolne minuty pracownika w danym dniu: okno pracy minus rezerwacje
-- (bez anulowanych) minus przerwy. Jedno zapytanie z podzapytaniami,
-- bez pętli po slotach — sam algorytm slotów zostaje w AvailabilityService.
CREATE FUNCTION `fn_employee_free_minutes`(p_employee_id INT, p_date DATE)
RETURNS INT
DETERMINISTIC
READS SQL DATA
COMMENT 'Wolne minuty pracownika w dniu: okno pracy - rezerwacje - przerwy'
RETURN COALESCE((
  SELECT GREATEST(
    0,
    TIMESTAMPDIFF(MINUTE, a.`start_time`, a.`end_time`)
    - COALESCE((
        SELECT SUM(TIMESTAMPDIFF(MINUTE, r.`start_time`, r.`end_time`))
        FROM `reservations` r
        WHERE r.`employee_id` = p_employee_id
          AND r.`reservation_date` = p_date
          AND r.`status` <> 'anulowana'
      ), 0)
    - COALESCE((
        SELECT SUM(TIMESTAMPDIFF(MINUTE, b.`start_time`, b.`end_time`))
        FROM `employee_breaks` b
        WHERE b.`employee_id` = p_employee_id
          AND b.`day_of_week` = WEEKDAY(p_date) + 1
      ), 0)
  )
  FROM `employee_availability` a
  WHERE a.`employee_id` = p_employee_id
    AND a.`day_of_week` = WEEKDAY(p_date) + 1
  LIMIT 1
), 0)$$

-- Popularność usługi: liczba nieanulowanych rezerwacji.
CREATE FUNCTION `fn_service_popularity`(p_service_id INT)
RETURNS INT
DETERMINISTIC
READS SQL DATA
COMMENT 'Liczba nieanulowanych rezerwacji usługi'
RETURN (
  SELECT COUNT(*)
  FROM `reservations` r
  WHERE r.`service_id` = p_service_id
    AND r.`status` <> 'anulowana'
)$$

-- Łączna wartość zrealizowanych wizyt klienta.
CREATE FUNCTION `fn_client_lifetime_value`(p_user_id INT)
RETURNS DECIMAL(10,2)
DETERMINISTIC
READS SQL DATA
COMMENT 'Suma final_price zrealizowanych rezerwacji klienta'
RETURN COALESCE((
  SELECT SUM(r.`final_price`)
  FROM `reservations` r
  WHERE r.`user_id` = p_user_id
    AND r.`status` = 'zrealizowana'
), 0.00)$$

-- Liczba aktywnych usług w kategorii.
CREATE FUNCTION `fn_category_active_services`(p_category_id INT)
RETURNS INT
DETERMINISTIC
READS SQL DATA
COMMENT 'Liczba aktywnych usług w kategorii'
RETURN (
  SELECT COUNT(*)
  FROM `services` s
  WHERE s.`category_id` = p_category_id
    AND s.`is_active` = 1
)$$

-- Raport dzienny dla panelu administratora: rezerwacje, zrealizowane
-- i przychód w zakresie dat. Wywołanie: CALL sp_reservation_report(?, ?).
CREATE PROCEDURE `sp_reservation_report`(IN p_from DATE, IN p_to DATE)
COMMENT 'Dzienny raport rezerwacji i przychodu w zakresie dat'
BEGIN
  SELECT
    r.`reservation_date` AS `data`,
    COUNT(*) AS `reservations_count`,
    SUM(CASE WHEN r.`status` = 'zrealizowana' THEN 1 ELSE 0 END) AS `completed_count`,
    COALESCE(SUM(CASE WHEN r.`status` = 'zrealizowana' THEN r.`final_price` ELSE 0 END), 0) AS `revenue`
  FROM `reservations` r
  WHERE r.`reservation_date` BETWEEN p_from AND p_to
  GROUP BY r.`reservation_date`
  ORDER BY r.`reservation_date`;
END$$

DELIMITER ;
