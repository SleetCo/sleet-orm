# Changelog

格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/),版本号遵循 [SemVer](https://semver.org/lang/zh-CN/)。
版本号唯一来源: `fxmanifest.lua` 的 `version`。

## [0.2.0]

### Fixed
- 构建 SQL 不再修改 builder (软删除条件、`onUpdate` 之前会污染 `_where` / `_set`, 重复 `toSQL()` 会叠加条件)
- `inArray([])` / `notInArray([])` 不再生成非法的 `IN ()`
- 空的 `and_()` / `or_()` 不再生成 `()`
- 批量 insert 取所有行的列并集, 缺失值用 `DEFAULT`, 不再因 `nil` 造成参数错位
- `limit` / `offset` 校验为非负整数 (防注入); 只有 `offset` 时自动补 `LIMIT`
- `sl.sql()` 的参数在 select 列 / where / insert 值中正确生效
- 软删除对 JOIN 的表同样生效; 软删除 `delete` 不会覆盖已删除行的时间
- `eq(col, nil)` / `ne(col, nil)` 转为 `IS NULL` / `IS NOT NULL`, 其他操作符遇到 nil 直接报错

### Changed (行为变化)
- `orderBy` / `groupBy` 可多次调用累加 (原先后一次覆盖前一次)
- 调试日志默认关闭, 通过 convar `set sleet:debug true` 开启
- 模块环境不再写穿到 `_G`
- 批量 insert 超过 500 行自动分块 (分块之间非原子)

### Added
- `having()`、`distinct()`、`sl.version`

### Performance
- 软删除列在 `table.define` 时缓存; SQL 拼接改为 `table.concat`

## [0.1.1]
- 初始版本
