-- Actual PDA model/menu/settings client with the existing UMG adapter fixture.
-- In-memory owner/state/request files only; no native helper or game writes.
local f=assert(io.open('tests/pda_menu_test.lua','rb'));local source=f:read('*a');f:close()
local prefix=assert(source:match('^(.-)local menu=setup%(%)'))
local fixture=assert(load(prefix..[[
return {setup=setup,snapshot=function()return snapshot end,pc=function()return pc end,
 logs=logs,methods=methods}
]],'@tests/pda_menu_test.lua:fixture'))()
local settings=dofile('mod/Scripts/pda_settings.lua')
local profiles=dofile('mod/Scripts/aircraft_profiles.lua')
local now,epoch,seq=1,1700000000000,0
local files={};local profile=profiles.defaults()
local client=settings.new('',{clock=function()return now end,epoch=function()return epoch end,
 read=function(path)return files[path]end,write=function(path,value)files[path]=value;return true end})
local menu=fixture.setup();local snapshot=fixture.snapshot();snapshot.cfg.aircraftProfile=profile
local calls={}
menu.opts.settings={context=function(...)return client:setContext(...)end,
 request=function(kind,args)
  local ok,reason=client:request(kind,args)
  calls[#calls+1]={kind=kind,args=args,ok=ok,reason=reason,section=client.section}
  return ok,reason
 end}
local function heartbeat(ack,ackOk)
 seq=seq+1
 files['pda-settings-state.txt']=string.format(
  '1 %d %.0f %.0f %.0f %d 1 -1 0 0 0 0 0 -1 0 0 20 0 1048576 4f4b 0\nP 0\nB 0 0 0 0 0 0 0 0\nL - - - - - - - -\nM 0 0 0 0 0 0 0 0\nA 0 0 0 0 0 0 0 0\n1 %d\n',
  seq,epoch,client.session,ack or 0,ackOk==false and 0 or 1,seq)
 client:update(now);snapshot.settings=client:snapshot()
end
local function tick(delta,ack)
 now=now+(delta or .06);heartbeat(ack);menu:update(now,fixture.pc())
end
menu:update(now,fixture.pc());menu:requestOpen(now,fixture.pc());tick()
menu.page=1;menu.section=2;menu.nextRefresh=0;tick()
assert(client.open and client.section==12,'Assembly owns section12')
menu.scroll:SetScrollOffset(100000);menu.nextRefresh=0;tick()
local function rowFor(name)
 local page=menu.pages[menu.page].sections[menu.section]
 for _,r in ipairs(menu.rowWidgets)do
  local item=page.rows[r.index]
  if item and item.aircraftField==name then return r,item end
 end
 error('Tail field not visible: '..name)
end
for _,name in ipairs({'restitution','surface_friction'})do
 local r,item=rowFor(name);local before=#calls
 r.slider.captured=true;r.slider.value=name=='restitution'and .371234 or 1.234567;tick()
 assert(#calls==before,'Held slider must not write')
 r.slider.captured=false;tick(.02)
 assert(#calls==before+1,'Release dispatches exactly one tail edit')
 local call=calls[#calls]
 assert(call.ok,name..' rejected: '..tostring(call.reason))
 assert(call.args[1]==item.schemaFieldIndex and call.section==12,'Pooled tail edit retains schema/domain identity')
 -- Keep the snapshot old for a real asynchronous owner/state roundtrip.
 tick(.06)
 local request=assert(files['pda-settings-request.txt'],'Accepted edit reaches request publication')
 assert(request:find(' 12 aircraftfield '..item.schemaFieldIndex..' ',1,true),'Tail request frame carries actual field')
 assert(client.pending,'Request remains pending before helper ACK')
 local id=client.pending.id
 tick(.1,id)
 assert(not client.pending and not client.localError,'Fresh helper ACK closes request')
 print('PASS virtual tail nativeSlider -> real PDA client',name,'index'..item.schemaFieldIndex)
end
assert(not menu.statusError,'No generic apply error in actual menu dispatch')
print('PASS actual43+ Assembly virtualization, two tail sliders, asynchronous settings request/ACK; no game/UMG compatibility claim')
