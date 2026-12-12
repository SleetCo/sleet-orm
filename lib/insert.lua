local dialect = require 'lib.dialect'
local runner  = require 'lib.runner'

local InsertBuilder = {}
InsertBuilder.__index = InsertBuilder

---@param data table 键值对(单行) 或 键值对数组(批量)
function InsertBuilder:values(data)
    self._values = data
    return self
end

---Upsert: 主键 / 唯一键冲突时改为更新 (ON DUPLICATE KEY UPDATE)
---值可以是普通值, 也可以是 sl.sql() / sl.excluded(col)
---@param set table key-value 对, key: 列名
function InsertBuilder:onDuplicateKeyUpdate(set)
    self._onDup = set
    return self
end

---冲突时忽略这一行 (INSERT IGNORE)
function InsertBuilder:ignore()
    self._ignore = true
    return self
end

---执行插入, 返回(第一行的)新行 ID: insertId
---批量行数超过 dialect.INSERT_CHUNK 时自动分块执行 (注意: 分块之间不是原子的, 需要原子性请放进 db.transaction)
function InsertBuilder:execute()
    assert(self._values, '[Sleet] insert():values() must be called before execute()')
    local rows  = dialect.insertRows(self)
    local chunk = dialect.INSERT_CHUNK
    local firstId

    for i = 1, #rows, chunk do
        local slice = table.move(rows, i, math.min(i + chunk - 1, #rows), 1, {})
        local sql, params = dialect.buildInsert(self, slice)
        local id = runner.run(self, 'insert', sql, params)
        if firstId == nil then firstId = id end
    end
    return firstId
end

---返回 SQL 字符串及参数 (不分块)
function InsertBuilder:toSQL()
    assert(self._values, '[Sleet] insert():values() must be called before toSQL()')
    return dialect.buildInsert(self)
end

local M = {}

---@param tbl table 目标表定义
---@param tx function? 事务内的 query 函数
function M.new(tbl, tx)
    return setmetatable({ _table = tbl, _tx = tx }, InsertBuilder)
end

return M
