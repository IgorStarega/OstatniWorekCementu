-- =========================================
-- OSTATNI WOREK CEMENTU — kompletny plik bazy
-- Powstaje ze złożenia (w tej kolejności):
--   1. database-bez-rekordow.sql (struktura)
--   2. database-tylko-rekordy.sql (dane testowe)
-- Przy edycji DDL albo danych regenerować ten plik.
-- =========================================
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
-- DANE TESTOWE
-- OSTATNI WOREK CEMENTU
-- =========================================

-- Plik jest zwykle doklejany po strukturze, która na końcu przywraca
-- character_set_client z połączenia (zwykle latin1). Bez tej linii polskie
-- znaki zapisałyby się podwójnie zakodowane.
SET NAMES utf8mb4;

-- KATEGORIE USŁUG

INSERT INTO service_categories (name, description) VALUES
('Prace murarskie',
 'Murowanie ścian oraz wykonywanie prac konstrukcyjnych.'),

('Prace wykończeniowe',
 'Prace związane z wykończeniem wnętrz budynków.'),

('Malowanie',
 'Malowanie ścian i sufitów.'),

('Elewacje i ocieplenia',
 'Ocieplanie budynków oraz wykonywanie elewacji.'),

('Prace remontowe',
 'Kompleksowe prace remontowe w budynkach i mieszkaniach.'),

('Montaż',
 'Montaż okien, drzwi oraz innych elementów budowlanych.');


-- =========================================
-- USŁUGI BUDOWLANE
-- =========================================

INSERT INTO services
(category_id, name, description, duration_minutes, price, is_active)
VALUES

(1,
 'Murowanie ścian',
 'Murowanie ścian z cegły, pustaków lub bloczków.',
 480,
 1200.00,
 1),

(1,
 'Tynkowanie',
 'Tynkowanie ścian wewnętrznych i zewnętrznych.',
 360,
 900.00,
 1),

(2,
 'Układanie płytek',
 'Układanie płytek ceramicznych i gresowych.',
 240,
 650.00,
 1),

(2,
 'Układanie paneli',
 'Montaż paneli podłogowych.',
 240,
 500.00,
 1),

(3,
 'Malowanie ścian',
 'Malowanie ścian wewnętrznych.',
 240,
 450.00,
 1),

(3,
 'Malowanie sufitów',
 'Malowanie sufitów farbami przeznaczonymi do wnętrz.',
 180,
 350.00,
 1),

(4,
 'Ocieplanie budynku',
 'Wykonanie ocieplenia budynku.',
 480,
 1800.00,
 1),

(4,
 'Wykonanie elewacji',
 'Kompleksowe wykonanie elewacji budynku.',
 480,
 2000.00,
 1),

(5,
 'Remont łazienki',
 'Kompleksowy remont łazienki.',
 480,
 2500.00,
 1),

(5,
 'Wykonanie posadzki',
 'Wykonanie i przygotowanie posadzki.',
 360,
 1000.00,
 1),

(6,
 'Montaż drzwi',
 'Montaż drzwi wewnętrznych i zewnętrznych.',
 180,
 400.00,
 1),

(6,
 'Montaż okien',
 'Montaż okien wraz z przygotowaniem otworu.',
 240,
 600.00,
 1);


-- =========================================
-- UŻYTKOWNICY
-- =========================================

INSERT INTO users
(first_name, last_name, email, password, phone, role, is_active, email_verified_at)
VALUES

('Jan',
 'Kowalski',
 'jan.kowalski@example.com',
 '$2y$10$heU/HBucatZT8FUGs7ZrJOi7WSTkBwX9hNc/M5Rz5hvx4gECoeiXW',
 '500600700',
 'pracownik',
 1,
 NOW()),

('Piotr',
 'Nowak',
 'piotr.nowak@example.com',
 '$2y$10$heU/HBucatZT8FUGs7ZrJOi7WSTkBwX9hNc/M5Rz5hvx4gECoeiXW',
 '501601701',
 'pracownik',
 1,
 NOW()),

('Adam',
 'Wiśniewski',
 'adam.wisniewski@example.com',
 '$2y$10$heU/HBucatZT8FUGs7ZrJOi7WSTkBwX9hNc/M5Rz5hvx4gECoeiXW',
 '502602702',
 'pracownik',
 1,
 NOW()),

