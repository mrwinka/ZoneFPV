-- Actual production Lua scheduler; loaded-object/native9ms/30Hz injection.
-- Cached region preparation does not force game streaming or GPU publication.
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local function check(v,m)assert(v,m or'check failed')end
local passed=0
local function test(name,fn)fn();passed=passed+1;print('PASS '..name)end
local function hot(rows)for _,row in ipairs(rows)do if not row.mesh.bRenderCustomDepth then return false end end;return true end
local function advance(a,n)for _=1,n do a.tick()end end
local function readyRows(a,rows,limit)
 for frame=1,limit or 1200 do a.tick();if hot(rows)then return frame end end
 error('requested regional rows did not arm')
end
local function scene(roots,parts,cm)
 local a,n,rs,rows=E.fixture(0,0,4)
 for i=1,roots do local r=a.addNPC(i,parts);r.body.entry.position.X=cm+i end
 a.session.cameraForward={X=-1,Y=0,Z=0}
 return a,n,rs,rows
end
for _,case in ipairs({{22000,10,360,true},{25000,20,225,true},{22000,20,180,false}})do
 test('loaded32NPC256parts approach from'..case[1]/100 ..'m at'..case[2]..'mps',function()
  local a,n,roots,rows=scene(32,8,case[1]);local allAt,atArrival
  for frame=1,360 do
   a.session.flight.p.x=frame/30*case[2];a.tick()
   local count=0;for _,row in ipairs(rows)do if row.mesh.bRenderCustomDepth then count=count+1 end end
   if count==256 and not allAt then allAt=frame end
   if frame==case[3]then atArrival=count end
   local s=n.backend:status();check(s.liveRecords<=512 and s.liveRoots<=96 and s.backgroundRecords<=384 and s.backgroundRoots<=80)
  end
  check(allAt and allAt<360)
  if case[4]then check(allAt<case[3]and atArrival==256,'all already-loaded regional rows prepare before100m arrival at the tested lead distance')end
  print('MODEL regional32x8 startM='..case[1]/100 ..' speedMps='..case[2]..' allPreparedUpdate='..allAt..' arrivalUpdate='..case[3]..' hotAtArrival='..atArrival)
 end)
end

test('prepared220m retained leaf repairs without approach gaze allocation or recapture',function()
 local a,n,roots,rows=scene(1,8,22000);readyRows(a,rows);advance(a,90)
 local captures=n.backend:status().captureCalls;roots[1].body.mesh.bRenderCustomDepth=false
 local repaired=readyRows(a,rows,30)
 check(n.backend:status().captureCalls==captures and a.session.flight.p.x==0)
 check(E.actions(n).refresh==0,'CPU drift still uses ordinary proven ARM')
 print('MODEL prefetched220m CPUrepairUpdate='..repaired..' newCaptures=0')
end)

test('384shared background parts preserve128foreground slots and promote exact existing leases',function()
 local a,n,roots,rows=scene(32,12,22000);readyRows(a,rows);advance(a,30)
 local s=n.backend:status();check(s.liveRecords==384 and s.backgroundRecords==384)
 local before=s.captureCalls;a.session.flight.p.x=121;advance(a,60)
 s=n.backend:status();check(hot(rows)and s.captureCalls==before and s.backgroundRecords==0,'promotion does not release or recapture the prepared384prefix')
end)

test('80shared background roots preserve16foreground roots without admitting an81st background root',function()
 local a,n,roots,rows=scene(80,1,22000);readyRows(a,rows,1400);advance(a,30)
 local s=n.backend:status();check(s.liveRoots==80 and s.backgroundRoots==80)
 local overflow=a.addNPC(81,1);overflow.body.entry.position.X=23000;advance(a,90)
 check(not overflow.body.mesh.bRenderCustomDepth and n.backend:status().backgroundRoots==80)
 local foreground=a.addNPC(82,1);foreground.body.entry.position.X=500
 local first=readyRows(a,foreground.rows,90);s=n.backend:status()
 check(s.liveRoots<=96 and s.liveRecords<=512 and s.backgroundRoots<=80)
 print('MODEL shared80Roots foregroundBodyUpdate='..first..' liveRoots='..s.liveRoots)
end)

test('foreground late arrival remains first while background debt stays capacity charged',function()
 local a,n,roots,rows=scene(32,12,22000);readyRows(a,rows);advance(a,30)
 local dispatch=n.dispatch;local hold=true
 n.dispatch=function(op,scope,...)
  local generation,action,tag,handles=...
  if hold and op=='componentFieldsBatch'and action=='release'then
   local items={};local count=math.min(3,#handles)
   for i=1,count do items[i]={handle=handles[i],ok=false,reason='fixture exact release unavailable',owned=7,changed=false,retired=false,fallback=false,providerStatus=9}end
   return {consumed=count,items=items,deferred=count<#handles}
  end
  local g,token,kind=...
  if hold and op=='componentFields'and kind=='release'then return {ok=false,reason='fixture exact release unavailable',owned=7}end
  return dispatch(op,scope,...)
 end
 -- Force one actual old-root departure:416live parts alone do not exhaust
 -- the shared512capacity, so no failed release is otherwise guaranteed.
 roots[1].body.entry.position.X=30000
 local fresh=a.addNPC(40,32);fresh.body.entry.position.X=500
 local first,peakDebt,peakLive=nil,0,0
 for frame=1,400 do
  a.tick();local s=n.backend:status();peakDebt=math.max(peakDebt,s.componentCleanupDebt);peakLive=math.max(peakLive,s.liveRecords)
  check(s.liveRecords<=512 and s.liveRoots<=96,'retained old journals cannot borrow beyond global capacity')
  if hot(fresh.rows)and not first then first=frame end
 end
 local s=n.backend:status();check(first and first<=100,'fresh foreground retains its reserved progress lane')
 check(peakDebt>0 and s.backgroundRecords>0 and s.liveRecords>=s.backgroundRecords,'failed exact releases stay charged')
 hold=false;advance(a,300)
 print('MODEL foreground32Late firstHotUpdate='..first..' peakRetainedDebt='..peakDebt..' peakLive='..peakLive)
end)

test('prefetched retention repairs to275m and restores beyond it without broadening ordinary foreground',function()
 local a,n,roots,rows=scene(1,4,22000);readyRows(a,rows)
 roots[1].body.entry.position.X=27000;roots[1].body.mesh.bRenderCustomDepth=false;readyRows(a,rows,60)
 roots[1].body.entry.position.X=28000;advance(a,120)
 for _,row in ipairs(rows)do check(not row.mesh.bRenderCustomDepth,'outside275m must restore exact old lease')end
 local fg=a.addNPC(2,4);fg.body.entry.position.X=500;readyRows(a,fg.rows)
 fg.body.entry.position.X=-11000;advance(a,120)
 for _,row in ipairs(fg.rows)do check(not row.mesh.bRenderCustomDepth,'ordinary foreground receives no prefetched retention provenance')end
end)

print('PASS all '..passed..' regional shared-admission cases; injected only')
