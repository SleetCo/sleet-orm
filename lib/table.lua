local schema = require 'lib._schema'

local TableMeta          = {}
TableMeta.__index        = TableMeta
TableMeta._sleetTable    = true

local M = {}

---定义一张数据库表
---@param name    string 表名
---@param columns table  列定义 map, key 为列名
---@return table
function M.define(name, columns)
    local tbl = setmetatable({
        _tableName = name,
        _columns   = {},
        _columnMap = {},
    }, TableMeta)

    -- 排序后遍历, 保证 _columns 顺序和软删除列的选择是确定的
    local names = {}
    for colName in pairs(columns) do names[#names + 1] = colName end
    table.sort(names)

    for _, colName in ipairs(names) do
        local colDef = columns[colName]
        if schema.isColumn(colDef) then
            local clonedCol = {}
            for k, v in pairs(colDef) do clonedCol[k] = v end
            setmetatable(clonedCol, getmetatable(colDef))

            clonedCol._name      = colName
            clonedCol._tableName = name

            tbl[colName] = clonedCol
            tbl._columnMap[colName] = clonedCol
            table.insert(tbl._columns, { name = colName, def = clonedCol })

            -- 缓存软删除列, 避免每次构建 SQL 都遍历整张表
            if clonedCol._isSoftDelete and not tbl._softDeleteCol then
                tbl._softDeleteCol = colName
            end
        end
    end

    return tbl
end

function M.isTable(val)
    local mt = getmetatable(val)
    return mt ~= nil and mt._sleetTable == true
end

return M
