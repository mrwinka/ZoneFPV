local model=dofile('mod/Scripts/pda_model.lua')
local settings=dofile('mod/Scripts/pda_settings.lua')
local profiles=dofile('mod/Scripts/aircraft_profiles.lua')
local profile=profiles.defaults();profile['physics.batteryPosition.x']=-.123456
profile['physics.bodyMassKg']=.3751612903225807
local pages=model.sections({cfg={aircraftProfile=profile}})
assert(#pages==15)
local byName,count={},0
for _,page in ipairs(pages)do
 assert(page.id>=0 and page.id<=14)
 for _,row in ipairs(page.rows)do if row.aircraftField then
  assert(not byName[row.aircraftField]);byName[row.aircraftField]=row;count=count+1
  assert(settings.aircraftSection(row.schemaFieldIndex)==page.id)
  local kind,payload=(row.set or row.command)(row.number or 1)
  assert(kind=='settings'and payload.action=='aircraftfield'and #payload.args==3)
 end end
end
assert(count==75 and #pages[12].rows==20 and #pages[13].rows==45 and #pages[14].rows==6 and #pages[15].rows==8)
local ready=pages[13].rows[1]
assert(ready.key=='Готовая сборка'and ready.command(1)=='FPVAircraftPreset 1')
local saving=model.sections({settings={pending=true}})
assert(saving[1].rows[1].disabled and saving[13].rows[1].disabled,
 'Preset switches wait for outstanding scalar writes instead of racing the profile save')
for id=0,3 do
 local selected=model.sections({cfg={aircraftPreset=id}})[13].rows[1]
 assert(selected.command(1)=='FPVAircraftPreset '..((id+1)%4))
 assert(selected.command(-1)=='FPVAircraftPreset '..((id+3)%4))
 assert(profiles.validate(profiles.preset(id)))
end
for i,field in ipairs(profiles.fields)do
 local section=settings.aircraftSection(i-1)
 assert((byName[field.name]~=nil)==(section~=nil),field.name)
 assert(not section or field.name~='presetId'and not field.name:match('^journal%.'))
end
local kind,edit=byName['physics.batteryPosition.x'].set(-.234567)
assert(kind=='settings'and edit.args[2]==1 and edit.args[3]==234567)
assert(profile['physics.batteryPosition.x']==-.123456 and profile['physics.bodyMassKg']==.3751612903225807,'Building rows never changes the profile')
for _,name in ipairs({'physics.bodyMassKg','restitution','surface_friction','throttle_curve','motor_response','battery.capacity','battery.cells','camera_tilt'})do
 local row=byName[name]
 for _,input in ipairs({row.min,row.max,row.min+(row.max-row.min)*.371234})do
  local snapped=row.snap(input)
  local _,payload=row.set(snapped)
  local committed=payload.args[3]/1000000*(payload.args[2]==1 and -1 or 1)
  assert(math.abs(committed-snapped)<.0000005,name..': drag transports the displayed step')
  assert(row.format(committed)==row.format(input),name..': preview and saved label agree')
 end
end
local groups=model.pages({})
local expected={{0,12},{2,3},{8,6,7},{4,13,5,14},{10,1,9,11}}
for i,group in ipairs(groups)do for j,page in ipairs(group.sections)do assert(page.id==expected[i][j])end end

local now,epoch,seq,files=0,1700000000000,1,{}
local function hex(t)return(t:gsub('.',function(c)return string.format('%02x',c:byte())end))end
local client=settings.new('',{clock=function()return now end,epoch=function()return epoch end,
 read=function(path)return files[path]end,write=function(path,value)files[path]=value;return true end})
local function state()
 seq=seq+1
 files['pda-settings-state.txt']=string.format('1 %d %.0f %.0f 0 1 1 -1 0 0 0 0 0 -1 0 0 20 0 1048576 %s 0\nP 0\nB 0 0 0 0 0 0 0 0\nL - - - - - - - -\nM 0 0 0 0 0 0 0 0\nA 0 0 0 0 0 0 0 0\n1 %d\n',seq,epoch,client.session,hex('Готово'),seq)
 now=now+.06;client:update(now)
end
client:setContext(true,12);state()
assert(client:request('aircraftfield',edit.args));client:update(now)
assert(files['pda-settings-request.txt']:find(' 12 aircraftfield '..edit.args[1]..' 1 234567 ',1,true))
assert(client:request('aircraftfield',{edit.args[1],1,100000}))
assert(client:request('aircraftfield',{edit.args[1],1,200000})and #client.queue==1 and client.queue[1].args[3]==200000)
local wind=byName['wind.vertical'].schemaFieldIndex
for _,args in ipairs({{wind,1,1000000},{0,0,0},{#profiles.fields,0,0},{edit.args[1],1,0},
 {edit.args[1],2,1},{edit.args[1],0,9007199254740992},{edit.args[1],0,500001}})do
 assert(not client:request('aircraftfield',args),'Malformed/wrong-domain/out-of-range scalar rejected')
end
client:setContext(true,13);state()
assert(not client.pending and #client.queue==0)
assert(client:request('aircraftfield',{wind,1,1234567}))
client:setContext(true,14);state()
local drop=byName['link.controlDropEvery'].schemaFieldIndex
assert(not client:request('aircraftfield',{drop,0,1000000}))
assert(client:request('aircraftfield',{drop,0,2000000}))
now=now+.751;client:update(now)
assert(not client:request('aircraftfield',{drop,0,2000000}),'750ms fresh state guard remains')
client:setContext(false,0)
assert(not client:request('aircraftfield',{drop,0,2000000}))
print('PASS PDA all75 profile fields/four stable new domains, exact5group parity, signed micro scalar frames/coalescing, journal/preset/domain/shape/range/owner/stale guards')
