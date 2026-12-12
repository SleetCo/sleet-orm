-- SQL generation tests (no database needed).
-- Run from the repo root: lua spec/dialect_spec.lua

package.path = './?.lua;' .. package.path

local schema    = require 'lib._schema'
local tablemod  = require 'lib.table'
local ops       = require 'lib.operators'
local raw       = require 'lib.raw'
local aggregate = require 'lib.aggregate'
local select_   = require 'lib.select'
local insert_   = require 'lib.insert'
local update_   = require 'lib.update'
local delete_   = require 'lib.delete'

local sl = schema
local users = tablemod.define('users', {
    id         = sl.serial().primaryKey(),
    name       = sl.varchar(64),
    money      = sl.int(),
    last_seen  = sl.timestamp().onUpdate(raw.sql('NOW()')),
    deleted_at = sl.timestamp().softDelete(),
})
local orders = tablemod.define('orders', {
    id        = sl.serial().primaryKey(),
    user_id   = sl.int(),
    amount    = sl.int(),
    removed   = sl.timestamp().softDelete(),
})
local logs = tablemod.define('logs', { id = sl.serial(), text = sl.text() })

local passed, failed = 0, 0

local function same(a, b)
    if type(a) ~= 'table' or type(b) ~= 'table' then return a == b end
    if #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

local function fmt(v)
    if type(v) == 'table' then
        local t = {}
        for i, x in ipairs(v) do t[i] = tostring(x) end
        return '{' .. table.concat(t, ', ') .. '}'
    end
    return tostring(v)
end

local function check(label, expectedSql, expectedParams, sql, params)
    if sql == expectedSql and same(params, expectedParams) then
        passed = passed + 1
        print('ok - ' .. label)
    else
        failed = failed + 1
        print(('not ok - %s\n  expected: %s  %s\n  got:      %s  %s'):format(
            label, expectedSql, fmt(expectedParams), tostring(sql), fmt(params)))
    end
end

local function throws(label, fn)
    if pcall(fn) then
        failed = failed + 1
        print('not ok - ' .. label .. ' (expected an error)')
    else
        passed = passed + 1
        print('ok - ' .. label)
    end
end

-- ── conditions ──────────────────────────────────────────────────────────────
check('inArray with values',
    'SELECT * FROM `logs` WHERE `logs`.`id` IN (?, ?)', { 1, 2 },
    select_.new():from(logs):where(ops.inArray(logs.id, { 1, 2 })):toSQL())

check('inArray empty is always false',
    'SELECT * FROM `logs` WHERE 1 = 0', {},
    select_.new():from(logs):where(ops.inArray(logs.id, {})):toSQL())

check('notInArray empty is always true',
    'SELECT * FROM `logs` WHERE 1 = 1', {},
    select_.new():from(logs):where(ops.notInArray(logs.id, {})):toSQL())

check('empty and_ / or_',
    'SELECT * FROM `logs` WHERE (1 = 1 OR 1 = 0)', {},
    select_.new():from(logs):where(ops.or_(ops.and_(), ops.or_())):toSQL())

check('eq nil -> IS NULL',
    'SELECT * FROM `logs` WHERE `logs`.`text` IS NULL', {},
    select_.new():from(logs):where(ops.eq(logs.text, nil)):toSQL())

check('ne nil -> IS NOT NULL',
    'SELECT * FROM `logs` WHERE `logs`.`text` IS NOT NULL', {},
    select_.new():from(logs):where(ops.ne(logs.text, nil)):toSQL())

throws('gt nil raises', function()
    select_.new():from(logs):where(ops.gt(logs.id, nil)):toSQL()
end)

check('raw params keep their order inside where',
    'SELECT * FROM `logs` WHERE (`logs`.`id` = ? AND (id % ? = 0))', { 1, 2 },
    select_.new():from(logs):where(ops.and_(ops.eq(logs.id, 1), raw.sql('id % ? = 0', { 2 }))):toSQL())

-- ── select ──────────────────────────────────────────────────────────────────
check('soft delete filter is added to the main table',
    'SELECT * FROM `users` WHERE `users`.`id` = ? AND `users`.`deleted_at` IS NULL', { 1 },
    select_.new():from(users):where(ops.eq(users.id, 1)):toSQL())

do -- building twice must not accumulate conditions
    local b = select_.new():from(users):where(ops.eq(users.id, 1))
    local sql1 = b:toSQL()
    local sql2 = b:toSQL()
    check('toSQL is idempotent', sql1, {}, sql2, {})
end

check('withDeleted skips the filter',
    'SELECT * FROM `users`', {},
    select_.new():from(users):withDeleted():toSQL())

check('soft delete of joined table goes to ON',
    'SELECT * FROM `users` LEFT JOIN `orders` ON (`users`.`id` = `orders`.`user_id`) AND `orders`.`removed` IS NULL WHERE `users`.`deleted_at` IS NULL', {},
    select_.new():from(users):leftJoin(orders, ops.eq(users.id, orders.user_id)):toSQL())

