local worldPath=arg[1]or'mod/Scripts/world_distance.lua'
local resourcePath=arg[2]or'mod/Scripts/resource_guard.lua'
local names={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv'}
local function fixture()
 local W,R=dofile(worldPath),dofile(resourcePath);W.clock=function()return 0 end
 local world={IsValid=function()return true end,GetAddress=function()return 1 end};local rows={};local values={['r.ViewDistanceScale']=1,['fg.CullDistanceScale.Trees']=1}
 for i,n in ipairs(names)do local name=n;rows[i]={GridName={ToString=function()return name end},LoadingRange=i*1000};values['wp.Runtime.LoadingRange'..name]=-1 end
 rows.GetArrayNum=function()return #rows end
 FindAllOf=function()return{{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=rows}}end
 local s={pc={},world=world};local writes={};local sys={}
 function sys:GetConsoleVariableFloatValue(n)return values[n]or 0 end
 function sys:ExecuteConsoleCommand(pc,command,owner)
  assert(pc==owner);local n,v=command:match('^(%S+) (%S+)$');values[n]=tonumber(v);writes[#writes+1]={name=n,value=tonumber(v)}
 end
 local packet,seq='',0;local oldOpen=io.open
 local guard=R.new('budget/',function()end,function(_,symbol)if symbol=='zonefpv_resources_poll'then return function()end end end)
 local function publish(t,ram,commit,used)
  seq=seq+1;packet=string.format('ZFPVR11 %d %d %d 1 %d 720896',seq,ram,commit,used or 402868)
  io.open=function(n,...)if n=='budget/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end;return oldOpen(n,...)end
  local ok,why=pcall(guard.update,guard,t,true);io.open=oldOpen;assert(ok,why)
  return guard.sample
 end
 local function update(t,ram,commit,used)
  local sample=publish(t,ram,commit,used)
  W.update(s,sys,6,function()end,t,guard.streamingLimited~=false,sample,guard.level>=2)
  return W.status(s)
 end
 local function wpWrites()local n=0;for _,r in ipairs(writes)do if r.name:find('wp.Runtime.',1,true)then n=n+1 end end;return n end
 return W,R,s,sys,values,guard,update,publish,wpWrites,writes
end
do
 local W,R,s,sys,v,g,u,p,count=fixture()
 local status=u(0,243,9700)
 assert(not g.sample.memoryFallback and status.grids==10 and s.farDistanceRamp.selection==1,
  'Observed243MiBphysical/9700MiBcommittable/drain0 must not strand actual WP at1x0/10')
 -- The larger3->5 and5->10 jumps now each require two fresh post-write
 -- allocation-observation seconds, even with ample steady commit.
 for i=1,250 do u(i*.1,243,9700)end
 assert(W.status(s).requested==0 and W.status(s).grids==W.status(s).total and v['wp.Runtime.LoadingRangeArchitecture']==-1,
  'missing required forest coverage must not divert its allocation budget into broad10x loading')
 assert(s.farDistanceInfo.available==false and s.farDistanceRamp.selection==0 and v['wp.Runtime.LoadingRangeTerrain']==-1,
  'without an owned camera/public coverage binding, both essential coverage and optional detail stay native')
 assert(g.level==0 and W.status(s).trees.available)
 print('PASS actual243RAM/9700commit: initial essential/native receipts; missing required provider holds optional detail native; original hard FPV policy unchanged')
 W.restore(s,function()end)
end
do
 local W,R,s,sys,v,g,u,p,count=fixture();local status=u(0,500,9700)
 assert(status.grids==10 and s.farDistanceRamp.selection==1,'the extra768MiBphysical admission gate cannot duplicate healthy commit admission')
 print('PASS synthetic steady500RAM/9700commit boundary: first stage does not await768MiBphysical memory')
 W.restore(s,function()end)
end
do
 local W,R,s,sys,v,g,u,p,count=fixture();local sample=p(0,231,8003,406795)
 sample.projectedCommit=6919.5 -- Actual log forecast; the standalone initial poll has no preceding history.
 W.update(s,sys,6,function()end,0,g.streamingLimited,sample,false)
 assert(not g.sample.memoryFallback and s.farDistanceRamp.selection==1 and W.status(s).grids==10)
 print('PASS actual231RAM/8003commit/projected6919.5/free314101: no physical-only native rollback')
 W.restore(s,function()end)
end
do
 for _,pair in ipairs({{0,9700},{200,2200},{9000,1535}})do
  local W,R,s,sys,v,g,u,p,count=fixture();u(0,pair[1],pair[2]);assert(count()==0 and g.sample.memoryFallback)
 end
 local W,R,s,sys,v,g,u,p,count=fixture();u(0,2000,128);assert(g.level==2 and count()==0)
 print('PASS measuredzeroRAM, combinedlowphysical+weakcommit,1536unload and256critical protection remain')
end
do
 local W,R,s,sys,v,g,u,p,count,writes=fixture();u(0,243,14000);local before=#writes
 for i=1,3 do p(i*.5,243,14000-i*1075)end
 local sample=p(2,243,9700);assert(sample.projectedCommit==0)
 W.update(s,sys,6,function()end,2,g.streamingLimited,sample,false)
 for i=before+1,#writes do
  if writes[i].name:find('wp.Runtime.',1,true)then assert(writes[i].value==-1,'a measured depletion forecast permits only exact native reductions')end
 end
 assert(W.status(s).limited,'ample actualcommit does not bypass a positive measured depletion forecast')
 print('PASS active depletion forecast stops new loading while allowing exact native retirement of the unavailable essential family')
 W.restore(s,function()end)
end
do
 local W,R,s,sys,v,g,u,p,count=fixture();u(0,255,1301);assert(g.sample.memoryFallback)
 for i=1,29 do u(i*.5,243,9700);assert(g.sample.memoryFallback and count()==0,'real fallback retains fullfreshrecovery/cooldown')end
 u(15,243,9700);assert(not g.sample.memoryFallback)
 assert(s.farDistanceRamp.selection==1 and W.status(s).grids==10,'fresh positivephysical RAM must first resume essential requests without an extra768MiB gate')
 for i=1,8 do u(15+i*.1,243,9700)end
 assert(s.distanceRamp.selection==0 and s.farDistanceRamp.selection==0 and W.status(s).grids==W.status(s).total,
  'after recovery clears the memory latch, a missing required provider still holds optional details native')
 print('PASS realweakcommit fallback keeps10sfreshrecovery+15scooldown, then resumes at positiveRAM without permanentphysical latch')
 W.restore(s,function()end)
end
do
 local W,R,s,sys,v,g,u,p,count=fixture();u(0,243,9700);u(.5,243,9700,655361)
 assert(W.status(s).requested==0 and W.status(s).grids==W.status(s).total,'65536slotreserve still restores every owned grid and the absent native coverage receipt')
 for _,n in ipairs(names)do assert(v['wp.Runtime.LoadingRange'..n]==-1)end
 u(1,243,9700,700000);assert(g.level==2)
 print('PASS actual object headroom and97percent hard barrier remain independent of ample commit and RAM policy')
 W.restore(s,function()end)
end
do
 local W,R,s,sys,v,g,u,p,count=fixture();local sample=p(0,243,9700);sample.observed=-2
 W.update(s,sys,6,function()end,0,false,sample,false);assert(count()==0)
 sample.observed=0;sample.known=false;W.update(s,sys,6,function()end,0,false,sample,false);assert(count()==0)
 print('PASS stale andunknown native measurements cannot grant any new loading authority')
end
print('PASS8 commit-budget behavior groups; actual reading pairs plus bounded synthetic controls; no game/forest proof')
