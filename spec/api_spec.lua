-- Public API tests: loads the real sleet.lua with a fake FiveM environment and a fake oxmysql.
-- Run from the repo root: lua spec/api_spec.lua
package.path = './?.lua;./spec/?.lua;' .. package.path

local T = require 'helper'

-- ── fake FiveM / oxmysql ────────────────────────────────────────────────────
local calls          -- every query that reached the (fake) database
local insertIds      -- queue of ids returned by MySQL.insert
local txState        -- { committed = bool, rolledBack = bool }
local batchQueries   -- argument of the last MySQL.transaction.await

local function reset()
    calls, insertIds, txState, batchQueries = {}, {}, {}, nil
end
reset()

function GetConvar(_, default) return default end
function GetResourceMetadata() return '9.9.9' end
function GetCurrentResourceName() return 'spec' end
function LoadResourceFile(_, path)
    local f = io.open(path, 'rb')
    if not f then return nil end
    local s = f:read('a'); f:close(); return s
end

local function record(kind, sql, params)
    calls[#calls + 1] = { kind = kind, sql = sql, params = params }
end

MySQL = {
    query  = { await = function(sql, p) record('query', sql, p); return { { id = 1 } } end },
    scalar = { await = function(sql, p) record('scalar', sql, p); return 7 end },
    update = { await = function(sql, p) record('update', sql, p); return 2 end },
    insert = { await = function(sql, p)
        record('insert', sql, p)
        return table.remove(insertIds, 1) or 1
    end },
    transaction = { await = function(q) batchQueries = q; return true end },
    -- same contract as oxmysql: callback receives `query`, returning false rolls back
    startTransaction = function(cb)
        local ok = cb(function(sql, params)
            record('tx', sql, params)
            if sql:find('^INSERT') then return { insertId = 5 } end
            if sql:find('^UPDATE') or sql:find('^DELETE') then return { affectedRows = 3 } end
            if sql:find('COUNT') then return { { ['COUNT(*)'] = 4 } } end
            return { { id = 9 } }
        end)
        if ok == false then txState.rolledBack = true; return false end
        txState.committed = true
        return true
    end,
}

-- ── load the real entry point ───────────────────────────────────────────────
local src = assert(io.open('sleet.lua', 'rb')):read('a')
local sl  = assert(load(src, '@@sleet/sleet.lua', 't', _ENV))()
local db  = sl.connect()

local t = sl.table('t', {
    id         = sl.serial().primaryKey(),
    name       = sl.varchar(32),
    money      = sl.int(),
    deleted_at = sl.timestamp().softDelete(),
})
local plain = sl.table('plain', { id = sl.serial(), text = sl.text() })

-- ── exports ─────────────────────────────────────────────────────────────────
T.eq('version comes from resource metadata', '9.9.9', sl.version)
T.ok('Sleet is a global', _G.Sleet == sl)
T.ok('connect returns the same instance', sl.connect() == db)
for _, name in ipairs({
    'serial', 'bigserial', 'int', 'bigint', 'smallint', 'tinyint', 'float', 'double', 'decimal', 'varchar',
    'char', 'text', 'mediumtext', 'longtext', 'boolean', 'timestamp', 'datetime', 'date', 'json',
    'eq', 'ne', 'gt', 'gte', 'lt', 'lte', 'like', 'ilike', 'notLike', 'isNull', 'isNotNull', 'inArray',
    'notInArray', 'between', 'and_', 'or_', 'not_', 'sql', 'count', 'sum', 'avg', 'min', 'max', 'excluded',
    'table', 'connect',
}) do
    T.ok('export: ' .. name, type(sl[name]) == 'function')
end

-- ── chaining / dot notation ────────────────────────────────────────────────
do
    local sql, params = db.select().from(t).where(sl.eq(t.id, 5)).limit(1).toSQL()
    T.eq('toSQL keeps BOTH return values through the chain wrapper',
        { 'SELECT * FROM `t` WHERE `t`.`id` = ? AND `t`.`deleted_at` IS NULL LIMIT 1', { 5 } }, { sql, params })
end

-- ── execute paths ───────────────────────────────────────────────────────────
reset()
do
    local rows = db.select().from(plain).where(sl.eq(plain.id, 1)).execute()
    T.eq('select goes through MySQL.query', { 'query', 'SELECT * FROM `plain` WHERE `plain`.`id` = ?', { 1 } },
        { calls[1].kind, calls[1].sql, calls[1].params })
    T.eq('select returns the rows', 1, rows[1].id)
end

reset(); insertIds = { 77 }
T.eq('insert returns insertId', 77, db.insert(plain).values({ text = 'x' }).execute())

reset()
T.eq('update returns affected rows', 2, db.update(plain).set({ text = 'y' }).where(sl.eq(plain.id, 1)).execute())
T.eq('delete returns affected rows', 2, db.delete(plain).where(sl.eq(plain.id, 1)).execute())

reset()
T.eq('count returns an integer from MySQL.scalar', 7, db.select().from(plain).count())
T.eq('count uses COUNT(*) without limit/order', 'SELECT COUNT(*) FROM `plain`', calls[1].sql)

reset()
db.select().from(plain).orderBy(plain.id).limit(5).count()
T.eq('count ignores order/limit', 'SELECT COUNT(*) FROM `plain`', calls[1].sql)

T.throws('delete without where is blocked', function() db.delete(plain).execute() end, 'Dangerous Operation')
reset()
db.delete(plain).all().execute()
T.eq('delete().all() is allowed', 'DELETE FROM `plain`', calls[1].sql)

reset()
db.delete(t).where(sl.eq(t.id, 1)).execute()
T.eq('soft delete turns into UPDATE',
    'UPDATE `t` SET `deleted_at` = NOW() WHERE `t`.`id` = ? AND `t`.`deleted_at` IS NULL', calls[1].sql)

-- ── batch insert chunking ───────────────────────────────────────────────────
reset(); insertIds = { 100, 200, 300 }
do
    local rows = {}
    for i = 1, 1200 do rows[i] = { text = 'r' .. i } end
    local first = db.insert(plain).values(rows).execute()
    T.eq('1200 rows are split into 3 statements', 3, #calls)
    T.eq('returns the first insertId', 100, first)
    T.eq('chunk sizes are 500/500/200', { 500, 500, 200 },
        { #calls[1].params, #calls[2].params, #calls[3].params })
end

-- ── upsert ──────────────────────────────────────────────────────────────────
reset()
db.insert(t).values({ name = 'n' }).onDuplicateKeyUpdate({ name = sl.excluded(t.name) }).execute()
T.eq('upsert through the API',
    'INSERT INTO `t` (`name`) VALUES (?) ON DUPLICATE KEY UPDATE `name` = VALUES(`name`)', calls[1].sql)

-- ── transactions ────────────────────────────────────────────────────────────
reset()
do
    local ok = db.transaction(function(tx)
        local id = tx.insert(plain).values({ text = 'a' }).execute()
        local n  = tx.update(plain).set({ text = 'b' }).where(sl.eq(plain.id, id)).execute()
        local c  = tx.select().from(plain).count()
        local r  = tx.select().from(plain).execute()
        T.eq('tx.insert returns insertId', 5, id)
        T.eq('tx.update returns affectedRows', 3, n)
        T.eq('tx.count returns integer', 4, c)
        T.eq('tx.select returns rows', 9, r[1].id)
    end)
    T.eq('transaction commits and returns true', true, ok)
    T.ok('committed, not rolled back', txState.committed and not txState.rolledBack)
    local allTx = true
    for _, c in ipairs(calls) do if c.kind ~= 'tx' then allTx = false end end
    T.ok('every query inside ran on the transaction connection', allTx and #calls == 4)
end

reset()
T.eq('returning false rolls back', false, db.transaction(function() return false end))
T.ok('rollback flagged', txState.rolledBack)

reset()
T.throws('errors are re-thrown after rollback', function()
    db.transaction(function() error('boom', 0) end)
end, 'boom')
T.ok('error caused a rollback', txState.rolledBack and not txState.committed)

T.throws('transaction requires a function', function() db.transaction(nil) end)

reset()
db.transaction(function(tx) tx.select().from(plain).execute() end)
reset()
db.select().from(plain).execute()
T.eq('db used outside a transaction still uses MySQL.query', 'query', calls[1].kind)

-- ── batch ───────────────────────────────────────────────────────────────────
reset()
do
    local ok = db.batch({
        db.insert(plain).values({ text = 'a' }),
        db.update(plain).set({ text = 'b' }).where(sl.eq(plain.id, 1)),
    })
    T.eq('batch commits', true, ok)
    T.eq('batch sends {query, values} pairs', {
        'INSERT INTO `plain` (`text`) VALUES (?)', { 'a' },
        'UPDATE `plain` SET `text` = ? WHERE `plain`.`id` = ?', { 'b', 1 },
    }, {
        batchQueries[1].query, batchQueries[1].values, batchQueries[2].query, batchQueries[2].values,
    })
end
T.throws('empty batch raises', function() db.batch({}) end)

-- ── validation is reachable through the API ─────────────────────────────────
T.throws('limit validation', function() db.select().from(plain).limit('1; DROP TABLE x') end, 'limit')
T.throws('offset validation', function() db.select().from(plain).offset(-1) end, 'offset')
T.throws('orderBy validation', function() db.select().from(plain).orderBy(plain.id, 'asc; DROP') end, 'direction')

T.done()
