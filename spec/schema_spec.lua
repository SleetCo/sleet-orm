-- Column / table definition tests. Run from the repo root: lua spec/schema_spec.lua
package.path = './?.lua;./spec/?.lua;' .. package.path

local T        = require 'helper'
local schema   = require 'lib._schema'
local tablemod = require 'lib.table'
local raw      = require 'lib.raw'

-- ── column types ────────────────────────────────────────────────────────────
T.eq('serial', { 'INT', true }, { schema.serial()._type, schema.serial()._autoIncrement })
T.eq('bigserial', 'BIGINT', schema.bigserial()._type)
T.eq('varchar default length', 255, schema.varchar()._len)
T.eq('varchar custom length', 64, schema.varchar(64)._len)
T.eq('char default length', 1, schema.char()._len)
T.eq('decimal defaults', { 10, 2 }, { schema.decimal()._precision, schema.decimal()._scale })
T.eq('decimal custom', { 8, 3 }, { schema.decimal(8, 3)._precision, schema.decimal(8, 3)._scale })
for name, sqlType in pairs({
    int = 'INT', bigint = 'BIGINT', smallint = 'SMALLINT', tinyint = 'TINYINT', float = 'FLOAT',
    double = 'DOUBLE', text = 'TEXT', mediumtext = 'MEDIUMTEXT', longtext = 'LONGTEXT',
    boolean = 'BOOLEAN', timestamp = 'TIMESTAMP', datetime = 'DATETIME', date = 'DATE', json = 'JSON',
}) do
    T.eq('type ' .. name, sqlType, schema[name]()._type)
end

-- ── modifiers ───────────────────────────────────────────────────────────────
do
    local c = schema.int().primaryKey()
    T.eq('primaryKey implies notNull', { true, true }, { c._pk, c._notNull })
end
T.eq('notNull', true, schema.int().notNull()._notNull)
T.eq('unique', true, schema.int().unique()._unique)
T.eq('default stores value and flag', { 0, true }, { schema.int().default(0)._default, schema.int().default(0)._hasDefault })
T.eq('default(false) is kept', { false, true }, { schema.boolean().default(false)._default, schema.boolean().default(false)._hasDefault })
T.eq('defaultNow', true, schema.timestamp().defaultNow()._defaultNow)
T.eq('autoIncrement', true, schema.int().autoIncrement()._autoIncrement)
T.eq('softDelete', true, schema.timestamp().softDelete()._isSoftDelete)
T.eq('comment', 'hello', schema.int().comment('hello')._comment)
do
    local target = { _tableName = 't', _name = 'id' }
    T.ok('references keeps the target', schema.int().references(target)._references == target)
end
do
    local r = raw.sql('NOW()')
    T.ok('onUpdate keeps raw value', schema.timestamp().onUpdate(r)._onUpdate == r)
end
do
    local c = schema.int()
    T.ok('chaining returns the same column', c.notNull() == c and c.unique() == c)
end
T.ok('isColumn true for columns', schema.isColumn(schema.int()))
T.ok('isColumn false for plain tables', not schema.isColumn({}))
T.ok('isColumn false for nil-safe input', not schema.isColumn('x'))

-- ── table definition ────────────────────────────────────────────────────────
local shared = schema.int().notNull()
local a = tablemod.define('a', { id = shared, name = schema.varchar(10) })
local b = tablemod.define('b', { id = shared })

T.eq('table name', 'a', a._tableName)
T.eq('column gets its name', { 'id', 'a' }, { a.id._name, a.id._tableName })
T.ok('columns are cloned per table', a.id ~= b.id and a.id._tableName == 'a' and b.id._tableName == 'b')
T.ok('original column definition is not mutated', shared._name == nil)
T.ok('cloned column keeps its metatable (modifiers still chain)', a.id.notNull() == a.id)
T.eq('_columns are sorted by name', { 'id', 'name' }, { a._columns[1].name, a._columns[2].name })
T.ok('_columnMap lookup', a._columnMap.name == a.name)
T.ok('isTable true', tablemod.isTable(a))
T.ok('isTable false', not tablemod.isTable({}))

do
    local t = tablemod.define('s', { z = schema.timestamp().softDelete(), a = schema.timestamp().softDelete() })
    T.eq('soft delete column is cached deterministically (first by name)', 'a', t._softDeleteCol)
    T.eq('table without softDelete has none', nil, tablemod.define('n', { id = schema.int() })._softDeleteCol)
end

T.eq('non-column entries are ignored', 0, #tablemod.define('x', { junk = 5, other = {} })._columns)

T.ok('raw.sql keeps fragment and params',
    raw.isRaw(raw.sql('a = ?', { 1 })) and raw.sql('a = ?', { 1 })._params[1] == 1)
T.ok('raw.sql defaults params', #raw.sql('NOW()')._params == 0)
T.ok('isRaw false for others', not raw.isRaw({}) and not raw.isRaw('x'))

T.done()
