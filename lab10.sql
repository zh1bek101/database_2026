
-- LABORATORY WORK №10
-- 3.1 SETUP: CREATE TEST DATABASE TABLES & INSERT DATA
DROP TABLE IF EXISTS accounts;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS sells;

CREATE TABLE accounts (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    balance DECIMAL(10, 2) DEFAULT 0.00
);

CREATE TABLE products (
    id SERIAL PRIMARY KEY,
    shop VARCHAR(100) NOT NULL,
    product VARCHAR(100) NOT NULL,
    price DECIMAL(10, 2) NOT NULL
);

INSERT INTO accounts (name, balance) VALUES
    ('Alice', 1000.00),
    ('Bob', 500.00),
    ('Wally', 750.00);

INSERT INTO products (shop, product, price) VALUES
    ('Joe''s Shop', 'Coke', 2.50),
    ('Joe''s Shop', 'Pepsi', 3.00);

SELECT * FROM accounts ORDER BY id;
SELECT * FROM products ORDER BY id;



-- 3.2 TASK 1: BASIC TRANSACTION WITH COMMIT
BEGIN;
UPDATE accounts SET balance = balance - 100.00 WHERE name = 'Alice';
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Bob';
COMMIT;

-- Проверка: Alice = 900.00, Bob = 600.00, Wally = 750.00
SELECT * FROM accounts ORDER BY id;



-- 3.3 TASK 2: USING ROLLBACK
BEGIN;
UPDATE accounts SET balance = balance - 500.00 WHERE name = 'Alice';
SELECT * FROM accounts WHERE name = 'Alice'; -- Внутри транзакции: 400.00
-- Oops! Wrong amount, let's undo
ROLLBACK;
SELECT * FROM accounts WHERE name = 'Alice'; -- После отката: снова 900.00



-- 3.4 TASK 3: WORKING WITH SAVEPOINTS
BEGIN;
UPDATE accounts SET balance = balance - 100.00 WHERE name = 'Alice';
SAVEPOINT my_savepoint;

UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Bob';
-- Oops, should transfer to Wally instead
ROLLBACK TO my_savepoint;

UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Wally';
COMMIT;

-- Проверка: Alice = 800.00, Bob = 600.00, Wally = 850.00
SELECT * FROM accounts ORDER BY id;



-- 3.5 TASK 4: ISOLATION LEVEL DEMONSTRATION (2 СЕССИИ: TERMINAL 1 & TERMINAL 2)
-- --- SCENARIO A: READ COMMITTED ---
-- [STEP 1 - Terminal 1]:
BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT * FROM products WHERE shop = 'Joe''s Shop'; -- Видит Coke (2.50), Pepsi (3.00)

-- [STEP 2 - Terminal 2 (выполнить в соседней вкладке до COMMIT в Terminal 1)]:
/*
BEGIN;
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Fanta', 3.50);
COMMIT;
*/

-- [STEP 3 - Terminal 1 (выполнить после COMMIT в Terminal 2)]:
SELECT * FROM products WHERE shop = 'Joe''s Shop'; -- Видит уже Fanta (3.50)
COMMIT;


-- --- SCENARIO B: SERIALIZABLE ---
-- Сначала восстановим исходные строки для чистоты эксперимента:
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price) VALUES
    ('Joe''s Shop', 'Coke', 2.50),
    ('Joe''s Shop', 'Pepsi', 3.00);

-- [STEP 1 - Terminal 1]:
BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT * FROM products WHERE shop = 'Joe''s Shop'; -- Видит Coke (2.50), Pepsi (3.00)

-- [STEP 2 - Terminal 2 (выполнить в соседней вкладке)]:
/*
BEGIN;
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Fanta', 3.50);
COMMIT;
*/

-- [STEP 3 - Terminal 1 (выполнить после COMMIT в Terminal 2)]:
SELECT * FROM products WHERE shop = 'Joe''s Shop'; -- Все еще видит Coke (2.50), Pepsi (3.00)
COMMIT;



-- 3.6 TASK 5: PHANTOM READ DEMONSTRATION (REPEATABLE READ)
-- [STEP 1 - Terminal 1]:
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price), MIN(price) FROM products WHERE shop = 'Joe''s Shop';

