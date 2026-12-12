local dialect = require 'lib.dialect'
local runner  = require 'lib.runner'

local UpdateBuilder = {}
UpdateBuilder.__index = UpdateBuilder

---@param data table key-value 对, key: 列名
function UpdateBuilder:set(data)
    self._set = data
    return self
end

---@param cond table 条件 AST
function UpdateBuilder:where(cond)
    self._where = cond
    return self
end

---执行更新，返回受影响行数
function UpdateBuilder:execute()
    assert(self._set, '[Sleet] update():set() must be called before execute()')
    local sql, params = dialect.buildUpdate(self)
    return runner.run(self, 'update', sql, params)
end

---返回 SQL 字符串及参数
function UpdateBuilder:toSQL()
    assert(self._set, '[Sleet] update():set() must be called before toSQL()')
    return dialect.buildUpdate(self)
end

local M = {}

---@param tbl table 目标表定义
---@param tx function? 事务内的 query 函数
function M.new(tbl, tx)
    return setmetatable({ _table = tbl, _tx = tx }, UpdateBuilder)
end

return M
