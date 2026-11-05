-- Actual field-only scheduler at its existing512-component ceiling.
local h=assert(io.open('tests/thermal_delayed_extinction_test.lua','rb'));local source=h:read('*a');h:close()
local prefix=assert(source:match("^(.-)\ntest%('late exact old%-slot"))
local H=assert(load(prefix..'\nreturn {fixture=fixture,held=held}','@tests/thermal_delayed_extinction_test.lua'))()
local function check(v,m)assert(v,m or'check failed')end
local f=H.fixture();local peers={}
for i=1,511 do
 peers[i]=f.record(1,'one-crowd-root');check(f.backend:offerComponent(f.discovery(peers[i]),'clothing',4000^2+i))
end
for _=1,1800 do
 local count=0;for _,row in ipairs(peers)do if row.mesh.bRenderCustomDepth then count=count+1 end end
 if count==511 and not f.backend:status().logicalPhasePending then break end
 f.publish();f.tick();check(f.backend:status().liveRecords<=512 and f.backend:status().liveRoots<=96)
end
for _,row in ipairs(peers)do check(row.mesh.bRenderCustomDepth,'fresh peers must keep ordinary finite progress')end
check(f.backend:status().liveRecords==512,'old held debt still consumes the last physical slot')
local row=f.fresh();check(not f.reoffer(),'same address stays fenced before exact native retirement')
local overflow=f.record(1,{});check(not f.backend:offerComponent(f.discovery(overflow),'skin',1),'held extinction debt cannot mint capacity')
local captures=f.backend:status().captureCalls
f.old.mesh.alive=false;f.extinct=true;local hot
for frame=1,120 do
 f.publish();f.reoffer();f.tick();check(f.backend:status().liveRecords<=512 and f.backend:status().liveRoots<=96)
 if row.mesh.bRenderCustomDepth then hot=frame;break end
end
check(hot and hot<=90 and f.backend:status().liveRecords==512,'only a positive old-ticket ACK reclaims one exact slot')
check(f.backend:status().captureCalls==captures+1 and f.entry.activeDebtRetries==3 and f.releaseCalls==4)
for _,peer in ipairs(peers)do check(peer.mesh.bRenderCustomDepth,'settlement cannot revoke independent healthy leases')end
print('MODEL quota512 replacementHotUpdates='..hot..' healthyPeers=511 liveRecords='..f.backend:status().liveRecords..' oldReleaseCalls='..f.releaseCalls)
print('PASS exact delayed extinction preserves512/96 quotas and independent healthy ownership')