-- [STEP 2 - Terminal 2 (выполнить в соседней вкладке)]:
/*
BEGIN;
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Sprite', 4.00);
COMMIT;
*/

-- [STEP 3 - Terminal 1]:
SELECT MAX(price), MIN(price) FROM products WHERE shop = 'Joe''s Shop';
COMMIT;



-- 3.7 TASK 6: DIRTY READ DEMONSTRATION (READ UNCOMMITTED)
-- [STEP 1 - Terminal 1]:
BEGIN TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT * FROM products WHERE shop = 'Joe''s Shop';

-- [STEP 2 - Terminal 2 (обновить, но НЕ делать COMMIT)]:
/*
BEGIN;
UPDATE products SET price = 99.99 WHERE product = 'Fanta';
*/

-- [STEP 3 - Terminal 1 (пока Terminal 2 не зафиксирован)]:
SELECT * FROM products WHERE shop = 'Joe''s Shop'; -- В PostgreSQL 99.99 НЕ видно

-- [STEP 4 - Terminal 2 (откатить изменения)]:
/*
ROLLBACK;
*/

-- [STEP 5 - Terminal 1]:
SELECT * FROM products WHERE shop = 'Joe''s Shop';
COMMIT;



-- 4. INDEPENDENT EXERCISES

-- EXERCISE 1: Перевод $200 от Bob к Wally только при достаточном балансе
-- (с обработкой ошибок через PL/pgSQL DO-блок)
DO $$
DECLARE
    v_bob_balance DECIMAL(10, 2);
BEGIN
    -- Блокируем строку Bob на время проверки и перевода (FOR UPDATE)
    SELECT balance INTO v_bob_balance
    FROM accounts
    WHERE name = 'Bob'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Account Bob not found';
    END IF;

    IF v_bob_balance < 200.00 THEN
        RAISE EXCEPTION 'Insufficient funds for Bob: current balance is %, required 200.00', v_bob_balance;
    END IF;

    UPDATE accounts SET balance = balance - 200.00 WHERE name = 'Bob';
    UPDATE accounts SET balance = balance + 200.00 WHERE name = 'Wally';

    RAISE NOTICE 'Transfer of 200.00 from Bob to Wally completed successfully.';
EXCEPTION
    WHEN OTHERS THEN
        -- Любое исключение автоматически откатывает изменения внутри блока
        RAISE NOTICE 'Transaction failed and rolled back: %', SQLERRM;
END $$;

SELECT * FROM accounts ORDER BY id;


-- EXERCISE 2: Транзакция с несколькими SAVEPOINT
BEGIN;

-- 1. Вставляем новый продукт
INSERT INTO products (shop, product, price)
VALUES ('Joe''s Shop', 'Mountain Dew', 2.75);

-- 2. Создаём первую точку сохранения
SAVEPOINT sp_after_insert;

-- 3. Обновляем цену
UPDATE products
SET price = 3.25
WHERE shop = 'Joe''s Shop' AND product = 'Mountain Dew';

-- 4. Создаём вторую точку сохранения
SAVEPOINT sp_after_update;

-- 5. Удаляем продукт
DELETE FROM products
WHERE shop = 'Joe''s Shop' AND product = 'Mountain Dew';

-- 6. Откатываемся к первой точке сохранения (отменяем DELETE и UPDATE, сохраняя INSERT)
ROLLBACK TO sp_after_insert;

-- 7. Фиксируем транзакцию
COMMIT;

-- Итоговое состояние таблицы products:
-- Mountain Dew присутствует в таблице с первоначальной ценой 2.75
SELECT * FROM products ORDER BY id;


-- EXERCISE 3: Одновременное снятие средств двумя пользователями с одного счёта
-- Сценарий: У Alice на счёте 800.00; User 1 и User 2 одновременно снимают по 600.00.
-- Подготовка баланса Alice = 800.00:
UPDATE accounts SET balance = 800.00 WHERE name = 'Alice';

