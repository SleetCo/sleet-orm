# Changelog

格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/),版本号遵循 [SemVer](https://semver.org/lang/zh-CN/)。
版本号唯一来源: `fxmanifest.lua` 的 `version`。

开发流程: 改动先写进 `[Unreleased]`, 发版时把它改成具体版本号并新建一个空的 `[Unreleased]`。

## [Unreleased]

### Added
- 单元测试补全 (`spec/schema_spec.lua`、`operators_spec.lua`、`api_spec.lua`, 共 199 个断言), `lua spec/run.lua` 一键运行
- GitHub Actions: push / PR 自动跑测试; 推送 tag 时校验与 `fxmanifest.lua` 版本一致且 CHANGELOG 有对应条目

## [0.3.1]

### Fixed
- **`onDuplicateKeyUpdate` (upsert) 在 0.3.0 中会直接报错** (`attempt to call a nil value (global 'assignments')`), 已修复。0.3.0 的使用者请升级
- `limit` / `offset` 在调用点就校验: 只接受非负整数, 数字字符串 (如 `'10'`) 现在也会被拒绝, 避免经由字符串拼接注入。来自 PR #3 (感谢 @KROKODLL)
- `orderBy` 方向在调用点就校验 (仅允许 `asc` / `desc`, 不区分大小写), 非法值立即报错

### Added
- 单元测试 `spec/`: `clause_validation_spec.lua` (PR #3) 与 `dialect_spec.lua` (SQL 生成, 无需数据库), 运行: `lua spec/dialect_spec.lua`

## [0.3.0]

### Added
- 事务: `db.transaction(fn)` 交互式事务 (回调内用 `tx`, 返回 `false` 或抛错即回滚) 和 `db.batch({ ... })` 原子批量提交
- Upsert: `insert().onDuplicateKeyUpdate({ ... })`、`insert().ignore()`、`sl.excluded(col)`
- 计数与聚合: `select().count()`、`sl.count / sum / avg / min / max(col, alias?)`
- Cursor 规则与技能: `.cursor/rules/sleet-orm.mdc`、`.cursor/skills/sleet-orm/SKILL.md`
- LuaLS 注解补充了新 API

### Fixed
- 链式调用的包装层丢失多返回值, `toSQL()` 只能拿到 SQL 而拿不到 `params`

### Changed
- README 移除已停用的文档站链接, 补充事务 / upsert / count / 版本管理说明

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