('Marek',
 'Wójcik',
 'marek.wojcik@example.com',
 '$2y$10$heU/HBucatZT8FUGs7ZrJOi7WSTkBwX9hNc/M5Rz5hvx4gECoeiXW',
 '503603703',
 'pracownik',
 1,
 NOW()),

('Anna',
 'Kowalska',
 'anna.kowalska@example.com',
 '$2y$10$heU/HBucatZT8FUGs7ZrJOi7WSTkBwX9hNc/M5Rz5hvx4gECoeiXW',
 '504604704',
 'klient',
 1,
 NOW()),

('Tomasz',
 'Zieliński',
 'tomasz.zielinski@example.com',
 '$2y$10$heU/HBucatZT8FUGs7ZrJOi7WSTkBwX9hNc/M5Rz5hvx4gECoeiXW',
 '505605705',
 'klient',
 1,
 NOW()),

('Administrator',
 'Systemu',
 'admin@ostatniworekcementu.pl',
 '$2y$10$heU/HBucatZT8FUGs7ZrJOi7WSTkBwX9hNc/M5Rz5hvx4gECoeiXW',
 '506606706',
 'admin',
 1,
 NOW());


-- =========================================
-- PRACOWNICY
-- =========================================

INSERT INTO employees
(user_id, description, is_active)
VALUES

(1,
 'Murarz i tynkarz z doświadczeniem w pracach konstrukcyjnych.',
 1),

(2,
 'Specjalista od układania płytek i prac wykończeniowych.',
 1),

(3,
 'Malarz zajmujący się malowaniem ścian i sufitów.',
 1),

(4,
 'Specjalista od elewacji oraz ocieplania budynków.',
 1);


-- =========================================
-- PRZYPISANIE PRACOWNIKÓW DO USŁUG
-- RELACJA N:M
-- =========================================

-- Jan Kowalski
INSERT INTO employee_services (employee_id, service_id) VALUES
(1, 1),
(1, 2);

-- Piotr Nowak
INSERT INTO employee_services (employee_id, service_id) VALUES
(2, 3),
(2, 4),
(2, 9);

-- Adam Wiśniewski
INSERT INTO employee_services (employee_id, service_id) VALUES
(3, 5),
(3, 6);

-- Marek Wójcik
INSERT INTO employee_services (employee_id, service_id) VALUES
(4, 7),
(4, 8);


-- =========================================
-- DOSTĘPNOŚĆ PRACOWNIKÓW
-- day_of_week:
-- 1 = poniedziałek
-- 2 = wtorek
-- 3 = środa
-- 4 = czwartek
-- 5 = piątek
-- 6 = sobota
-- 7 = niedziela
-- =========================================

INSERT INTO employee_availability
(employee_id, day_of_week, start_time, end_time)
VALUES

-- Jan Kowalski
(1, 1, '08:00:00', '16:00:00'),
(1, 2, '08:00:00', '16:00:00'),
(1, 3, '08:00:00', '16:00:00'),
(1, 4, '08:00:00', '16:00:00'),
(1, 5, '08:00:00', '14:00:00'),

-- Piotr Nowak
(2, 1, '09:00:00', '17:00:00'),
(2, 2, '09:00:00', '17:00:00'),
(2, 3, '09:00:00', '17:00:00'),
(2, 4, '09:00:00', '17:00:00'),
(2, 5, '09:00:00', '15:00:00'),

-- Adam Wiśniewski
(3, 1, '08:00:00', '16:00:00'),
(3, 3, '08:00:00', '16:00:00'),
(3, 5, '08:00:00', '16:00:00'),

-- Marek Wójcik
(4, 2, '07:00:00', '15:00:00'),
(4, 3, '07:00:00', '15:00:00'),
(4, 4, '07:00:00', '15:00:00'),
(4, 5, '07:00:00', '15:00:00');


-- =========================================
-- REZERWACJE
-- Daty wyliczane od CURDATE(), ale wyłącznie na dni, w których dany
-- pracownik ma okno pracy mieszczące całą usługę. Import w dowolny
-- dzień tygodnia daje zestaw: dziś, przyszłe, przeszłe, anulowana.
-- day_of_week: 1=pon ... 7=ndz
-- =========================================

