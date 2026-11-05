-- Production modules and existing loaded cache, native9ms/30Hz injection.
-- No actor projection, render recency, extra world scan or game claim.
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local passed=0
local function check(v,m)assert(v,m or'check failed')end
local function test(name,fn)fn();passed=passed+1;print('PASS '..name)end
local function hot(rows)for _,r in ipairs(rows)do if not r.mesh.bRenderCustomDepth then return false end end;return true end
local function publish(a,roots)
 local cache=a.session.worldExperiments;cache.byAddress={}
 for _,root in ipairs(roots)do cache.byAddress[root.body.entry.key]=root.body.entry end
end
local function deny()error('cold discovery cannot require gaze/render recency/global scan')end
for _,cost in ipairs({0,.0001})do
 test('near16part actor atcache40 is prepared offgaze with metadata cost'..cost,function()
  local a,n,roots,rows=E.fixture(0,0,4)
  for i=1,31 do local r=a.addNPC(i,10);r.body.entry.position.X=2000+(i-1)*200 end
  for i=32,39 do local r=a.addNPC(i,10);r.body.entry.position.X=11000+(i-32)*1500 end
  local near=a.addNPC(40,16);near.body.entry.position.X=300;publish(a,roots)
  check(#roots==40 and #rows==406 and a.session.worldExperiments.entries[40]==near.body.entry)
  a.session.cameraForward={X=-1,Y=0,Z=0};a.session.controller={ProjectWorldLocationToScreen=deny}
  for _,root in ipairs(roots)do
   root.body.entry.actor.WasRecentlyRendered=deny
   for _,object in ipairs({root.body.entry.actor,table.unpack(root.components)})do
    object.WasRecentlyRendered=deny
    if cost>0 then for _,name in ipairs({'GetClass','GetFName','GetWorld','GetOwner','GetAttachParent','GetSkinnedAsset','K2_GetComponentsByClass'})do
     local fn=object[name];if type(fn)=='function'then object[name]=function(self,...)n.clock=n.clock+cost;return fn(self,...)end end
    end end
   end
  end
  local discovered,first,all,foreground
  for frame=1,700 do
   a.tick();local g=a.session.vision
   check((g.nativePrimaryPriorityStreak or 0)<=3 and(g.workSteps or 0)<=16 and(g.arrayQueries or 0)<=1,'urgent initial progress retains oldest quota and unchanged work/query bounds')
   if g.meshes[near.body.mesh:GetAddress()]then discovered=discovered or frame end
   for _,r in ipairs(near.rows)do if r.mesh.bRenderCustomDepth then first=first or frame end end
   if hot(near.rows)then all=all or frame end
   local allFG=hot(near.rows);for i=1,31 do allFG=allFG and hot(roots[i].rows)end
   if allFG then foreground=frame;break end
  end
  check(discovered and discovered<=15 and all and all<=60,'reuse census knowledge instead of draining the older far window')
  check(foreground,'ordinary farther foreground discovery retains finite progress')
  local s=n.backend:status();check(s.componentCleanupDebt==0 and s.rootCleanupDebt==0 and a.maxActiveCalls()<=1)
  for _,r in ipairs(rows)do E.A.V.untouched(r)end
  print('MODEL coldCache40 metadataMs='..cost*1000 ..' firstDiscovery='..discovered..' firstAnyHot='..first..' all16Hot='..all..' all326FG='..foreground)
 end)
end

local function pausedHint()
 local a,n,roots=E.fixture(1,1,4);roots[1].body.entry.position.X=6000;E.ready(a,n);E.advance(a,60)
 for i=2,40 do local r=a.addNPC(i,1);r.body.entry.position.X=2000+i*100 end
 local near=a.addNPC(41,4);near.body.entry.position.X=300;publish(a,roots)
 local admit=a.options.admit;a.options.admit=function()return false,'resource_sample_stale'end
 for _=1,4 do a.tick()end
 local g=a.session.vision;check(g.nativeNearDiscovery and g.nativeNearDiscovery.entry==near.body.entry,'existing census must actually retain the last near hint')
 return a,n,roots,near,g,admit
end
local function noNearCapture(n,first,near)
 for i=first,#n.events do local e=n.events[i]
  if e.op=='componentCapture'then check(e.args[2].owner~=near.body.entry.actor,'invalid old near hint cannot reach capture')
  elseif e.op=='componentCaptureBatch'then for _,candidate in ipairs(e.args[2])do check(candidate.owner~=near.body.entry.actor,'invalid hint cannot join a native capture prefix')end end
 end
end
for _,kind in ipairs({'expired','suspended','hidden','moved','foreignworld','replacedcache'})do
 test('cached urgent hint loses authority on '..kind,function()
  local a,n,roots,near,g,admit=pausedHint();local e=near.body.entry
  if kind=='expired'then e.expired=true
  elseif kind=='suspended'then e.suspended=true
  elseif kind=='hidden'then e.hiddenNPC=true
  elseif kind=='moved'then e.position.X=30000
  elseif kind=='foreignworld'then local foreign=E.A.V.f.object();e.actor.GetWorld=function()return foreign end
  else
   local entries={};for _,row in ipairs(a.session.worldExperiments.entries)do if row~=e then entries[#entries+1]=row end end
   a.session.worldExperiments.entries=entries;a.session.worldExperiments.byAddress[e.key]=nil
  end
  local first=#n.events+1;a.options.admit=admit;for _=1,80 do a.tick()end
  noNearCapture(n,first,near);check(not hot(near.rows))
 end)
end

test('stale hint is consumed only after a new current census observation',function()
 local a,n,roots,near,g,admit=pausedHint();local area=g.nativeArea
 g.nativeNearDiscovery.at=g.now-2
 area.entries=a.session.worldExperiments.entries;area.entryCount=#area.entries;area.cursor=0
 area.counting={roots=0,hidden=0,suspended=0,eligible=0,notDiscovered=0,discovering=0,discovered=0}
 a.options.admit=admit;local first=#n.events+1;a.tick()
 check(not g.nativeNearDiscovery and not g.actors[near.body.entry.key],'old hint cannot bypass the current first16row census slice')
 noNearCapture(n,first,near)
 for _=1,100 do a.tick();if hot(near.rows)then break end end
 check(hot(near.rows),'a later independent current observation may legitimately schedule the actor')
end)

test('cancellation discards a retained cold hint without a target capture',function()
 local a,n,roots,near,g,admit=pausedHint();local first=#n.events+1
 E.A.V.vision.stop(a.session,'cold hint cancellation');a.options.admit=admit
 check(g.nativeNearDiscovery==nil,'stop drops the retained entry-table hint immediately')
 for _=1,30 do a.frames=a.frames+1;E.A.V.vision.update(a.session,a.frames/30)end
 noNearCapture(n,first,near);check(not hot(near.rows))
end)

print('PASS all '..passed..' cold nearby cache discovery contracts; injected only')
