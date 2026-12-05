<?php
// =========================================================================
// Testy jednostkowe splittera SQL z tools/migrate.php (8 przypadków).
//
// Uruchomienie:
//   php tools/test-sqlsplit.php
//
// Nie łączy się z bazą — migrate.php jest ładowany tylko po to, żeby
// udostępnić splitSqlStatements(). Kod wyjścia 1 przy pierwszym błędzie.
// =========================================================================

define('OWC_SQL_SPLITTER_ONLY', true);
require __DIR__ . '/migrate.php';

$pass = 0;
$fail = 0;

/**
 * Sprawdza liczbę instrukcji i opcjonalne fragmenty, które muszą / nie mogą
 * wystąpić w wyniku. Dla prostych przypadków podajemy też dokładną listę.
 */
function checkCase(
    string $label,
    string $sql,
    int $expectedCount,
    array $mustContain = [],
    array $mustNotContain = [],
    ?array $expectedExact = null
): void {
    global $pass, $fail;

    $statements = splitSqlStatements($sql);
    $errors = [];

    if (count($statements) !== $expectedCount) {
        $errors[] = sprintf('oczekiwano %d instrukcji, otrzymano %d', $expectedCount, count($statements));
    }

    if ($expectedExact !== null && $statements !== $expectedExact) {
        $errors[] = 'lista instrukcji różni się od oczekiwanej';
    }

    $joined = implode("\n", $statements);
    foreach ($mustContain as $fragment) {
        if (strpos($joined, $fragment) === false) {
            $errors[] = 'brak fragmentu: ' . $fragment;
        }
    }

    foreach ($mustNotContain as $fragment) {
        if (strpos($joined, $fragment) !== false) {
            $errors[] = 'nieoczekiwany fragment: ' . $fragment;
        }
    }

    if ($errors === []) {
        printf("PASS %s\n", $label);
        $pass++;
        return;
    }

    printf("FAIL %s — %s\n", $label, implode('; ', $errors));
    foreach ($statements as $index => $statement) {
        printf("  [%d] %s\n", $index + 1, str_replace("\n", ' ', $statement));
    }
    $fail++;
}

// 1. Zwykły INSERT ze średnikami w literałach — jeden średnik kończy instrukcję.
$sql = "INSERT INTO t (a, b) VALUES ('x;y', 'z;w');";
checkCase(
    '1. INSERT ze średnikami w literałach',
    $sql,
    1,
    [],
    [],
    ["INSERT INTO t (a, b) VALUES ('x;y', 'z;w')"]
);

// 2. Trigger z BEGIN/END oraz IF/SIGNAL — średniki w środku nie kończą instrukcji.
$sql = <<<'SQL'
CREATE TRIGGER trg_test BEFORE INSERT ON t FOR EACH ROW
BEGIN
  IF NEW.a < 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'ujemne';
  END IF;
  SET NEW.b = 1;
END;
SQL;
checkCase(
    '2. Trigger BEGIN/END z IF/SIGNAL',
    $sql,
    1,
    ['CREATE TRIGGER', 'END IF;', 'SET NEW.b = 1;', 'END']
);

// 3. Procedura z DECLARE i wieloma instrukcjami w bloku.
$sql = <<<'SQL'
CREATE PROCEDURE p_test()
BEGIN
  DECLARE x INT DEFAULT 0;
  SET x = 1;
  SELECT x;
END;
SQL;
checkCase(
    '3. Procedura BEGIN/END z DECLARE',
    $sql,
    1,
    ['CREATE PROCEDURE', 'DECLARE x INT DEFAULT 0;', 'SELECT x;']
);

// 4. Funkcja jednolinijkowa bez BEGIN — zwykłe zakończenie na średniku.
$sql = "CREATE FUNCTION f_test() RETURNS INT DETERMINISTIC READS SQL DATA RETURN (SELECT 1);\nSELECT f_test();";
checkCase(
    '4. Funkcja jednolinijkowa bez BEGIN',
    $sql,
    2,
    ['CREATE FUNCTION', 'RETURN (SELECT 1)', 'SELECT f_test()'],
    ['END']
);

// 5. DELIMITER $$ — polecenie nie trafia do bazy, a $$ kończy blok triggera.
$sql = <<<'SQL'
DELIMITER $$
CREATE TRIGGER trg_test BEFORE INSERT ON t FOR EACH ROW
BEGIN
  SET NEW.a = 1;
END$$
DELIMITER ;
INSERT INTO t (a) VALUES (1);
SQL;
checkCase(
    '5. DELIMITER $$ i powrót do średnika',
    $sql,
    2,
    ['CREATE TRIGGER', 'INSERT INTO t (a) VALUES (1)'],
    ['DELIMITER', 'END$$']
);

// 6. Komentarz blokowy ze średnikiem — nie może rozbić instrukcji.
$sql = "/* komentarz; z średnikiem */\nINSERT INTO t (a) VALUES (1);";
checkCase(
    '6. Komentarz blokowy ze średnikiem',
    $sql,
    1,
    ['INSERT INTO t (a) VALUES (1)'],
    ['komentarz']
);

// 7. Podwójny cudzysłów ze średnikiem w środku.
$sql = 'INSERT INTO t (a) VALUES ("a;b");';
checkCase(
    '7. Podwójny cudzysłów ze średnikiem',
    $sql,
    1,
    [],
    [],
    ['INSERT INTO t (a) VALUES ("a;b")']
);

// 8. Puste instrukcje i wielokrotne separatory są pomijane.
$sql = ";;;\nINSERT INTO t (a) VALUES (1);;\n\n";
checkCase(
    '8. Puste instrukcje pominięte',
    $sql,
    1,
    [],
    [],
    ['INSERT INTO t (a) VALUES (1)']
);

printf("\n%d/%d PASS, %d FAIL\n", $pass, $pass + $fail, $fail);
exit($fail > 0 ? 1 : 0);
