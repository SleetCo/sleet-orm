local dialect = require 'lib.dialect'
local runner  = require 'lib.runner'
local raw     = require 'lib.raw'

local SelectBuilder = {}
SelectBuilder.__index = SelectBuilder

---@param tbl table 目标表定义
function SelectBuilder:from(tbl)
    self._from = tbl
    return self
end

---@param cond table 条件 AST
function SelectBuilder:where(cond)
    self._where = cond
    return self
end

---@param n integer
function SelectBuilder:limit(n)
    -- 在调用点就校验, 错误堆栈直接指向调用方 (dialect 构建时还会再校验一次)
    self._limit = dialect.checkUInt(n, 'limit')
    return self
end

---@param n integer
function SelectBuilder:offset(n)
    self._offset = dialect.checkUInt(n, 'offset')
    return self
end

---可多次调用以按多列排序
---@param col table 列定义
---@param dir string? 'asc' | 'desc': 默认 'asc'
function SelectBuilder:orderBy(col, dir)
    self._orderBy = self._orderBy or {}
    table.insert(self._orderBy, { col = col, dir = dialect.checkDir(dir) })
    return self
end

---可多次调用以按多列分组
---@param col table 列定义
function SelectBuilder:groupBy(col)
    self._groupBy = self._groupBy or {}
    table.insert(self._groupBy, col)
    return self
end

---@param cond table 条件 AST (配合 groupBy 使用)
function SelectBuilder:having(cond)
    self._having = cond
    return self
end

function SelectBuilder:distinct()
    self._distinct = true
    return self
end

---@param tbl table 要 JOIN 的表定义
---@param on  table ON 条件 AST
function SelectBuilder:leftJoin(tbl, on)
    if not self._joins then self._joins = {} end
    table.insert(self._joins, { type = 'LEFT', tbl = tbl, on = on })
    return self
end

---@param tbl table
---@param on  table
function SelectBuilder:innerJoin(tbl, on)
    if not self._joins then self._joins = {} end
    table.insert(self._joins, { type = 'INNER', tbl = tbl, on = on })
    return self
end

---@param tbl table
---@param on  table
function SelectBuilder:rightJoin(tbl, on)
    if not self._joins then self._joins = {} end
    table.insert(self._joins, { type = 'RIGHT', tbl = tbl, on = on })
    return self
end

function SelectBuilder:withDeleted()
    self._withDeleted = true
    return self
end

---执行查询，返回结果数组
function SelectBuilder:execute()
    assert(self._from, '[Sleet] select():from() must be called')
    local sql, params = dialect.buildSelect(self)
    return runner.run(self, 'query', sql, params)
end

---返回满足条件的行数 (遵循 where / join / 软删除, 忽略 groupBy / orderBy / limit)
---@return integer
function SelectBuilder:count()
    assert(self._from, '[Sleet] select():from() must be called')
    local q = setmetatable({
        _cols        = { raw.sql('COUNT(*)') },
        _from        = self._from,
        _where       = self._where,
        _joins       = self._joins,
        _withDeleted = self._withDeleted,
        _tx          = self._tx,
    }, SelectBuilder)
    local sql, params = dialect.buildSelect(q)
    return tonumber(runner.run(self, 'scalar', sql, params)) or 0
end

---返回 SQL 字符串及参数
function SelectBuilder:toSQL()
    assert(self._from, '[Sleet] select():from() must be called')
    return dialect.buildSelect(self)
end

local M = {}

---@param cols table? 指定返回的列，nil 或 {} 表示 SELECT *
---@param tx function? 事务内的 query 函数
function M.new(cols, tx)
    return setmetatable({ _cols = cols or {}, _tx = tx }, SelectBuilder)
end

return M
