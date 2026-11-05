local settings=dofile('mod/Scripts/pda_settings.lua')
local model=dofile('mod/Scripts/pda_model.lua')
local function packet(profile)
 return '1 1 2000000000000 9000000 0 1 1 -1 0 0 0 42 1 2 0 0 73 0 720896 - 0\nP 2'..(profile and(' '..profile)or'')..
 '\nB 0 0 0 0 0 0 0 0\nL - - - - - - - -\nM 0 0 0 0 0 0 0 0\nA 0 0 0 0 0 0 0 0\n1 1\n'
end
assert(settings.parse(packet()).audioProfile==0,'Legacy helper state keeps Standard')
for profile=0,2 do
 local state=assert(settings.parse(packet(tostring(profile))));assert(state.audioProfile==profile and state.profile==2 and state.volume==73)
 local page=model.sections({settings=state})[11];local row
 for _,r in ipairs(page.rows)do if r.key=='Профиль звука дрона'then row=r end end
 assert(row and row.kind=='choice'and row.value==({'Стандартный','Лёгкий / высокие обороты','Тяжёлый / низкие обороты'})[profile+1])
 for _,direction in ipairs({-1,1})do local kind,command=row.command(direction);assert(kind=='settings'and command.action=='audioprofile'and command.args[1]==(profile+direction)%3)end
end
for _,bad in ipairs({'3','-1','1.5','0 extra'})do assert(not settings.parse(packet(bad)))end
local files,time={},1
local client=settings.new('audio/',{clock=function()return time end,epoch=function()return 2000000000000 end,
 read=function(path)return files[path]end,write=function(path,text)files[path]=text;return true end})
client:setContext(true,10)
files['audio/pda-settings-state.txt']=packet('2'):gsub('9000000',string.format('%.0f',client.session))
client:update(time);assert(client:request('audioprofile',{0}));assert(not client:request('audioprofile',{3}))
time=1.01;client:update(time);assert(files['audio/pda-settings-request.txt']:match(' 10 audioprofile 0 %d+\n$'))
client:setContext(true,9);assert(not client:request('audioprofile',{1}))
print('PASS old/new helper state and three visible PDA choices roundtrip through actual model command schema')
if arg and arg[1]then
 local f=assert(io.open(arg[1],'rb'));local p=assert(settings.parse(f:read('*a')));f:close()
 assert(p.audioProfile==2 and p.volume==0,'Actual C++ desktop selection appears in Lua state')
 print('PASS actual C++ helper-generated audio state decoded by Lua with mute and profile preserved')
end
