-- One test per operator, via the generated SQL. Run from the repo root: lua spec/operators_spec.lua
package.path = './?.lua;./spec/?.lua;' .. package.path

local T        = require 'helper'
local schema   = require 'lib._schema'
local tablemod = require 'lib.table'
local ops      = require 'lib.operators'
local raw      = require 'lib.raw'
local select_  = require 'lib.select'

local t = tablemod.define('t', { id = schema.int(), n = schema.int(), s = schema.varchar(10) })
local u = tablemod.define('u', { n = schema.int() })

local function where(cond)
    local sql, params = select_.new():from(t):where(cond):toSQL()
    return sql:gsub('^SELECT %* FROM `t` WHERE ', ''), params
end

local function case(label, cond, expectedSql, expectedParams)
    local sql, params = where(cond)
    T.eq(label, { expectedSql, expectedParams }, { sql, params })
end

case('eq',        ops.eq(t.n, 1),        '`t`.`n` = ?',  { 1 })
case('ne',        ops.ne(t.n, 1),        '`t`.`n` != ?', { 1 })
case('gt',        ops.gt(t.n, 1),        '`t`.`n` > ?',  { 1 })
case('gte',       ops.gte(t.n, 1),       '`t`.`n` >= ?', { 1 })
case('lt',        ops.lt(t.n, 1),        '`t`.`n` < ?',  { 1 })
case('lte',       ops.lte(t.n, 1),       '`t`.`n` <= ?', { 1 })
case('like',      ops.like(t.s, 'a%'),   '`t`.`s` LIKE ?', { 'a%' })
case('ilike',     ops.ilike(t.s, 'a%'),  '`t`.`s` LIKE ?', { 'a%' })
case('notLike',   ops.notLike(t.s, 'a%'), '`t`.`s` NOT LIKE ?', { 'a%' })
case('isNull',    ops.isNull(t.s),       '`t`.`s` IS NULL', {})
case('isNotNull', ops.isNotNull(t.s),    '`t`.`s` IS NOT NULL', {})
case('between',   ops.between(t.n, 1, 9), '`t`.`n` BETWEEN ? AND ?', { 1, 9 })
case('inArray',   ops.inArray(t.n, { 1, 2, 3 }),    '`t`.`n` IN (?, ?, ?)', { 1, 2, 3 })
case('notInArray', ops.notInArray(t.n, { 1, 2 }),   '`t`.`n` NOT IN (?, ?)', { 1, 2 })
case('column to column', ops.eq(t.n, u.n),          '`t`.`n` = `u`.`n`', {})
case('and_',      ops.and_(ops.eq(t.n, 1), ops.eq(t.id, 2)), '(`t`.`n` = ? AND `t`.`id` = ?)', { 1, 2 })
case('or_',       ops.or_(ops.eq(t.n, 1), ops.eq(t.id, 2)),  '(`t`.`n` = ? OR `t`.`id` = ?)', { 1, 2 })
case('not_',      ops.not_(ops.eq(t.n, 1)),                  'NOT (`t`.`n` = ?)', { 1 })
case('nested logic keeps param order',
    ops.and_(ops.or_(ops.eq(t.n, 1), ops.eq(t.n, 2)), ops.not_(ops.between(t.id, 5, 6))),
    '((`t`.`n` = ? OR `t`.`n` = ?) AND NOT (`t`.`id` BETWEEN ? AND ?))', { 1, 2, 5, 6 })
case('raw value on the right side', ops.eq(t.n, raw.sql('`t`.`id` + ?', { 4 })), '`t`.`n` = `t`.`id` + ?', { 4 })
case('raw condition is parenthesised', ops.and_(raw.sql('a OR b'), ops.eq(t.n, 1)), '((a OR b) AND `t`.`n` = ?)', { 1 })

-- identifiers are escaped
do
    local weird = tablemod.define('we`ird', { ['co`l'] = schema.int() })
    local sql = select_.new():from(weird):toSQL()
    T.eq('table name backticks are escaped', 'SELECT * FROM `we``ird`', sql)
    local sql2 = select_.new({ weird['co`l'] }):from(weird):toSQL()
    T.eq('column name backticks are escaped', 'SELECT `we``ird`.`co``l` FROM `we``ird`', sql2)
end

T.done()