-- Strefa czasowa importu musi być polska: dump ustawia +00:00, więc bez
-- tego CURDATE() przy imporcie wieczorem wskazywałby dzień poprzedni.

CREATE TEMPORARY TABLE seq (o INT PRIMARY KEY);
INSERT INTO seq VALUES (-14),(-13),(-12),(-11),(-10),(-9),(-8),(-7),(-6),(-5),
                       (-4),(-3),(-2),(-1),(0),(1),(2),(3),(4),(5),(6),(7),
                       (8),(9),(10),(11),(12),(13),(14);

SET @d_r1 = (SELECT MAX(DATE_ADD(CURDATE(), INTERVAL o DAY)) FROM seq
  WHERE o <= -1 AND EXISTS (
    SELECT 1 FROM employee_availability a
    WHERE a.employee_id = 1
      AND a.day_of_week = ((DAYOFWEEK(DATE_ADD(CURDATE(), INTERVAL o DAY))+5)%7)+1
      AND a.start_time <= '08:00:00' AND a.end_time >= '16:00:00'));

SET @d_r2 = (SELECT MIN(DATE_ADD(CURDATE(), INTERVAL o DAY)) FROM seq
  WHERE o >= 1 AND EXISTS (
    SELECT 1 FROM employee_availability a
    WHERE a.employee_id = 2
      AND a.day_of_week = ((DAYOFWEEK(DATE_ADD(CURDATE(), INTERVAL o DAY))+5)%7)+1
      AND a.start_time <= '09:00:00' AND a.end_time >= '13:00:00'));

SET @d_r3 = (SELECT MIN(DATE_ADD(CURDATE(), INTERVAL o DAY)) FROM seq
  WHERE o >= 5 AND EXISTS (
    SELECT 1 FROM employee_availability a
    WHERE a.employee_id = 3
      AND a.day_of_week = ((DAYOFWEEK(DATE_ADD(CURDATE(), INTERVAL o DAY))+5)%7)+1
      AND a.start_time <= '08:00:00' AND a.end_time >= '12:00:00'));

SET @d_r4 = (SELECT MAX(DATE_ADD(CURDATE(), INTERVAL o DAY)) FROM seq
  WHERE o <= -1 AND EXISTS (
    SELECT 1 FROM employee_availability a
    WHERE a.employee_id = 4
      AND a.day_of_week = ((DAYOFWEEK(DATE_ADD(CURDATE(), INTERVAL o DAY))+5)%7)+1
      AND a.start_time <= '07:00:00' AND a.end_time >= '15:00:00'));

-- R5: ten sam pracownik i start co R2, więc data MUSI być inna
-- (UNIQUE uq_employee_slot = employee_id + date + start_time).
SET @d_r5 = (SELECT MIN(DATE_ADD(CURDATE(), INTERVAL o DAY)) FROM seq
  WHERE o >= 1
    AND DATE_ADD(CURDATE(), INTERVAL o DAY) <> @d_r2
    AND EXISTS (
    SELECT 1 FROM employee_availability a
    WHERE a.employee_id = 2
      AND a.day_of_week = ((DAYOFWEEK(DATE_ADD(CURDATE(), INTERVAL o DAY))+5)%7)+1
      AND a.start_time <= '09:00:00' AND a.end_time >= '13:00:00'));

-- Urlop Jana na dzień, w którym faktycznie ma okno — inaczej check-slots
-- przechodzi z niewłaściwego powodu (brak okna zamiast dnia wolnego).
SET @d_off = (SELECT MIN(DATE_ADD(CURDATE(), INTERVAL o DAY)) FROM seq
  WHERE o >= 1 AND EXISTS (
    SELECT 1 FROM employee_availability a
    WHERE a.employee_id = 1
      AND a.day_of_week = ((DAYOFWEEK(DATE_ADD(CURDATE(), INTERVAL o DAY))+5)%7)+1));

DROP TEMPORARY TABLE seq;

INSERT INTO reservations
(user_id, employee_id, service_id, final_price, reservation_date,
 start_time, end_time, status, comment)
