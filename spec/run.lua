-- Runs every spec in its own Lua process. Usage (from the repo root): lua spec/run.lua
local interpreter = arg and arg[-1] or 'lua'
local specs = {
    'spec/schema_spec.lua',
    'spec/operators_spec.lua',
    'spec/dialect_spec.lua',
    'spec/clause_validation_spec.lua',
    'spec/api_spec.lua',
}

local failed = 0
for _, file in ipairs(specs) do
    print('\n== ' .. file)
    local ok = os.execute(('"%s" %s'):format(interpreter, file))
    if ok ~= true and ok ~= 0 then failed = failed + 1 end
end

print(failed == 0 and '\nAll specs passed' or ('\n' .. failed .. ' spec file(s) FAILED'))
os.exit(failed == 0 and 0 or 1)