check('multi orderBy / groupBy / having / distinct',
    'SELECT DISTINCT `orders`.`user_id`, COUNT(*) AS `n` FROM `orders` WHERE `orders`.`removed` IS NULL GROUP BY `orders`.`user_id` HAVING COUNT(*) > ? ORDER BY `orders`.`user_id` DESC, `orders`.`amount` ASC LIMIT 5 OFFSET 10', { 3 },
    select_.new({ orders.user_id, aggregate.count(nil, 'n') }):from(orders)
        :distinct():groupBy(orders.user_id):having(ops.gt(raw.sql('COUNT(*)'), 3))
        :orderBy(orders.user_id, 'desc'):orderBy(orders.amount):limit(5):offset(10):toSQL())

check('offset without limit gets a LIMIT',
    'SELECT * FROM `logs` LIMIT 18446744073709551615 OFFSET 5', {},
    select_.new():from(logs):offset(5):toSQL())

check('aggregates',
    'SELECT SUM(`orders`.`amount`) AS `spent`, MAX(`orders`.`amount`) FROM `orders` WHERE `orders`.`removed` IS NULL', {},
    select_.new({ aggregate.sum(orders.amount, 'spent'), aggregate.max(orders.amount) }):from(orders):toSQL())

-- ── insert / upsert ─────────────────────────────────────────────────────────
check('single insert',
    'INSERT INTO `logs` (`text`) VALUES (?)', { 'hi' },
    insert_.new(logs):values({ text = 'hi' }):toSQL())

check('batch insert uses DEFAULT for missing keys',
    'INSERT INTO `users` (`money`, `name`) VALUES (DEFAULT, ?), (?, DEFAULT)', { 'a', 5 },
    insert_.new(users):values({ { name = 'a' }, { money = 5 } }):toSQL())

check('upsert',
    'INSERT INTO `users` (`name`) VALUES (?) ON DUPLICATE KEY UPDATE `last_seen` = NOW(), `money` = `money` + ?, `name` = VALUES(`name`)', { 'x', 100 },
    insert_.new(users):values({ name = 'x' })
        :onDuplicateKeyUpdate({ name = aggregate.excluded(users.name), money = raw.sql('`money` + ?', { 100 }) }):toSQL())

check('insert ignore',
    'INSERT IGNORE INTO `logs` (`text`) VALUES (?)', { 'x' },
    insert_.new(logs):values({ text = 'x' }):ignore():toSQL())

throws('empty insert raises', function() insert_.new(logs):values({}):toSQL() end)

-- ── update / delete ─────────────────────────────────────────────────────────
do -- set table must not be mutated by onUpdate merging
    local set = { name = 'z' }
    update_.new(users):set(set):where(ops.eq(users.id, 1)):toSQL()
    check('update does not mutate the set table', 'z', {}, set.name, {})
    check('update does not inject onUpdate into the caller table', nil, {}, set.last_seen, {})
end

check('update merges onUpdate and params in order',
    'UPDATE `users` SET `last_seen` = NOW(), `money` = `money` + ?, `name` = ? WHERE `users`.`id` = ?', { 5, 'z', 1 },
    update_.new(users):set({ name = 'z', money = raw.sql('`money` + ?', { 5 }) }):where(ops.eq(users.id, 1)):toSQL())

check('hard delete',
    'DELETE FROM `logs` WHERE `logs`.`id` = ?', { 1 },
    delete_.new(logs):where(ops.eq(logs.id, 1)):toSQL())

check('soft delete becomes UPDATE and skips deleted rows',
    'UPDATE `users` SET `deleted_at` = NOW(), `last_seen` = NOW() WHERE `users`.`id` = ? AND `users`.`deleted_at` IS NULL', { 1 },
    delete_.new(users):where(ops.eq(users.id, 1)):toSQL())

throws('delete without where raises on execute', function() delete_.new(logs):execute() end)

-- ── transaction plumbing (fake executor) ────────────────────────────────────
do
    local calls = {}
    local tx = function(sql, params)
        calls[#calls + 1] = sql
        if sql:find('^INSERT') then return { insertId = 42 } end
        if sql:find('^UPDATE') then return { affectedRows = 3 } end
        if sql:find('COUNT') then return { { ['COUNT(*)'] = 7 } } end
        return { { id = 1 } }
    end
    local id = insert_.new(logs, tx):values({ text = 'x' }):execute()
    local affected = update_.new(logs, tx):set({ text = 'y' }):where(ops.eq(logs.id, 1)):execute()
    local count = select_.new({}, tx):from(logs):count()
    local rows = select_.new({}, tx):from(logs):execute()
    check('tx insert returns insertId', 42, {}, id, {})
    check('tx update returns affectedRows', 3, {}, affected, {})
    check('tx count returns integer', 7, {}, count, {})
    check('tx select returns rows', 1, {}, rows[1].id, {})
end

print(('\n%d passed, %d failed'):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
