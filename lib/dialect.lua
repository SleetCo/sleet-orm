local raw = require 'lib.raw'

local M = {}

-- 批量插入时每条语句最多的行数 (避免超出 max_allowed_packet / 65535 占位符上限)
M.INSERT_CHUNK = 500

-- 标识符加反引号
local function q(name)
    return '`' .. tostring(name):gsub('`', '``') .. '`'
end

M.q = q

local function push(params, v)
    params[#params + 1] = v
end

-- 展开 RawSQL: 参数按顺序追加, 返回 SQL 片段
local function expandRaw(r, params)
    for _, p in ipairs(r._params or {}) do push(params, p) end
    return r._fragment
end

-- 将列定义或 RawSQL 转换为 SQL 片段
local function colRef(col, params)
    if raw.isRaw(col) then
        return params and expandRaw(col, params) or col._fragment
    end
    if type(col) == 'table' then
        if col._tableName and col._name then
            return q(col._tableName) .. '.' .. q(col._name)
        elseif col._name then
            return q(col._name)
        end
    end
    -- 兜底: 作为标识符处理并转义, 防止直接拼接恶意 SQL
    return q(col)
end

M.colRef = colRef

local function isColumnDef(v)
    return type(v) == 'table' and v._tableName ~= nil and v._name ~= nil
end

local function getSortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end

-- 校验 LIMIT / OFFSET: 必须是非负整数 (数字字符串也拒绝), 避免字符串拼接注入
-- LIMIT / OFFSET 无法使用占位符, 只能拼接, 所以必须在入口处证明它是整数
function M.checkUInt(v, what, level)
    if type(v) ~= 'number' or v ~= v or v < 0 or v ~= math.floor(v) or v == math.huge then
        error(('[Sleet] %s must be a non-negative integer, got: %s'):format(what, tostring(v)), (level or 1) + 1)
    end
    return v
end

-- 校验排序方向: 白名单 asc / desc, 返回大写形式
function M.checkDir(dir, level)
    local d = tostring(dir == nil and 'asc' or dir):lower()
    if d ~= 'asc' and d ~= 'desc' then
        error(("[Sleet] orderBy direction must be 'asc' or 'desc', got: %s"):format(tostring(dir)), (level or 1) + 1)
    end
    return d
end

local function toUInt(v, what)
    return ('%d'):format(M.checkUInt(v, what, 3))
end

-- 递归构建 WHERE 条件, 参数按出现顺序追加到 params
local function buildCond(cond, params)
    if not cond then return nil end

    if raw.isRaw(cond) then
        return '(' .. expandRaw(cond, params) .. ')'
    end

    local kind = cond._kind

    if kind == 'op' then
        local val = cond._val
        if isColumnDef(val) then -- 列对列比较
            return colRef(cond._col) .. ' ' .. cond._op .. ' ' .. colRef(val)
        end
        if raw.isRaw(val) then
            return colRef(cond._col) .. ' ' .. cond._op .. ' ' .. expandRaw(val, params)
        end
        if val == nil then
            -- nil 无法作为参数传递 (会导致参数错位), 仅 =/!= 有明确语义
            if cond._op == '=' then return colRef(cond._col) .. ' IS NULL' end
            if cond._op == '!=' then return colRef(cond._col) .. ' IS NOT NULL' end
            error(('[Sleet] operator "%s" received nil value'):format(cond._op), 2)
        end
        push(params, val)
        return colRef(cond._col) .. ' ' .. cond._op .. ' ?'

    elseif kind == 'is_null' then
        return colRef(cond._col) .. ' IS NULL'

    elseif kind == 'is_not_null' then
        return colRef(cond._col) .. ' IS NOT NULL'

    elseif kind == 'in' or kind == 'not_in' then
        local vals = cond._vals
        if #vals == 0 then
            -- IN () 是非法 SQL: 空集合 IN 恒假, NOT IN 恒真
            return kind == 'in' and '1 = 0' or '1 = 1'
        end
        local ph = {}
        for i, v in ipairs(vals) do
            push(params, v)
            ph[i] = '?'
        end
        local keyword = kind == 'in' and 'IN' or 'NOT IN'
        return colRef(cond._col) .. ' ' .. keyword .. ' (' .. table.concat(ph, ', ') .. ')'

    elseif kind == 'between' then
        push(params, cond._a)
        push(params, cond._b)
        return colRef(cond._col) .. ' BETWEEN ? AND ?'

    elseif kind == 'and' or kind == 'or' then
        local parts = {}
        for _, c in ipairs(cond._conditions) do
            local s = buildCond(c, params)
            if s then parts[#parts + 1] = s end
        end
        if #parts == 0 then
            -- 空 AND 恒真, 空 OR 恒假
            return kind == 'and' and '1 = 1' or '1 = 0'
        end
        return '(' .. table.concat(parts, kind == 'and' and ' AND ' or ' OR ') .. ')'

    elseif kind == 'not' then
        local inner = buildCond(cond._condition, params)
        return inner and ('NOT (' .. inner .. ')') or nil
    end

    return nil
end

-- 表的软删除列名 (在 table.define 时已缓存)
local function softDeleteCol(tbl)
    return tbl and tbl._softDeleteCol
end

local function softDeleteSql(tbl)
    local name = softDeleteCol(tbl)
    return name and (colRef(tbl[name]) .. ' IS NULL') or nil
end

-- 将 WHERE 子句与额外条件合并
local function whereClause(cond, extra, params)
    local parts = {}
    local w = buildCond(cond, params)
    if w then parts[#parts + 1] = w end
    if extra then parts[#parts + 1] = extra end
    if #parts == 0 then return '' end
    return ' WHERE ' .. table.concat(parts, ' AND ')
end

local function orderDir(dir)
    return M.checkDir(dir, 3):upper()
end

-- ─────────────────────────────────────────────────────────────────────────────

function M.buildSelect(b)
    local params = {}
    local out = {}

    -- 列
    local cols = {}
    if not b._cols or #b._cols == 0 then
        cols[1] = '*'
    else
        for i, col in ipairs(b._cols) do cols[i] = colRef(col, params) end
    end
    out[#out + 1] = 'SELECT ' .. (b._distinct and 'DISTINCT ' or '') .. table.concat(cols, ', ')
    out[#out + 1] = 'FROM ' .. q(b._from._tableName)

    -- JOIN (被 JOIN 表的软删除条件放进 ON, 对 LEFT JOIN 也保持语义正确)
    for _, j in ipairs(b._joins or {}) do
        local on = buildCond(j.on, params)
        assert(on, '[Sleet] join requires an ON condition')
        local sd = not b._withDeleted and softDeleteSql(j.tbl)
        if sd then on = '(' .. on .. ') AND ' .. sd end
        out[#out + 1] = j.type .. ' JOIN ' .. q(j.tbl._tableName) .. ' ON ' .. on
    end

    -- WHERE (不修改 builder, 同一个 builder 可重复构建)
    local extra = (not b._withDeleted) and softDeleteSql(b._from) or nil
    local where = whereClause(b._where, extra, params)
    if where ~= '' then out[#out + 1] = where:sub(2) end

    if b._groupBy and #b._groupBy > 0 then
        local g = {}
        for i, col in ipairs(b._groupBy) do g[i] = colRef(col, params) end
        out[#out + 1] = 'GROUP BY ' .. table.concat(g, ', ')
    end

    if b._having then
        local h = buildCond(b._having, params)
        if h then out[#out + 1] = 'HAVING ' .. h end
    end

    if b._orderBy and #b._orderBy > 0 then
        local o = {}
        for i, item in ipairs(b._orderBy) do
            o[i] = colRef(item.col, params) .. ' ' .. orderDir(item.dir)
        end
        out[#out + 1] = 'ORDER BY ' .. table.concat(o, ', ')
    end

    if b._limit  ~= nil then out[#out + 1] = 'LIMIT '  .. toUInt(b._limit,  'limit')  end
    if b._offset ~= nil then
        -- MySQL 不允许没有 LIMIT 的 OFFSET
        if b._limit == nil then out[#out + 1] = 'LIMIT 18446744073709551615' end
        out[#out + 1] = 'OFFSET ' .. toUInt(b._offset, 'offset')
    end

    return table.concat(out, ' '), params
end

local assignments -- 前向声明: buildInsert (upsert) 先于其定义被编译

-- 将 values 统一为行数组
function M.insertRows(b)
    local v = b._values
    assert(type(v) == 'table', '[Sleet] insert():values() expects a table')
    local rows = (v[1] ~= nil) and v or { v }
    assert(#rows > 0 and next(rows[1]) ~= nil, '[Sleet] insert():values() is empty')
    return rows
end

-- rows 可选: 传入时只构建这部分行 (用于分块)
function M.buildInsert(b, rows)
    rows = rows or M.insertRows(b)
    local params = {}

    -- 所有行的列取并集, 缺失的值使用 DEFAULT, 避免 nil 导致参数错位
    local keySet = {}
    for _, row in ipairs(rows) do
        for k in pairs(row) do keySet[k] = true end
    end
    local keys = getSortedKeys(keySet)

    local cols = {}
    for i, k in ipairs(keys) do cols[i] = q(k) end

    local tuples = {}
    for r, row in ipairs(rows) do
        local ph = {}
        for i, k in ipairs(keys) do
            local v = row[k]
            if v == nil then
                ph[i] = 'DEFAULT'
            elseif raw.isRaw(v) then
                ph[i] = expandRaw(v, params)
            else
                ph[i] = '?'
                push(params, v)
            end
        end
        tuples[r] = '(' .. table.concat(ph, ', ') .. ')'
    end

    local sql = 'INSERT ' .. (b._ignore and 'IGNORE ' or '') .. 'INTO ' .. q(b._table._tableName)
        .. ' (' .. table.concat(cols, ', ') .. ') VALUES ' .. table.concat(tuples, ', ')

    -- upsert: ON DUPLICATE KEY UPDATE (参数在 VALUES 之后, 顺序与 SQL 一致)
    if b._onDup then
        sql = sql .. ' ON DUPLICATE KEY UPDATE ' .. assignments(b._table, b._onDup, params)
    end
    return sql, params
end

-- 构建 `col = ?` 赋值列表 (合并 onUpdate 字段, 不污染调用方传入的表)
function assignments(tbl, set, params)
    local merged = {}
    for k, v in pairs(set or {}) do merged[k] = v end
    for k, col in pairs(tbl._columnMap or {}) do
        if col._onUpdate ~= nil and merged[k] == nil then merged[k] = col._onUpdate end
    end

    local keys = getSortedKeys(merged)
    assert(#keys > 0, '[Sleet] set() is empty')

    local sets = {}
    for i, k in ipairs(keys) do
        local v = merged[k]
        if raw.isRaw(v) then
            sets[i] = q(k) .. ' = ' .. expandRaw(v, params)
        else
            sets[i] = q(k) .. ' = ?'
            push(params, v)
        end
    end
    return table.concat(sets, ', ')
end

local function updateSql(tbl, set, where, extra)
    local params = {}
    local sets = assignments(tbl, set, params)
    local sql = 'UPDATE ' .. q(tbl._tableName) .. ' SET ' .. sets
        .. whereClause(where, extra, params)
    return sql, params
end

function M.buildUpdate(b)
    return updateSql(b._table, b._set, b._where)
end

function M.buildDelete(b)
    local sd = softDeleteCol(b._table)

    -- 软删除: 改写为 UPDATE, 且跳过已删除的行 (不会覆盖原删除时间)
    if sd then
        return updateSql(b._table, { [sd] = raw.sql('NOW()') }, b._where, softDeleteSql(b._table))
    end

    local params = {}
    local sql = 'DELETE FROM ' .. q(b._table._tableName) .. whereClause(b._where, nil, params)
    return sql, params
end

return M
