local path=arg[1]or'mod/Scripts/world_distance.lua'
local healthy={used=450000,projectedObjects=450000,objectBudgetKnown=true,objectSettled=true}
local M=dofile(path)
local names={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv'}
local function check(v,m)assert(v,m)end
local function fixture(options)
 options=options or{};M=dofile(path)
 local world={IsValid=function()return true end,GetAddress=function()return 1 end}
 local items={};local values={['r.ViewDistanceScale']=1};local calls,logs={},{}
 for i,n in ipairs(names)do items[i]={GridName={ToString=function()return n end},LoadingRange=i*1000};values['wp.Runtime.LoadingRange'..n]=-1 end
 items.GetArrayNum=function()return #items end
 FindAllOf=function()return{{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=items}}end
 local clock=0;M.clock=function()return clock end
 local sys={}
 function sys:GetConsoleVariableFloatValue(n)
  if options.get then options.get(n,values)end
  return values[n]
 end
 function sys:ExecuteConsoleCommand(pc,cmd,owner)
  check(pc==owner);local name,raw=cmd:match('^(%S+) (%S+)$');local value=tonumber(raw)
  calls[#calls+1]={name=name,value=value};values[name]=value
  clock=clock+(options.cost or 0)
  if options.execute then options.execute(name,value,values)end
 end
 local s={pc={},world=world};local function log(v)logs[#logs+1]=v end
 local function sample(now,changes)
  local v={known=true,seq=math.floor(now*100)+1,observed=now,ram=1577,commit=3228,projectedCommit=3018,used=586944,maximum=720896}
  for k,x in pairs(changes or{})do v[k]=x end;return v
 end
 local function update(now,changes,selected)
  return M.update(s,sys,selected or 6,log,now,true,sample(now,changes),false)
 end
 local function wpCalls()local count=0;for _,c in ipairs(calls)do if c.name:find('wp.Runtime.',1,true)then count=count+1 end end;return count end
 return s,sys,values,calls,logs,update,sample,wpCalls
end

do
 local s,sys,v,c,l,u,_,count=fixture();u(0);u(.11)
 check(count()==10,'Recovered81.4% pool must start coherent actual WP geometry loading immediately, despite historical80/75 advisory latch')
 check(table.concat(l,'\n'):find('writes=3 direct_calls=',1,true),'tree ActorPacks and the billboard/HLOD rows form the first bounded family; a later publication admits other geometry')
 for i,n in ipairs(names)do check(v['wp.Runtime.LoadingRange'..n]==i*1250,'all10 grids must receive the first adjacent1.25x stage')end
 check(M.status(s).selected==6 and M.status(s).requested==1 and M.status(s).grids==10 and M.status(s).pending)
 u(.2,{seq=1,observed=0});check(count()==10,'same publication cannot admit another stage')
 for i=3,250 do u(i*.1,healthy)end
 check(M.status(s).requested==6 and M.status(s).grids==10 and not M.status(s).pending,'fresh healthy bounded progression reaches selected10x')
 for i,n in ipairs(names)do check(v['wp.Runtime.LoadingRange'..n]==i*10000)end
 print('PASS retained81.4% initial high-water stage; later official healthy actual/projected reserve admits adjacent detail stages to10x')
 M.restore(s,function()end);for _,n in ipairs(names)do check(v['wp.Runtime.LoadingRange'..n]==-1)end
end
do
 local s,sys,v,c,l,u,_,count=fixture();u(0);u(.11);local before=count();u(.2,{commit=1535})
 check(count()==before+10 and M.status(s).requested==0 and M.status(s).selected==6)
 for _,n in ipairs(names)do check(v['wp.Runtime.LoadingRange'..n]==-1)end
 u(.3,{memoryFallback=true});check(count()==before+10,'reporter cooldown forbids renewed loads')
 print('PASS poststage pressure: exact native restoration before next stage; saved10x retained; reporter cooldown honored')
end
do
 for _,changes in ipairs({{ram=0},{ram=255,commit=2200},{commit=1535},{used=700000},{known=false},{observed=-2},{memoryFallback=true}})do
  local s,sys,v,c,l,u,_,count=fixture();u(0,changes);check(count()==0,'unsafe samples cannot allocate WP cells')
 end
 for _,changes in ipairs({{commit=2303},{projectedCommit=2303},{used=655361,maximum=720896}})do
  local s,sys,v,c,l,u,_,count=fixture();u(0,changes);check(count()==0,'increase reserve gates must remain effective')
 end
 print('PASS current hard floors, fresh resources, forecast and65536-index increase reserve; no80% blanket gate')
end
do
 local s,sys,v,c,l,u,_,count=fixture();u(0);u(.11);u(.5,{projectedCommit=2300});check(count()==10)
 u(100);check(count()==10,'a long gap cannot catch up staged loading or skip a fresh settling interval')
 u(101,healthy);check(count()<=13,'fresh recovery may enter only one next priority family, never catch up the complete selection');for i=1013,1250 do u(i/10,healthy)end;check(M.status(s).requested==6,'continued qualified observations eventually complete the selected detail target')
 print('PASS forecast pause, fresh recovery and no long-frame catch-up')
end
do
 local s,sys,v,c,l,u,_,count=fixture({cost=.006});u(0)
 check(count()<=1 and M.status(s).grids<=1 and M.status(s).pending,'full-update budget may be consumed by render first; at most one slow grid transaction enters')
 for i=1,250 do local before=count();u(i*.1,healthy);check(count()-before<=1,'one slow entered transaction per callback')end
 check(M.status(s).grids==10 and M.status(s).requested==6,'independent far and broad families eventually finish their bounded partial batches')
 print('PASS4ms soft batch budget: one slow entered transaction, partial acknowledgment, bounded next-callback continuation')
end
do
 local s,sys,v,c,l,u,_,count=fixture();u(0);u(.11);v['wp.Runtime.LoadingRangeTerrain']=7777;u(2)
 check(v['wp.Runtime.LoadingRangeTerrain']==7777,'external override must not be overwritten while advancing')
 M.restore(s,function()end);check(v['wp.Runtime.LoadingRangeTerrain']==7777,'restore must not overwrite foreign ownership')
 print('PASS per-grid external override relinquishes ownership; later stage and exit retain the foreign value')
end
do
 local s,sys,v,c,l,u,_,count;local cancelled=false
 s,sys,v,c,l,u,_,count=fixture({execute=function(name)
  if name:find('wp.Runtime.',1,true)then M.detachRender(s);cancelled=true end
 end})
 local _,reason=u(0);check(cancelled and reason=='owner_retired'and count()==1,'callback cancellation must stop old batch immediately')
 check(M.hasRangeDebt(),'the physically changed attempted range survives pure owner abandonment')
 local old=count();local fresh={GetConsoleVariableFloatValue=function(_,name)return v[name]end,
  ExecuteConsoleCommand=function(_,pc,cmd)local name,raw=cmd:match('^(%S+) (%S+)$');v[name]=tonumber(raw)end}
 check(M.restoreRangesFresh(fresh,{},function()end,function()return true end))
 check(v['wp.Runtime.LoadingRangeTerrain']==-1 and not M.hasRangeDebt()and count()==old,'fresh scope closes exact scalar range debt without using old library')
 print('PASS cancellation inside first WP setter stops remaining grid operations')
end
do
 local throwing=true
 local s,sys,v,c,l,u,_,count=fixture({execute=function(name,value)
  if throwing and name:find('wp.Runtime.',1,true)and value==-1 then error('restore threw after physical write')end
 end})
 u(0);M.restore(s,function()end)
 check(M.hasRangeDebt(),'callback-uncertain restore is retained even if its physical value already changed')
 throwing=false;local before=count();check(M.restoreRangesFresh(sys,s.pc,function()end,function()return true end))
 check(not M.hasRangeDebt()and count()==before,'fresh exact original read ACK clears debt without duplicate writes')
 print('PASS throw-after-physical-restore keeps scalar debt until fresh exact read acknowledgment')
end
do
 local s,sys,v,c,l,u,_,count=fixture();u(0);u(.11);v['wp.Runtime.LoadingRangeTerrain']=8181
 M.restore(s,function()end);check(v['wp.Runtime.LoadingRangeTerrain']==8181,'exit without an intervening audit must also preserve foreign CVar')
 print('PASS exit CAS preserves a foreign override changed after the last normal poll')
end
do
 local s,sys,v,c,l,u,_,count=fixture();u(0);u(.11);u(.2,{used=655361})
 check(M.status(s).requested==0 and count()==20,'optional geometry restores native before the65536-index reserve is spent, independently of hard97% exit')
 for _,name in ipairs(names)do check(v['wp.Runtime.LoadingRange'..name]==-1)end
 print('PASS poststage object reserve pressure restores native geometry before hard object-capacity pressure')
end
print('PASS10 direct geometry behavior groups; injected direct console bindings, no GPU claim')
