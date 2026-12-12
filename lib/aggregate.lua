-- 聚合函数 / 表达式辅助, 全部返回 RawSQL, 可用于 select 列、having、upsert 等
local raw     = require 'lib.raw'
local dialect = require 'lib.dialect'

local M = {}

local function agg(fn)
    ---@param col table? 列定义 (count 省略时为 COUNT(*))
    ---@param alias string? 结果列别名
    return function(col, alias)
        local inner = col == nil and '*' or dialect.colRef(col)
        local frag = fn .. '(' .. inner .. ')'
        if alias then frag = frag .. ' AS ' .. dialect.q(alias) end
        return raw.sql(frag)
    end
end

M.count = agg('COUNT')
M.sum   = agg('SUM')
M.avg   = agg('AVG')
M.min   = agg('MIN')
M.max   = agg('MAX')

---Upsert 时引用"本应插入的值": VALUES(`col`)
---@param col table 列定义
function M.excluded(col)
    return raw.sql('VALUES(' .. dialect.q(col._name) .. ')')
end

return M
