-- Real action reader + held-action reducer. Packets model the producer's
-- inactive owned-menu channel, not synthetic Lua pressed edges.
local H=dofile(arg[1]or'mod/Scripts/held_actions.lua')
local A=dofile('mod/Scripts/action_bindings.lua')
local modes,keys={},{}
for i,name in ipairs(H.names)do modes[name]=1;keys[i]=65+i end
local groups=0
local function fixture()
 local now,line,seq=0,nil,0
 local read=A.new(function()return line end,function()return now end,function()return 1700000000+now end)
 local guard=H.new()
 local function tick(mask,focused,allowed,menu,dt,freeze)
  now=now+(dt or.016)
  if not freeze then
   seq=seq+1
   line=string.format('5 %d %d %d 0 0 0 0 0 0 0 0 %d %d\n',seq,math.floor((1700000000+now)*1000),focused and 1 or 0,mask,seq)
  end
  return guard:update(read(),allowed,now,modes,keys,false,menu)
 end
 local function prime()
  tick(0,true,true,false);tick(0,true,true,false)
  assert(tick(128,true,true,false).pressed.vision)
 end
 return tick,prime,guard
end
local function test(name,fn)
 if not arg[2]or arg[2]==name then fn();groups=groups+1;print('PASS '..name)end
end
test('owned-f6-hold-release-close',function()
 local tick,prime=fixture();prime()
 for _=1,20 do
  local p=tick(128,false,false,true)
  assert(p.vision and not p.pressed.vision and not p.released.vision,'Fresh existing physical vision hold must survive owned F6')
  for _,name in ipairs(H.names)do if name~='vision'then assert(not p[name]and not p.pulse[name])end end
 end
 assert(tick(128,true,true,false).vision,'Closing F6 while still held must not flash the visual effect off')
 assert(tick(0,true,true,false).released.vision,'Physical release after F6 must release immediately')
 assert(tick(128,true,true,false).pressed.vision,'Only a later eligible new press may reactivate')
end)
test('menu-new-press-never-arms',function()
 local tick=fixture();tick(0,true,true,false);tick(0,true,true,false)
 for _=1,4 do assert(not tick(128,false,false,true).vision,'A new press inside F6 cannot arm vision')end
 for _=1,2 do assert(not tick(128,true,true,false).vision,'Held menu press must not replay when F6 closes')end
 tick(0,true,true,false);assert(tick(128,true,true,false).pressed.vision)
end)
test('release-stale-restart-context',function()
 local tick,prime,guard=fixture();prime();assert(tick(128,false,false,true).vision)
 assert(tick(0,false,false,true).released.vision,'Fresh release in F6 must end the hold')
 assert(not tick(128,false,false,true).vision,'A second press in F6 must remain blocked')
 tick,prime,guard=fixture();prime();assert(tick(128,false,false,true).vision)
 assert(tick(128,false,false,true,.251,true).released.vision,'Expired source must terminate menu continuity')
 assert(not tick(128,false,false,true).vision,'A newly fresh held packet cannot revive expired continuity')
 assert(not tick(128,true,true,false).vision);tick(0,true,true,false);assert(tick(128,true,true,false).pressed.vision)
 guard:clear();assert(not tick(128,false,false,true).vision,'Session clear must revoke menu continuity')
end)
test('source-loss-and-binding-revocation',function()
 local tick,prime=fixture();prime();assert(tick(128,false,false,true).vision)
 assert(tick(0,false,false,false).released.vision,'Producer loss of foreground physical source must release')
 assert(not tick(128,true,true,false).vision,'Focus return held switch must wait for release')
 tick(0,true,true,false);assert(tick(128,true,true,false).vision)
 modes.vision=0;assert(tick(128,false,false,true).released.vision);modes.vision=1
 assert(not tick(128,false,false,true).vision);tick(0,true,true,false);tick(0,true,true,false)
 assert(tick(128,true,true,false).vision);keys[8]=0
 assert(tick(128,false,false,true).released.vision);keys[8]=73
end)
print('PASS '..groups..' held visual-menu groups')