VALUES
(5, 1, 1, 1200.00, @d_r1, '08:00:00', '16:00:00', 'zrealizowana',
 'Murowanie ściany działowej.'),
(6, 2, 3,  650.00, @d_r2, '09:00:00', '13:00:00', 'oczekująca',
 'Układanie płytek w łazience, około 12 m2.'),
(5, 3, 5,  450.00, @d_r3, '08:00:00', '12:00:00', 'oczekująca',
 'Malowanie salonu i przedpokoju.'),
(6, 4, 7, 1800.00, @d_r4, '07:00:00', '15:00:00', 'zrealizowana',
 'Ocieplenie budynku jednorodzinnego.'),
(5, 2, 4,  500.00, @d_r5, '09:00:00', '13:00:00', 'anulowana',
 'Układanie paneli w pokoju — klient wycofał zamówienie.');

-- Wizyta "na dziś". INSERT ... SELECT, nie VALUES: w weekend żadna para
-- pracownik+usługa nie mieści się w oknie, więc wiersz po prostu nie
-- powstaje, a import nie pada na NULL.
INSERT INTO reservations
(user_id, employee_id, service_id, final_price, reservation_date,
 start_time, end_time, status, comment)
SELECT 5, a.employee_id, s.id, s.price, CURDATE(), a.start_time,
       ADDTIME(a.start_time, SEC_TO_TIME(s.duration_minutes * 60)),
       'potwierdzona', 'Wizyta zaplanowana na dziś.'
FROM employee_availability a
JOIN employee_services es ON es.employee_id = a.employee_id
JOIN services s ON s.id = es.service_id AND s.is_active = 1
WHERE a.day_of_week = ((DAYOFWEEK(CURDATE()) + 5) % 7) + 1
  AND ADDTIME(a.start_time, SEC_TO_TIME(s.duration_minutes * 60)) <= a.end_time
ORDER BY a.employee_id ASC, s.id ASC
LIMIT 1;


-- =========================================
-- DNI WOLNE PRACOWNIKÓW
-- =========================================

-- Urlop Jana za tydzień (CURDATE() + 7): przy imporcie w środę jest to
-- środa, czyli dzień, w którym Jan normalnie ma okno 08:00-16:00.
-- Służy do testu, że dzień wolny blokuje wszystkie sloty tego dnia.
INSERT INTO employee_days_off (employee_id, date, reason)
VALUES
(1, @d_off, 'Urlop wypoczynkowy');


-- =========================================
-- PRZERWY W GODZINACH PRACY
-- Tylko u pracowników, których usługi MIESZCZĄ SIĘ w oknie pracy
-- z zapasem na przerwę. Jan (480 i 360 min), Piotr (480 min) i Marek
-- (480 min) mają usługi równe lub prawie równe oknu 8 h — każda przerwa
-- w środku odcięłaby wszystkie sloty. Adam ma 180 i 240 min w oknie 8 h,
-- więc przerwa 12:00-12:30 realnie odejmuje terminy, ale zostawia inne.
-- =========================================

INSERT INTO employee_breaks (employee_id, day_of_week, start_time, end_time, label)
VALUES
(3, 1, '12:00:00', '12:30:00', 'Przerwa obiadowa'),
(3, 3, '12:00:00', '12:30:00', 'Przerwa obiadowa'),
(3, 5, '12:00:00', '12:30:00', 'Przerwa obiadowa');


-- =========================================
-- HISTORIA STATUSÓW REZERWACJI
-- Pierwszy wpis każdej rezerwacji: old_status = NULL (utworzenie),
-- autor = administrator (id 7), data = created_at rezerwacji.
-- =========================================

-- NOT EXISTS: jeśli strukturę importujemy razem z triggerami z migracji 010,
-- trigger mógł już dopisać wpis przy INSERT rezerwacji. Nie dublujemy historii.
INSERT INTO status_history
(reservation_id, old_status, new_status, changed_by, changed_at)
SELECT r.id, NULL, r.status, 7, r.created_at
FROM reservations r
WHERE NOT EXISTS (
  SELECT 1 FROM status_history h WHERE h.reservation_id = r.id
);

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
