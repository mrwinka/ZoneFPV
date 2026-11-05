-- Actual Backend/Port/Lease with injected native replies and scalar clock.
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
local B=dofile('tools/thermal-material/prototype/thermal_backend_test.lua');ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=nil
local passed,failed=0,0
local function check(v,m)assert(v,m or'check failed')end
local function test(name,fn)local ok,why=pcall(fn);if ok then passed=passed+1;print('PASS '..name)else failed=failed+1;print('FAIL '..name..': '..tostring(why))end end
local function backend()
 if not arg[1]then return dofile('mod/Scripts/thermal_backend.lua')end
 local h=assert(io.open(arg[1],'rb'));local s=h:read('*a');h:close();return assert(load(s,'@mod/Scripts/thermal_backend.lua'))()
end
local function fixture()
 local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.ready.componentCaptureBatch=true
 f.hook=function()f.clock=f.clock+.009 end
 local dispatch=f.dispatch
 f.dispatch=function(op,scope,...)
  local a=table.pack(...)
  if op=='componentFields'and a[2]==f.heldToken and a[3]=='release'then
   if not f.inBatch then f.events[#f.events+1]={op=op,scope=scope,args=a};f.hook()end
   return{ok=false,reason='component_field:status=9;host=0',owned=3,retryable=true}
  end
  return dispatch(op,scope,...)
 end
 f.backend=backend().new(f.dispatch,{cooperative=true,fieldOnly=true,eventDrivenFields=true,nativeCandidateQueue=true,clock=function()return f.clock end});f.active()
 function f.tick()f.now=(f.now or 0)+1/30;f.step(f.now)end
 function f.wait(fn,n)for i=1,n or 900 do if fn()then return i-1 end;f.tick()end end
 f.rootProofs={}
 function f.add(n,root,background,distance)
  local rows={}
  for _=1,n do
   local row=f.record(1,root);rows[#rows+1]=row;local original
   for _,p in pairs(f.proofs)do if p.identity.object==row.mesh then original=p;break end end
   local shared=f.rootProofs[root]
   if shared then row.ownership.owner=shared.owner;original.owner=shared.owner;original.root=shared.root;original.rootToken=shared.rootToken
   else f.rootProofs[root]=original end
   local record=f.discovery(row);record.nativeBackground=background
   check(f.backend:offerComponent(record,'clothing',distance or 40^2))
  end
  return rows
 end
 function f.hot(rows)
  return f.wait(function()
   if f.backend:status().logicalPhasePending then return false end
   for _,row in ipairs(rows)do if not row.mesh.bRenderCustomDepth then return false end end
   return true
  end)
 end
 return f
end
test('healthy whole root demotes while unrelated hierarchy preparation remains',function()
 local f=fixture();local root={};local rows=f.add(8,root);check(f.hot(rows))
 check(f.backend:setAreaPreparing(true));local before=#f.events
 check(f.backend:setRootBackground(root,true),'healthy owned root needs no native recreation')
 check(#f.events==before and f.backend:status().backgroundRecords==8 and f.backend:status().backgroundRoots==1)
 for _,r in ipairs(rows)do check(r.mesh.bRenderCustomDepth)end
 check(f.backend:setRootBackground(root,false));check(f.backend:status().backgroundRecords==0 and #f.events==before)
end)
test('an unarmed root has no preparation exception or partial flags',function()
 local f=fixture();local root={};f.add(3,root);check(f.backend:setAreaPreparing(true))
 local before=#f.events;local ok,why=f.backend:setRootBackground(root,true)
 check(not ok and why=='root not ready');check(#f.events==before and f.backend:status().backgroundRecords==0)
end)
test('one newly queued part denies the whole healthy-root exception',function()
 local f=fixture();local root={};local rows=f.add(4,root);check(f.hot(rows));f.add(1,root)
 check(f.backend:setAreaPreparing(true));check(not f.backend:setRootBackground(root,true))
 check(f.backend:status().backgroundRecords==0)
end)
test('retired and unknown roots cannot report a successful demotion',function()
 local f=fixture();check(not f.backend:setRootBackground({},true))
 local root={};local rows=f.add(1,root);check(f.hot(rows));check(f.backend:retireRoot(root,'departed'))
 check(not f.backend:setRootBackground(root,true)and f.backend:status().backgroundRecords==0)
end)
test('entered callback yields a transient pending reason without metadata mutation',function()
 local f=fixture();local root={};local rows=f.add(1,root);check(f.hot(rows));local observed
 f.hook=function(op)
  f.clock=f.clock+.009
  if not observed then local ok,why=f.backend:setRootBackground(root,true);observed={ok,why}end
 end
 check(f.backend:audit(f.discovery(rows[1])));check(f.wait(function()return observed end,60))
 check(observed[1]==false and observed[2]=='pending'and f.backend:status().backgroundRecords==0)
end)
test('background part reservation counts queued and held debt before demotion',function()
 local f=fixture();local oldRoot={};local old=f.add(1,oldRoot,true);check(f.hot(old));local oldToken
 for token,p in pairs(f.proofs)do if p.identity.object==old[1].mesh then oldToken=token end end
 f.heldToken=oldToken
 check(f.backend:retireRoot(oldRoot,'held old root'))
 check(f.wait(function()return f.backend:status().rootCleanupDebt>0 and not f.backend:status().logicalPhasePending end,180))
 f.add(376,{},true,200^2)
 local root={};local rows=f.add(8,root,false,3^2);check(f.hot(rows))
 -- 8 active FG + 1 held BG + 376 queued BG = 385 charged records.
 check(f.backend:setAreaPreparing(true));local before=#f.events
 local ok,why=f.backend:setRootBackground(root,true)
 check(not ok and why=='background reserve/foreground readiness')
 check(f.backend:status().liveRecords==385 and f.backend:status().backgroundRecords==377 and #f.events==before)
 check(not f.backend:sourceRootClosed(oldRoot)and not f.nativeRetired[oldToken])
end)
test('400 existing healthy FG records may demote only a BG-safe whole root',function()
 local f=fixture();local root,other={},{};local rows=f.add(8,root);local rest=f.add(392,other)
 check(f.hot(rows)and f.hot(rest));check(f.backend:setAreaPreparing(true));local before=#f.events
 check(f.backend:setRootBackground(root,true),'no allocation is needed for existing fields at live400')
 check(f.backend:status().liveRecords==400 and f.backend:status().backgroundRecords==8 and #f.events==before)
 check(not f.backend:setRootBackground(other,true),'all-or-none BG400 exceeds unchanged384')
 check(f.backend:status().backgroundRecords==8 and #f.events==before)
end)
test('81 existing roots may demote within the unchanged 80 BG root reserve',function()
 local f=fixture();local roots,rows={},{}
 for i=1,81 do roots[i]={};rows[i]=f.add(1,roots[i])[1]end
 check(f.hot(rows));check(f.backend:setAreaPreparing(true));local before=#f.events
 for i=1,80 do check(f.backend:setRootBackground(roots[i],true))end
 check(not f.backend:setRootBackground(roots[81],true),'BG root81 still exceeds80')
 check(f.backend:status().liveRoots==81 and f.backend:status().backgroundRoots==80 and #f.events==before)
end)
test('metadata retention cannot extend the existing total 96-root envelope',function()
 local f=fixture();local roots,rows={},{}
 for i=1,97 do roots[i]={};rows[i]=f.add(1,roots[i])[1]end
 check(f.hot(rows));check(not f.backend:setRootBackground(roots[1],true))
 check(f.backend:status().backgroundRoots==0 and f.backend:status().liveRoots==97)
end)
print(string.format('RESULT root-retention passed=%d failed=%d',passed,failed));assert(failed==0,'root retention contracts failed')
