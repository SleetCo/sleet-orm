local dialect = require 'lib.dialect'
local runner  = require 'lib.runner'

local DeleteBuilder = {}
DeleteBuilder.__index = DeleteBuilder

---@param cond table 条件 AST
function DeleteBuilder:where(cond)
    self._where = cond
    return self
end

-- 允许没有where的删除
function DeleteBuilder:all()
    self._allowAll = true
    return self
end

---执行删除, 返回受影响行数
function DeleteBuilder:execute()
    if not self._where and not self._allowAll then
        error("[Sleet] Dangerous Operation: delete() without where() is blocked. Use all() to confirm.")
    end
    local sql, params = dialect.buildDelete(self)
    return runner.run(self, 'update', sql, params)
end

---返回 SQL 字符串及参数, 不执行（调试用）
function DeleteBuilder:toSQL()
    return dialect.buildDelete(self)
end

local M = {}

---@param tbl table 目标表定义
---@param tx function? 事务内的 query 函数
function M.new(tbl, tx)
    return setmetatable({ _table = tbl, _tx = tx }, DeleteBuilder)
end

return M
