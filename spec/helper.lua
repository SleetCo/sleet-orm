-- Tiny dependency-free test helper shared by the specs.
local H = { passed = 0, failed = 0 }

local function show(v)
    if type(v) ~= 'table' then return tostring(v) end
    local t = {}
    for i, x in ipairs(v) do t[i] = show(x) end
    return '{' .. table.concat(t, ', ') .. '}'
end

local function equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= 'table' then return a == b end
    if #a ~= #b then return false end
    for i = 1, #a do if not equal(a[i], b[i]) then return false end end
    return true
end

local function report(ok, label, detail)
    if ok then
        H.passed = H.passed + 1
        print('ok - ' .. label)
    else
        H.failed = H.failed + 1
        print('not ok - ' .. label .. (detail and ('\n  ' .. detail) or ''))
    end
end

---@param label string
---@param expected any
---@param actual any
function H.eq(label, expected, actual)
    report(equal(expected, actual), label,
        ('expected: %s\n  got:      %s'):format(show(expected), show(actual)))
end

---@param label string
---@param fn function
---@param pattern string? error message must contain this (plain text)
function H.throws(label, fn, pattern)
    local ok, err = pcall(fn)
    if ok then return report(false, label, 'expected an error, none raised') end
    if pattern and not tostring(err):find(pattern, 1, true) then
        return report(false, label, ('error "%s" does not contain "%s"'):format(tostring(err), pattern))
    end
    report(true, label)
end

function H.ok(label, cond, detail)
    report(cond and true or false, label, detail)
end

function H.done()
    print(('\n%d passed, %d failed'):format(H.passed, H.failed))
    os.exit(H.failed == 0 and 0 or 1)
end

return H
