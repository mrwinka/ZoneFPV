local Navigation=dofile('mod/Scripts/pda_navigation_keys.lua')
local path=assert(arg[1],'Actual private C++ pointer packet required')
local f=assert(io.open(path,'rb'));local packet=f:read('*a');f:close()
local fields={};for word in packet:gmatch('%S+')do fields[#fields+1]=word end
assert(#fields==11 and fields[1]=='2')
local now=0;local sample=Navigation.new(function()return packet end,function()return now end,function()return tonumber(fields[3])/1000 end)
local value=assert(sample());assert(value.mouse==true and value.mouseSeq==1 and not value.q and not value.e)
now=.26;assert(not sample(),'Cached pointer packet must expire without renewal')
fields[2]=tostring(tonumber(fields[2])+1);fields[11]=fields[2];fields[9]='0';packet=table.concat(fields,' ')
value=assert(sample());assert(value.mouse==false,'Explicit mouse-up must remain false, not collapse to absent')
local legacy={1,fields[2],fields[3],1,0,0,fields[7],fields[8],fields[2]};packet=table.concat(legacy,' ')
value=assert(sample());assert(value.mouse==nil,'Legacy keyboard packets remain accepted without invented mouse state')
print('PASS actual C++ pointerv2 toLua lease/false/legacy roundtrip')
if arg[2]then
 local Profiles=dofile('mod/Scripts/aircraft_profiles.lua')
 for id=1,3 do
  f=assert(io.open(arg[2]..'/ready-'..id..'.txt','rb'));local text=f:read('*a');f:close()
  local actual=assert(Profiles.parse(text));local expected=assert(Profiles.preset(id))
  for _,field in ipairs(Profiles.fields)do assert(actual[field.name]==expected[field.name],field.name..' ready profile mismatch')end
 end
 print('PASS all3 actual C++ ready profiles match everyLua schema field')
end
