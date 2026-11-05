local W=dofile(arg[1]or'mod/Scripts/world_distance.lua')
local R=dofile(arg[2]or'mod/Scripts/resource_guard.lua')
W.clock=function()return 0 end
local function sample(reusable,state,seq)
 return {known=true,seq=seq or 1,observed=0,ram=1412,commit=5633,used=659847,maximum=720896,
  reusable=reusable,capacityState=state,reusableKnown=state==1}
end
local function fixture()
 local world={IsValid=function()return true end,GetAddress=function()return 1 end}
 local names={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv'}
 local values={['r.ViewDistanceScale']=1,['fg.CullDistanceScale.Trees']=1};local rows={}
 for i,n in ipairs(names)do local name=n;rows[i]={GridName={ToString=function()return name end},LoadingRange=i*1000};values['wp.Runtime.LoadingRange'..name]=-1 end
 rows.GetArrayNum=function()return #rows end
 FindAllOf=function()return{{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=rows}}end
 local s={pc={},world=world};local sys={};local wpWrites=0
 function sys:GetConsoleVariableFloatValue(n)return values[n]or 0 end
 function sys:ExecuteConsoleCommand(pc,command,owner)
  assert(pc==owner);local n,v=command:match('^(%S+) (%S+)$');values[n]=tonumber(v)
  if n:find('wp.Runtime.',1,true)then wpWrites=wpWrites+1 end
 end
 local function update(n,t)
  n.observed=t or n.observed
  W.update(s,sys,6,function()end,t or 0,R.streamingLimited(n),n,R.level(n)>=2)
  return W.status(s)
 end
 return s,sys,values,update,function()return wpWrites end
end
do
 local s,sys,v,u,count=fixture();local n=sample(nil,nil)
 assert(u(n).requested==0 and count()==0,'actualV11 tail61049 reproduces baseline1x/0grids')
 W.restore(s,function()end)
 local s,sys,v,u=fixture();local value=u(sample(8192,1))
 assert(value.requested==1 and value.grids==10,'qualified8192 reusable fixture indices plus actual61049tail must permit first coherent stage')
 for i=1,12 do u(sample(8192,1,i+1),i*.5)end
 assert(W.status(s).requested==6 and v['wp.Runtime.LoadingRangeTerrain']==10000 and W.status(s).trees.multiplier==1 and W.status(s).trees.clamped)
 W.restore(s,function()end)
 print('PASS actual659847/720896 tail61049 remains blocked without proof; qualified synthetic8192 reusable indices start10-grid loading and laterfresh10x')
end
do
 local n=assert(R.parse('ZFPVR12 1 1412 5633 1 659847 720896 8192 1'))
 assert(n.reusableKnown and R.claimed(n)==651655 and n.maximum-R.claimed(n)==69241)
 local old=assert(R.parse('ZFPVR11 1 1412 5633 1 659847 720896'));assert(R.claimed(old)==659847 and not old.reusableKnown)
 for _,row in ipairs({'ZFPVR12 1 1412 5633 1 659847 720896 8192 4','ZFPVR12 1 1412 5633 0 659847 720896 8192 1','ZFPVR12 1 1412 5633 1 659847 720896 659848 1','ZFPVR12 1 1412 5633 1 659847 720896 0 7','ZFPVR12 1 1412 5633 1 659847 720896 -1 1','ZFPVR12 1 1412 5633 1 659847 720896 1.5 1'})do assert(not R.parse(row),row)end
 print('PASS boundedV12 qualified count, exact claimed/spare arithmetic, V11 compatibility and malformed/unknown count rejection')
end
do
 for state=0,6 do if state~=1 then
  local n=sample(0,state);local s,sys,v,u,count=fixture();assert(u(n).requested==0 and count()==0);W.restore(s,function()end)
 end end
 for _,n in ipairs({sample(700000,1),sample(-1,1),sample(.5,1),sample(8192,4)})do
  assert(R.claimed(n)==n.used);local s,sys,v,u,count=fixture();assert(u(n).requested==0 and count()==0);W.restore(s,function()end)
 end
 print('PASS unsupported/busy/fault/unqualified and forged direct tables retain tail-only admission')
end
do
 for _,reusable in ipairs({4486,4487})do
  local s,sys,v,u,count=fixture();local value=u(sample(reusable,1))
  assert((value.requested==1)==(reusable==4487),'same65536 usable spare boundary');W.restore(s,function()end)
 end
 print('PASS65536 usable spare reserve is exact and unchanged, including thresholdminus1')
end
do
 for _,state in ipairs({1,4})do
  local s,sys,v,u=fixture();u(sample(8192,1));local n=sample(0,state,2);u(n,.5)
  assert(W.status(s).requested==0 and v['wp.Runtime.LoadingRangeTerrain']==-1 and v['fg.CullDistanceScale.Trees']==1)
  W.restore(s,function()end)
 end
 print('PASS consumed reusable capacity or lost qualification restores exact native grid and tree values on fresh sample')
end
do
 local n=sample(100000,1);n.used=715000;assert(R.level(n)==0)
 local s,sys,v,u=fixture();assert(u(n).requested==1 and W.status(s).render.available);W.restore(s,function()end)
 n=sample(5000,1);n.used=715000;assert(R.level(n)==2)
 local s,sys,v,u,count=fixture();assert(u(n).requested==0 and count()==0);W.restore(s,function()end)
 assert(R.level({known=true,used=715000,maximum=720896,commit=5633,ram=1412})==2)
 print('PASS97percent claimed critical threshold stays active; unknown capacity retains old high-water hard stop')
end
do
 for _,free in ipairs({32767,32768})do
  local n=sample(free-2896,1);n.used=718000
  assert(R.thermalCapacity(n,true)==(free==32768))
 end
 print('PASS fixed thermal32768 allocation reserve remains exact under qualified capacity')
end
do
 local n=sample(8192,1);n.observed=0
 local s,sys,v,u=fixture();u(n);W.update(s,sys,6,function()end,1.1,false,n,false)
 assert(W.status(s).requested==0,'stale qualification cannot authorize geometry');W.restore(s,function()end)
 print('PASS stale qualified resource snapshot cannot grant further loading authority')
end
do
 local oldOpen=io.open;local packet='';local guard=R.new('capacity/',function()end,function(_,name)if name=='zonefpv_resources_poll'then return function()end end end)
 local function update(seq,t,reusable,state)
  packet=string.format('ZFPVR12 %d 1412 5633 1 715000 720896 %d %d',seq,reusable,state)
  io.open=function(n,...)if n=='capacity/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end;return oldOpen(n,...)end
  local ok,value=pcall(guard.update,guard,t,true);io.open=oldOpen;assert(ok,value);return value
 end
 assert(update(1,0,0,4)==2 and guard.streamingLimited)
 assert(update(2,.5,200000,1)==1 and guard.streamingLimited==false)
 for i=3,13 do update(i,(i-1)*.5,200000,1)end
 assert(guard.level==0,'actual claimed recovery must not remain latched on historical high-water')
 local at=guard.sample.observed;update(13,7,200000,1);assert(guard.sample.observed==at,'same native sequence cannot renew capacity proof')
 print('PASS actual parser/reader recovers pressure on qualified claimed count with unchanged recovery dwell and no stale-sequence renewal')
end
print('PASS9 reusable-capacity groups; actual high-water readings plus explicitly synthetic available-list fixture; no live free-count/forest claim')
