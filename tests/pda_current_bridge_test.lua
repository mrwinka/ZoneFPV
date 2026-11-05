-- Consume actual current-profile C++ IPC plus the user's persisted failure.
-- The C++ geometry values are private test bindings, not live widget pixels.
local geometry=dofile('mod/Scripts/pda_geometry.lua')
local function text(path)local f=assert(io.open(path,'rb'));local s=f:read('*a');f:close();return s end
local prior=text(assert(arg[1]));local actual=text(assert(arg[2]))
local rejected,reason=geometry.parse(prior,248)
assert(not rejected and reason=='native_2','User snapshot must be diagnosed as profile rejection, not pointer/DPI math')
local parsed=assert(geometry.parse(actual,248))
assert(parsed.width==400 and parsed.height==200 and parsed.x==100 and parsed.y==50)
assert(parsed.x/parsed.width==.25 and parsed.y/parsed.height==.25,'Native local transform must remain scalar-correct through Lua IPC')
assert(not geometry.parse(actual,249),'A current-profile success cannot acknowledge a different request')
print('PASS persisted Shipping code2 diagnosis and actual current-profile C++ coordinate IPC through Lua parser; token isolation retained')
