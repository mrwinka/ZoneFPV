local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local function healthy(extra)
 local q={used=400000,projectedObjects=400000,objectBudgetKnown=true,objectSettled=true,
  objectFallback=false,objectFallbackHard=false,objectPressureEpoch=1,objectIncreaseLimited=false,
  objectForecastConfirmed=false,objectGrowthSlotsPerSecond=0,commitDrainMBPerSecond=0,
  memoryFallback=false,memoryFallbackHard=false,memoryPressureEpoch=1,memoryForecastConfirmed=false}
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function ready()
 local f=factory();f.complete=true;local t
 for i=0,1800 do t=i/10;f.tick(t,healthy())
  if f.s.distanceRamp.selection==6 and not f.s.worldDistance.pending then return f,t end
 end
 error('complete control did not settle')
end
local function matching(f,prefix,role,first)
 local out={};for i=(first or 0)+1,#f.logs do local line=f.logs[i]
  if line:find(prefix,1,true)and(not role or line:find(role,1,true))then out[#out+1]=line end
 end;return out
end
local function noMutations(f,first)
 for i=first+1,#f.events do assert(not f.events[i]:match('^cvar%-write:')
  and f.events[i]~='call:camera:AddComponentByClass'and f.events[i]~='call:camera:FinishAddComponent'
  and f.events[i]~='call:component:EnableStreamingSource','observation performed a mutation')end
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('moving-completion-loss-and-regain-are-visible-at-a-bounded-rate',function()
 local f,t=ready();local first=#f.logs;local events=#f.events;local g=f.s.worldDistance
 local a=g.treeArea;local generation=g.coverageGeneration;local q=healthy({objectIncreaseLimited=true})
 for i=1,125 do f.complete=i%4>=2;f.tick(t+i/10,q)end
 local rows=matching(f,'Essential WP completion observations:','BakedFoliageGrid-only forest',first)
 assert(#rows>0,'Movement-only completion false edges must be observable instead of silently retaining OUT10')
 assert(#rows<=3,'oscillating callbacks must aggregate into at most one report per5s')
 local regains=0;for _,line in ipairs(rows)do regains=math.max(regains,tonumber(line:match('regains=(%d+)')))end
 assert(regains>0 and rows[#rows]:find('losses=',1,true)and rows[#rows]:find('pending_s=',1,true)
  and rows[#rows]:find('generation=',1,true)and rows[#rows]:find('render readiness unverified',1,true))
 assert(g.treeArea==a and g.coverageGeneration==generation and f.values['fg.CullDistanceScale.DistantTrees']==10,
  'Moving false is not permission to reset the owned OUT distance')
 noMutations(f,events);f.complete=true;f.close()
end)

test('unchanged-far-stage-rechecks-runtime-factors-without-poll-spam-or-writes',function()
 local f,t=ready();local q=healthy({objectIncreaseLimited=true})
 f.tick(t+.1,q);t=t+.1
 local g=f.s.worldDistance;assert(g.factorStage==6)
 local due=g.nextFactorAt;local first=#f.logs;local events=#f.events
 f.values['fg.CullDistanceScale.Runtime']=1.25
 for i=1,math.max(0,math.floor((due-t-.11)*10))do f.tick(t+i/10,q)end
 assert(#matching(f,'Essential ground/foliage readbacks',nil,first)==0,'unchanged stage must obey its periodic deadline')
 f.tick(due+.1,q);f.tick(due+.2,q)
 local rows=matching(f,'Essential ground/foliage readbacks',nil,first)
 assert(#rows==1 and rows[1]:find('fg.CullDistanceScale.Runtime=1.25',1,true),
  'An unchanged OUT10 stage must eventually report a changed native runtime factor')
 for _=1,100 do f.tick(due+.2,q)end
 assert(#matching(f,'Essential ground/foliage readbacks',nil,first)==1,'cached same-clock callbacks must not repeat factor polling')
 noMutations(f,events);assert(f.values['fg.CullDistanceScale.Runtime']==1.25);f.close()
end)
assert(n>0,'Unknown world-observation selector')
print('PASS '..n..' bounded world observation groups; no rendered-residency claim')
