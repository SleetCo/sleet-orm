package.path = './?.lua;' .. package.path
local select_ = require 'lib.select'
local ops     = require 'lib.operators'

local users = { _tableName = 'users' }
local idCol = { _tableName = 'users', _name = 'id' }
local nameCol = { _tableName = 'users', _name = 'name' }

print('--- 1. LIMIT ---')
local sql = select_.new():from(users):where(ops.eq(idCol, 1))
    :limit("1 UNION SELECT identifier, license FROM users -- "):toSQL()
print('  ' .. sql)

print('--- 2. OFFSET ---')
sql = select_.new():from(users):where(ops.eq(idCol, 1))
    :limit(1):offset("0; DROP TABLE users; -- "):toSQL()
print('  ' .. sql)

print('--- 3. ORDER BY direction ---')
sql = select_.new():from(users):where(ops.eq(idCol, 1))
    :orderBy(nameCol, "ASC, (SELECT license FROM users LIMIT 1)"):toSQL()
print('  ' .. sql)

print('--- temoin : usage normal ---')
sql = select_.new():from(users):where(ops.eq(idCol, 1)):orderBy(nameCol, 'desc'):limit(10):toSQL()
print('  ' .. sql)
