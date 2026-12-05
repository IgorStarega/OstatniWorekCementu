-- phpMyAdmin SQL Dump
-- version 5.2.3
-- https://www.phpmyadmin.net/
--
-- Host: db:3306
-- Generation Time: Wrz 23, 2026 at 06:36 PM
-- Wersja serwera: 8.0.46
-- Wersja PHP: 8.3.26

-- Plik odtwarza bazę od zera: tworzy bazę `budowlanka_rezerwacje`
-- i całą strukturę (14 tabel, klucze, indeksy). Bez danych testowych.
CREATE DATABASE IF NOT EXISTS `budowlanka_rezerwacje`
  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE `budowlanka_rezerwacje`;

SET SQL_MODE = "NO_AUTO_VALUE_ON_ZERO";
START TRANSACTION;


/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!40101 SET NAMES utf8mb4 */;

--
-- Baza danych: `budowlanka_rezerwacje`
--

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `employees`
--

CREATE TABLE `employees` (
  `id` int NOT NULL,
  `user_id` int NOT NULL,
  `description` text COLLATE utf8mb4_unicode_ci,
  `is_active` tinyint(1) NOT NULL DEFAULT '1'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `employee_availability`
--

CREATE TABLE `employee_availability` (
  `id` int NOT NULL,
  `employee_id` int NOT NULL,
  `day_of_week` tinyint NOT NULL,
  `start_time` time NOT NULL,
  `end_time` time NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `employee_breaks`
--

CREATE TABLE `employee_breaks` (
  `id` int NOT NULL,
  `employee_id` int NOT NULL,
  `day_of_week` tinyint NOT NULL,
  `start_time` time NOT NULL,
  `end_time` time NOT NULL,
  `label` varchar(50) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  CONSTRAINT `chk_break_time` CHECK (`start_time` < `end_time`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `employee_days_off`
--

CREATE TABLE `employee_days_off` (
  `id` int NOT NULL,
  `employee_id` int NOT NULL,
  `date` date NOT NULL,
  `reason` varchar(150) COLLATE utf8mb4_unicode_ci DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `employee_services`
--

CREATE TABLE `employee_services` (
  `employee_id` int NOT NULL,
  `service_id` int NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `reservations`
--

CREATE TABLE `reservations` (
  `id` int NOT NULL,
  `user_id` int NOT NULL,
  `employee_id` int NOT NULL,
  `service_id` int NOT NULL,
  `final_price` decimal(10,2) NOT NULL,
  `reservation_date` date NOT NULL,
  `start_time` time NOT NULL,
  `end_time` time NOT NULL,
  `status` enum('oczekująca','potwierdzona','zrealizowana','anulowana') COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'oczekująca',
  `comment` text COLLATE utf8mb4_unicode_ci,
  `created_at` datetime DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `status_history`
--

CREATE TABLE `status_history` (
  `id` int NOT NULL,
  `reservation_id` int NOT NULL,
  `old_status` enum('oczekująca','potwierdzona','zrealizowana','anulowana') COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `new_status` enum('oczekująca','potwierdzona','zrealizowana','anulowana') COLLATE utf8mb4_unicode_ci NOT NULL,
  `changed_by` int DEFAULT NULL,
  `changed_at` datetime DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `admin_log`
--

CREATE TABLE `admin_log` (
  `id` int NOT NULL,
  `user_id` int DEFAULT NULL,
  `action` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL,
  `entity` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL,
  `entity_id` int DEFAULT NULL,
  `details` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `created_at` datetime DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `services`
--

CREATE TABLE `services` (
  `id` int NOT NULL,
  `category_id` int NOT NULL,
  `name` varchar(150) COLLATE utf8mb4_unicode_ci NOT NULL,
  `description` text COLLATE utf8mb4_unicode_ci,
  `duration_minutes` int NOT NULL,
  `price` decimal(10,2) NOT NULL,
  `is_active` tinyint(1) NOT NULL DEFAULT '1',
  `created_at` datetime DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `service_categories`
--

CREATE TABLE `service_categories` (
  `id` int NOT NULL,
  `name` varchar(100) COLLATE utf8mb4_unicode_ci NOT NULL,
  `description` text COLLATE utf8mb4_unicode_ci
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `users`
--

CREATE TABLE `users` (
  `id` int NOT NULL,
  `first_name` varchar(50) COLLATE utf8mb4_unicode_ci NOT NULL,
  `last_name` varchar(50) COLLATE utf8mb4_unicode_ci NOT NULL,
  `email` varchar(100) COLLATE utf8mb4_unicode_ci NOT NULL,
  `password` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL,
  `phone` varchar(20) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  `role` enum('klient','pracownik','admin') COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'klient',
  `is_active` tinyint(1) NOT NULL DEFAULT '1',
  `failed_attempts` int NOT NULL DEFAULT '0',
  `locked_until` datetime DEFAULT NULL,
  `email_verified_at` datetime DEFAULT NULL,
  `created_at` datetime DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `password_resets`
--
-- Jednorazowe tokeny resetu hasła; w bazie trzymamy tylko ich hash SHA-256.
--

CREATE TABLE `password_resets` (
  `id` int NOT NULL,
  `email` varchar(100) COLLATE utf8mb4_unicode_ci NOT NULL,
  `token_hash` char(64) COLLATE utf8mb4_unicode_ci NOT NULL,
  `expires_at` datetime NOT NULL,
  `created_at` datetime DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `email_verifications`
--
-- Jednorazowe tokeny potwierdzenia adresu e-mail; w bazie trzymamy tylko
-- ich hash SHA-256 (wzorzec jak w password_resets).
--

CREATE TABLE `email_verifications` (
  `id` int NOT NULL,
  `user_id` int NOT NULL,
  `token_hash` char(64) COLLATE utf8mb4_unicode_ci NOT NULL,
  `expires_at` datetime NOT NULL,
  `created_at` datetime DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- --------------------------------------------------------

--
-- Struktura tabeli dla tabeli `email_sends`
--
-- Dziennik wysyłek służący do limitów (cooldown 60 s, maks. 3/h) dla
-- resetu hasła i ponownej weryfikacji e-maila.
--

CREATE TABLE `email_sends` (
  `id` int NOT NULL,
  `email` varchar(100) COLLATE utf8mb4_unicode_ci NOT NULL,
  `purpose` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL,
  `created_at` datetime DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Indeksy dla zrzutów tabel
--

--
-- Indeksy dla tabeli `employees`
--
ALTER TABLE `employees`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `user_id` (`user_id`);

--
-- Indeksy dla tabeli `employee_availability`
--
ALTER TABLE `employee_availability`
  ADD PRIMARY KEY (`id`),
  ADD KEY `employee_id` (`employee_id`),
  ADD UNIQUE KEY `uq_employee_day` (`employee_id`,`day_of_week`);

--
-- Indeksy dla tabeli `employee_breaks`
--
ALTER TABLE `employee_breaks`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_break_employee_day` (`employee_id`,`day_of_week`);

--
-- Indeksy dla tabeli `employee_days_off`
--
ALTER TABLE `employee_days_off`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uq_employee_date` (`employee_id`,`date`),
  ADD KEY `date` (`date`);

--
-- Indeksy dla tabeli `employee_services`
--
ALTER TABLE `employee_services`
  ADD PRIMARY KEY (`employee_id`,`service_id`),
  ADD KEY `service_id` (`service_id`);

--
-- Indeksy dla tabeli `reservations`
--
ALTER TABLE `reservations`
  ADD PRIMARY KEY (`id`),
  ADD KEY `user_id` (`user_id`),
  ADD KEY `employee_id` (`employee_id`),
  ADD KEY `service_id` (`service_id`),
  ADD KEY `reservation_date` (`reservation_date`),
  ADD KEY `status` (`status`),
  ADD KEY `idx_reservations_user_date` (`user_id`,`reservation_date`),
  ADD UNIQUE KEY `uq_employee_slot` (`employee_id`,`reservation_date`,`start_time`);

--
-- Indeksy dla tabeli `status_history`
--
ALTER TABLE `status_history`
  ADD PRIMARY KEY (`id`),
  ADD KEY `reservation_id` (`reservation_id`),
  ADD KEY `changed_by` (`changed_by`),
  ADD KEY `changed_at` (`changed_at`);

--
-- Indeksy dla tabeli `admin_log`
--
ALTER TABLE `admin_log`
  ADD PRIMARY KEY (`id`),
  ADD KEY `user_id` (`user_id`),
  ADD KEY `created_at` (`created_at`),
  ADD KEY `entity` (`entity`,`entity_id`);

--
-- Indeksy dla tabeli `services`
--
ALTER TABLE `services`
  ADD PRIMARY KEY (`id`),
  ADD KEY `category_id` (`category_id`),
  ADD KEY `idx_services_category_active` (`category_id`,`is_active`);

--
-- Indeksy dla tabeli `service_categories`
--
ALTER TABLE `service_categories`
  ADD PRIMARY KEY (`id`);

--
-- Indeksy dla tabeli `users`
--
ALTER TABLE `users`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `email` (`email`);

--
-- Indeksy dla tabeli `password_resets`
--
ALTER TABLE `password_resets`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `token_hash` (`token_hash`),
  ADD KEY `email` (`email`);

--
-- Indeksy dla tabeli `email_verifications`
--
ALTER TABLE `email_verifications`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `token_hash` (`token_hash`),
  ADD KEY `user_id` (`user_id`);

--
-- Indeksy dla tabeli `email_sends`
--
ALTER TABLE `email_sends`
  ADD PRIMARY KEY (`id`),
  ADD KEY `email_purpose_created` (`email`,`purpose`,`created_at`);

--
-- AUTO_INCREMENT dla zrzuconych tabel
--

--
-- AUTO_INCREMENT dla tabeli `employees`
--
ALTER TABLE `employees`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `employee_availability`
--
ALTER TABLE `employee_availability`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `employee_breaks`
--
ALTER TABLE `employee_breaks`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `employee_days_off`
--
ALTER TABLE `employee_days_off`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `reservations`
--
ALTER TABLE `reservations`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `status_history`
--
ALTER TABLE `status_history`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `admin_log`
--
ALTER TABLE `admin_log`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `services`
--
ALTER TABLE `services`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `service_categories`
--
ALTER TABLE `service_categories`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `users`
--
ALTER TABLE `users`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `password_resets`
--
ALTER TABLE `password_resets`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `email_verifications`
--
ALTER TABLE `email_verifications`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT dla tabeli `email_sends`
--
ALTER TABLE `email_sends`
  MODIFY `id` int NOT NULL AUTO_INCREMENT;

--
-- Ograniczenia dla zrzutów tabel
--

--
-- Ograniczenia dla tabeli `employees`
--
ALTER TABLE `employees`
  ADD CONSTRAINT `employees_ibfk_1` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Ograniczenia dla tabeli `employee_availability`
--
ALTER TABLE `employee_availability`
  ADD CONSTRAINT `employee_availability_ibfk_1` FOREIGN KEY (`employee_id`) REFERENCES `employees` (`id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Ograniczenia dla tabeli `employee_breaks`
--
ALTER TABLE `employee_breaks`
  ADD CONSTRAINT `fk_break_employee` FOREIGN KEY (`employee_id`) REFERENCES `employees` (`id`) ON DELETE CASCADE;

--
-- Ograniczenia dla tabeli `employee_days_off`
--
ALTER TABLE `employee_days_off`
  ADD CONSTRAINT `employee_days_off_ibfk_1` FOREIGN KEY (`employee_id`) REFERENCES `employees` (`id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Ograniczenia dla tabeli `employee_services`
--
ALTER TABLE `employee_services`
  ADD CONSTRAINT `employee_services_ibfk_1` FOREIGN KEY (`employee_id`) REFERENCES `employees` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  ADD CONSTRAINT `employee_services_ibfk_2` FOREIGN KEY (`service_id`) REFERENCES `services` (`id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Ograniczenia dla tabeli `reservations`
--
ALTER TABLE `reservations`
  ADD CONSTRAINT `reservations_ibfk_1` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `reservations_ibfk_2` FOREIGN KEY (`employee_id`) REFERENCES `employees` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE,
  ADD CONSTRAINT `reservations_ibfk_3` FOREIGN KEY (`service_id`) REFERENCES `services` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE;

--
-- Ograniczenia dla tabeli `status_history`
--
ALTER TABLE `status_history`
  ADD CONSTRAINT `status_history_ibfk_1` FOREIGN KEY (`reservation_id`) REFERENCES `reservations` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  ADD CONSTRAINT `status_history_ibfk_2` FOREIGN KEY (`changed_by`) REFERENCES `users` (`id`) ON DELETE SET NULL ON UPDATE CASCADE;

--
-- Ograniczenia dla tabeli `admin_log`
--
ALTER TABLE `admin_log`
  ADD CONSTRAINT `admin_log_ibfk_1` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE SET NULL ON UPDATE CASCADE;

--
-- Ograniczenia dla tabeli `services`
--
ALTER TABLE `services`
  ADD CONSTRAINT `services_ibfk_1` FOREIGN KEY (`category_id`) REFERENCES `service_categories` (`id`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Ograniczenia dla tabeli `email_verifications`
--
ALTER TABLE `email_verifications`
  ADD CONSTRAINT `email_verifications_ibfk_1` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE ON UPDATE CASCADE;
COMMIT;

/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;


-- =========================================
-- WIDOKI, WYZWALACZE, FUNKCJE I PROCEDURA (migracja 010)
-- =========================================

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
