local modes=dofile('mod/Scripts/vision_modes.lua')
local settings=dofile('mod/Scripts/vision_settings.lua')
local function read(path)local f=assert(io.open(path,'rb'));local text=f:read('*a');f:close();return text end
-- The desktop combo must emit the stable sensor ID, not its now-smaller row
-- index. This compares the two real menu consumers against saved selections.
local cpp=read('src/weather_menu.h')
local ids={};for id in assert(cpp:match('publicVisionIds%[%]={([^}]+)}')):gmatch('%d+')do ids[#ids+1]=tonumber(id)end
assert(#ids==#modes.publicIds)
local seen={}
for row,id in ipairs(ids)do
    assert(id==modes.publicIds[row]and not seen[id]);seen[id]=true
    assert(modes.valid(id)and modes.normalize(id)==id)
    assert(modes.nextPublic(id,1)==ids[row%#ids+1])
    assert(modes.nextPublic(id,-1)==ids[(row-2)%#ids+1])
    if id~=0 and id~=1 then assert(modes.needsTargets(id))end
end
assert(not seen[2]and not seen[10]and not seen[12]and not seen[15])
assert(cpp:find('std::to_string(publicVisionIds[choice])',1,true))
print('PASS public desktop/PDA catalog stable-ID parity and forward/back cycling')

local rawOpen=io.open
for old=0,15 do
    local stored=tostring(old)..'\n';local writes=0
    io.open=function(path,mode)
        assert(path=='mock/vision-settings.txt')
        return{read=function()return stored end,write=function(_,text)writes=writes+1;stored=text;return true end,close=function()return true end}
    end
    local expected=(old==2 or old==10 or old==12)and 1 or old==15 and 3 or old
    assert(settings.load('mock/')==expected and writes==0 and stored==old..'\n','loading legacy selection must not rewrite user files')
    local ok,value=settings.save('mock/',tostring(old));assert(ok and value==expected and stored==expected..'\n')
end
io.open=rawOpen
print('PASS all sixteen legacy sensor selections migrate through actual settings without load-time writes')