-- === Вариант A: READ COMMITTED без блокировки (возможна проблема гонки / овердрафт) ===
-- [Terminal 1]:
BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT balance FROM accounts WHERE name = 'Alice'; -- Видит 800.00 (>= 600)
-- [Terminal 2]:
/*
BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT balance FROM accounts WHERE name = 'Alice'; -- Тоже видит 800.00 (>= 600)
UPDATE accounts SET balance = balance - 600.00 WHERE name = 'Alice';
COMMIT; -- Теперь баланс 200.00
*/
-- [Terminal 1]:
UPDATE accounts SET balance = balance - 600.00 WHERE name = 'Alice';
COMMIT; -- Баланс уходит в минус (-400.00), если нет CHECK (balance >= 0)!

-- === Вариант B: SERIALIZABLE (предотвращает аномалию записи / lost update) ===
UPDATE accounts SET balance = 800.00 WHERE name = 'Alice';
-- [Terminal 1]:
BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT balance FROM accounts WHERE name = 'Alice'; -- Видит 800.00
-- [Terminal 2]:
/*
BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT balance FROM accounts WHERE name = 'Alice'; -- Видит 800.00
UPDATE accounts SET balance = balance - 600.00 WHERE name = 'Alice';
COMMIT; -- Успешно: баланс 200.00
*/
-- [Terminal 1]:
UPDATE accounts SET balance = balance - 600.00 WHERE name = 'Alice';
COMMIT; -- PostgreSQL выдаст ERROR: could not serialize access due to concurrent update!


-- EXERCISE 4: Проблема MAX(price) < MIN(price) в таблице Sells (Sally & Joe)
-- и её решение с помощью транзакций
CREATE TABLE sells (
    shop VARCHAR(100) NOT NULL,
    product VARCHAR(100) NOT NULL,
    price DECIMAL(10, 2) NOT NULL
);

INSERT INTO sells (shop, product, price) VALUES
    ('Joe''s Shop', 'Coke', 2.50),
    ('Joe''s Shop', 'Pepsi', 3.00);

-- === Проблема (без транзакций / в READ COMMITTED между двумя отдельными SELECT) ===
-- [Sally - Terminal 1]:
SELECT MAX(price) FROM sells WHERE shop = 'Joe''s Shop'; -- Шаг 1: Sally получает MAX = 3.00

-- [Joe - Terminal 2 (между двумя запросами Sally без единой транзакции)]:
/*
DELETE FROM sells WHERE shop = 'Joe''s Shop';
INSERT INTO sells (shop, product, price) VALUES ('Joe''s Shop', 'Water', 1.00);
*/

-- [Sally - Terminal 1]:
SELECT MIN(price) FROM sells WHERE shop = 'Joe''s Shop'; -- Шаг 3: Sally получает MIN = 1.00
-- Итог при обратном порядке (если сначала Joe поднял цены с 2.50/3.00 до 5.00/6.00):
-- Sally сначала видит MAX = 3.00 (старые цены), затем MIN = 5.00 (новые цены) -> MAX < MIN!

-- === Решение (объединение запросов Sally и Joe в транзакции с REPEATABLE READ) ===
-- Восстановим данные:
TRUNCATE TABLE sells;
INSERT INTO sells (shop, product, price) VALUES
    ('Joe''s Shop', 'Coke', 2.50),
    ('Joe''s Shop', 'Pepsi', 3.00);

-- [Sally - Terminal 1]:
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price) FROM sells WHERE shop = 'Joe''s Shop'; -- Видит 3.00

-- [Joe - Terminal 2 (атомарное обновление ассортимента в своей транзакции)]:
/*
BEGIN;
DELETE FROM sells WHERE shop = 'Joe''s Shop';
INSERT INTO sells (shop, product, price) VALUES
    ('Joe''s Shop', 'Premium Juice', 5.00),
    ('Joe''s Shop', 'Energy Drink', 6.00);
COMMIT;
*/

-- [Sally - Terminal 1]:
SELECT MIN(price) FROM sells WHERE shop = 'Joe''s Shop'; -- Видит 2.50 из своего снимка (MAX >= MIN сохраняется!)
COMMIT;