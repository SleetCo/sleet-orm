-- 统一执行入口: 普通执行走 MySQL.<kind>.await, 事务内走 startTransaction 提供的 query 函数
local M = {}

---@param b table builder (若带有 _tx 则在事务内执行)
---@param kind string 'query' | 'insert' | 'update' | 'scalar'
function M.run(b, kind, sql, params)
    local tx = b._tx
    if not tx then
        return MySQL[kind].await(sql, params)
    end

    -- 事务内的 query 返回原始结果, 这里归一化为与 await 版本一致的返回值
    local res = tx(sql, params)
    if kind == 'insert' then
        return type(res) == 'table' and res.insertId or res
    elseif kind == 'update' then
        return type(res) == 'table' and res.affectedRows or res
    elseif kind == 'scalar' then
        local row = type(res) == 'table' and res[1] or nil
        if type(row) == 'table' then return select(2, next(row)) end
        return row
    end
    return res
end

return M
