local A=dofile('mod/Scripts/action_bindings.lua')
local H=dofile('mod/Scripts/held_actions.lua')
local modes,keys={},{};for i,n in ipairs(H.names)do modes[n]=1;keys[i]=65+i end
for _,name in ipairs({'held-menu','held-new-menu'})do
 local f=assert(io.open(assert(arg[1])..'/'..name..'/steps.txt','rb'));local line,now,epoch=nil,0,0
 local reader=A.new(function()return line end,function()return now end,function()return epoch end);local h=H.new()
 for step in f:lines()do
  local eligible,menu,expected,label,packet=step:match('^(%d)\t(%d)\t(%d)\t([^\t]+)\t(.*)$');assert(packet)
  now=now+.016;line=packet;epoch=assert(A.parse(packet)).epoch/1000
  local result=h:update(reader(),eligible=='1',now,modes,keys,false,menu=='1')
  assert(result.vision==(expected=='1'),'Actual C++ producer→Lua vision mismatch: '..label)
  if menu=='1'then for _,n in ipairs(H.names)do if n~='vision'then assert(not result[n]and not result.pulse[n])end end end
 end
 f:close()
end
print('PASS actual C++ published packets through Lua action reader and held visual-menu reducer')
