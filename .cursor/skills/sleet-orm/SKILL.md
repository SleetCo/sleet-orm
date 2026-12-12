---
name: sleet-orm
description: Write database code with Sleet ORM (Drizzle-style query builder for FiveM + oxmysql). Use when defining tables, writing select/insert/update/delete queries, upserts, transactions, counts or soft deletes in a FiveM Lua resource that uses Sleet, or when the user mentions Sleet, `sl.table`, `sl.connect`, or `Sleet`.
---

# Sleet ORM

Query builder (not a full ORM) for FiveM + oxmysql. Server-side Lua only. Version: `Sleet.version`.

## Setup

```lua
-- fxmanifest.lua of the consuming resource
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    '@sleet/sleet.lua',   -- injects global `Sleet`, installs require shim
    'server/*.lua',
}
```

```lua
local sl = Sleet
local db = sl.connect()
local s  = require 'server.schema'
```

All chains use **dot notation** (`db.select().from(t)`); colon calls are unsupported.

## Schema

```lua
-- server/schema.lua
local sl = Sleet
return {
    players = sl.table('players', {
        id         = sl.serial().primaryKey(),
        identifier = sl.varchar(64).notNull().unique(),
        name       = sl.varchar(255).notNull(),
        money      = sl.int().default(500),
        last_seen  = sl.timestamp().defaultNow().onUpdate(sl.sql('NOW()')),
        deleted_at = sl.timestamp().softDelete(),
    }),
}
```

Types: `serial bigserial int bigint smallint tinyint float double decimal(p,s) varchar(n) char(n) text mediumtext longtext boolean timestamp datetime date json`.
Modifiers: `primaryKey notNull unique default(v) defaultNow autoIncrement references(col) onUpdate(v) softDelete comment(text)`.

## Queries

```lua
-- SELECT
db.select().from(t).where(sl.eq(t.id, 1)).execute()                 -- rows[]
db.select({ t.id, t.name }).from(t).orderBy(t.name, 'asc').orderBy(t.id, 'desc').limit(20).offset(40).execute()
db.select().from(t).distinct().execute()
db.select().from(a).leftJoin(b, sl.eq(a.b_id, b.id)).execute()      -- innerJoin / rightJoin too
db.select().from(t).where(...).count()                              -- integer
db.select({ t.group, sl.count(nil, 'n') }).from(t).groupBy(t.group).having(sl.gt(sl.sql('COUNT(*)'), 5)).execute()
db.select().from(t).withDeleted().execute()                         -- include soft-deleted rows

-- INSERT (returns insertId of the first row)
db.insert(t).values({ name = 'x' }).execute()
db.insert(t).values({ {name='a'}, {name='b', money=1} }).execute()  -- batch, missing keys -> DEFAULT, chunks of 500

-- UPSERT
db.insert(t).values({ identifier = id, name = n })
  .onDuplicateKeyUpdate({ name = sl.excluded(t.name), money = sl.sql('`money` + ?', { 10 }) })
  .execute()
db.insert(t).values({ ... }).ignore().execute()                     -- INSERT IGNORE

-- UPDATE / DELETE (return affected rows)
db.update(t).set({ money = 100 }).where(sl.eq(t.id, 1)).execute()
db.update(t).set({ money = sl.sql('`money` + ?', { 50 }) }).where(...).execute()   -- atomic increment
db.delete(t).where(sl.eq(t.id, 1)).execute()                        -- rewritten to UPDATE when table has softDelete()
db.delete(t).all().execute()                                        -- explicit "no where" confirmation

-- Debug
local sql, params = db.select().from(t).where(...).toSQL()
```

## Operators

`eq ne gt gte lt lte like ilike notLike isNull isNotNull inArray notInArray between and_ or_ not_`
Aggregates: `count([col], [alias]) sum avg min max` (return raw SQL, usable in select columns / having).

Semantics worth remembering:
- `eq(col, nil)` -> `IS NULL`, `ne(col, nil)` -> `IS NOT NULL`; other operators throw on `nil`.
- `inArray(col, {})` is always false; `notInArray(col, {})` always true.
- `ilike` is plain `LIKE` (MySQL collation decides case sensitivity).
- Column-to-column comparison: `sl.eq(a.x, b.y)`.
- `limit` / `offset` must be non-negative integers.

## Transactions

```lua
-- Interactive: read intermediate results, return false / throw to roll back
local ok = db.transaction(function(tx)
    local rows = tx.select().from(t).where(sl.eq(t.id, 1)).execute()
    if rows[1].money < 100 then return false end
    tx.update(t).set({ money = sl.sql('`money` - 100') }).where(sl.eq(t.id, 1)).execute()
end)

-- Atomic batch: no intermediate reads, one round-trip
local ok = db.batch({
    db.insert(logs).values({ text = 'x' }),
    db.update(t).set({ money = 0 }).where(sl.eq(t.id, 1)),
})
```

Inside the callback use **only `tx`**; `db` runs on a different connection and is not part of the transaction.

## Raw SQL

`sl.sql('`money` + ?', { 5 })` works in `set`, `where`, select columns, insert values and upsert. Always pass values through the params table.

## Common mistakes

| Mistake | Fix |
| --- | --- |
| `db:select()` / `col:notNull()` | Use dots: `db.select()`, `col.notNull()` |
| String concatenation into SQL | `sl.sql('... ?', { v })` or operators |
| Counting by fetching all rows | `.count()` |
| Per-row queries in a loop | `inArray`, batch insert, upsert |
| Using `db` inside `db.transaction` | Use the `tx` argument |
| Expecting `delete()` to remove soft-delete rows | It sets the timestamp; use `.withDeleted()` to read them, `sl.sql('NULL')` to restore |
| Forgetting `sleet generate` | Run it after schema changes to get `XxxRecord[]` inference |

## Versioning

Single source of truth: `version` in `fxmanifest.lua` (exposed as `Sleet.version`). SemVer; changes are recorded in `CHANGELOG.md` under `[Unreleased]` first, then renamed on release. Config: `set sleet:debug true` enables load logs.
