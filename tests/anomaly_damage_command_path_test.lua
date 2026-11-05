local function read(path)local f=assert(io.open(path,'rb'));local text=f:read('*a');f:close();return text end
local environment=arg[1]and assert(load(read(arg[1]),'@mod/Scripts/environment.lua','t',_ENV))()or dofile('mod/Scripts/environment.lua')
local scalar=dofile('mod/Scripts/anomaly_damage_settings.lua')
local cpp=read('src/weather_menu.h')
local prefix=assert(cpp:match('item%->id==199%)send%("([^"]+)"'))
local source=assert(read('mod/Scripts/main.lua'):match('(    local anomalyDamage=command:match.-)%s*local flashlight=command:match'))
local stored,refreshes=nil,0
local options={anomalyDamageMultiplier=1}
local execute=assert(load('return function(command)\n'..source..'\nreturn false end','@actual-main-anomaly-command','t',{
 anomalyDamageSettings=scalar,root='mock/',experiments=options,refreshObservationOptions=function()refreshes=refreshes+1 end}))()
local rawOpen=io.open
io.open=function(path,mode)
 assert(path=='mock/anomaly-damage-settings.txt'and mode=='w')
 return{write=function(_,value)stored=value;return true end,close=function()return true end}
end
for index,value in ipairs({0,1.25,5})do
 local id,command=environment.parse(tostring(index)..' '..prefix..string.format('%.6f',value))
 assert(id==tostring(index)and command,'F6 anomaly slider command must survive the real environment allowlist')
 assert(execute(command)and options.anomalyDamageMultiplier==value and stored==string.format('%.6f\n',value))
end
io.open=rawOpen
assert(refreshes==3)
print('PASS actual F6 prefix -> environment allowlist -> main scalar command -> bounded settings save, 0/1.25/5')
