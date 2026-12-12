-- Regression tests for SQL injection via LIMIT / OFFSET / ORDER BY direction.
--
-- These three clauses cannot be bound as placeholders, so their values are
-- concatenated into the query string. They are validated at the builder
-- boundary; these tests pin that down.
--
-- Run: lua spec/clause_validation_spec.lua

package.path = './?.lua;' .. package.path

local select_ = require 'lib.select'
local ops     = require 'lib.operators'

local users   = { _tableName = 'users' }
local idCol   = { _tableName = 'users', _name = 'id' }
local nameCol = { _tableName = 'users', _name = 'name' }

local passed, failed = 0, 0

local function rejects(label, fn)
    if pcall(fn) then
        failed = failed + 1
        print(('not ok - %s (accepted, expected rejection)'):format(label))
    else
        passed = passed + 1
        print(('ok - %s'):format(label))
    end
end

local function accepts(label, expected, fn)
    local ok, sql = pcall(fn)
    if ok and sql == expected then
        passed = passed + 1
        print(('ok - %s'):format(label))
    else
        failed = failed + 1
        print(('not ok - %s\n  expected: %s\n  got:      %s'):format(label, expected, tostring(sql)))
    end
end

-- Injection attempts
rejects('limit rejects a UNION payload', function()
    select_.new():from(users):limit('1 UNION SELECT identifier, license FROM users -- '):toSQL()
end)

rejects('offset rejects a stacked statement', function()
    select_.new():from(users):limit(1):offset('0; DROP TABLE users; -- '):toSQL()
end)

rejects('orderBy rejects a subquery in the direction', function()
    select_.new():from(users):orderBy(nameCol, 'ASC, (SELECT license FROM users LIMIT 1)'):toSQL()
end)

-- Type discipline
rejects('limit rejects a negative value', function()
    select_.new():from(users):limit(-1):toSQL()
end)

rejects('limit rejects a float', function()
    select_.new():from(users):limit(2.5):toSQL()
end)

rejects('limit rejects a numeric string', function()
    select_.new():from(users):limit('10'):toSQL()
end)

-- Legitimate usage must be untouched
accepts('limit accepts an integer',
    'SELECT * FROM `users` WHERE `users`.`id` = ? LIMIT 10',
    function() return (select_.new():from(users):where(ops.eq(idCol, 1)):limit(10):toSQL()) end)

accepts('limit accepts zero',
    'SELECT * FROM `users` LIMIT 0',
    function() return (select_.new():from(users):limit(0):toSQL()) end)

accepts('offset accepts an integer',
    'SELECT * FROM `users` LIMIT 10 OFFSET 20',
    function() return (select_.new():from(users):limit(10):offset(20):toSQL()) end)

accepts('orderBy accepts asc',
    'SELECT * FROM `users` ORDER BY `users`.`name` ASC',
    function() return (select_.new():from(users):orderBy(nameCol, 'asc'):toSQL()) end)

accepts('orderBy accepts DESC case-insensitively',
    'SELECT * FROM `users` ORDER BY `users`.`name` DESC',
    function() return (select_.new():from(users):orderBy(nameCol, 'DESC'):toSQL()) end)

accepts('orderBy defaults to ASC',
    'SELECT * FROM `users` ORDER BY `users`.`name` ASC',
    function() return (select_.new():from(users):orderBy(nameCol):toSQL()) end)

print(('\n%d passed, %d failed'):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
