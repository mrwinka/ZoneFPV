-- Independent fresh controller evidence may retain only an already owned
-- pilot hold; never renew the action lease or synthesize a new press.
local M=dofile('mod/Scripts/held_actions.lua')
local p={connected=true,focused=true,axes={0,0,0,0,0,0,65535,0},buttons=1}
local function witness(sample,reason,owned,mode,binding,packet)
    return M.pilotContinuity(packet,sample,reason or 'sequence_lease_expired',owned~=false,mode or 1,binding or 3021)
end
local w=assert(witness(p));assert(w.sourceHeld==2 and w.active==false and w.focused==false)
assert(not w.pilotHeld,'witness must not become a new eligible action')
for _,reason in ipairs({'packet_invalid','packet_unavailable','epoch_stale','producer_restart_prime','slot_epoch_regressed'})do
    assert(not witness(p,reason),'only an expired action sequence has this alternate source')
end
assert(not witness(p,nil,false));assert(not witness(p,nil,true,0))
for _,key in ipairs({'staleInput','paused','menu'})do p[key]=true;assert(not witness(p));p[key]=nil end
p.connected=false;assert(not witness(p));p.connected=true
p.focused=false;assert(not witness(p));p.focused=true
for _,code in ipairs({65,1128,2001,0})do assert(not witness(p,nil,true,1,code),'unpublished physical sources fail closed')end
assert(witness(p,nil,true,1,1001));assert(not witness(p,nil,true,1,1002))
p.axes[7]=37535;assert(not witness(p));p.axes[7]=37536;assert(witness(p))
p.axes[7]=28000;assert(not witness(p,nil,true,1,3019))
p.axes[7]=27999;assert(witness(p,nil,true,1,3019))
p.axes[7]=20000;assert(not witness(p,nil,true,1,3020))
p.axes[7]=20001;assert(witness(p,nil,true,1,3020))
p.axes[7]=45535;assert(not witness(p,nil,true,1,3020));p.axes[7]=65535
local real={ready=true};assert(witness(p,nil,true,1,3021,real)==real)
local guard=M.new();local modes,keys={},{}
for i,name in ipairs(M.names)do modes[name]=1;keys[i]=i+64 end
keys[2]=3021
local state=guard:update(w,true,0,modes,keys,false,false,true)
assert(not state.pilot,'a witness cannot acquire a hold without the prior reducer level')
guard:clear();guard:update({ready=true,focused=true,active=true,sourceHeld=0},true,.1,modes,keys)
guard:update({ready=true,focused=true,active=true,sourceHeld=255,pilotHeld=true,resetHeld=true,
    collectHeld=true,grenadeDropHeld=true,visionHeld=true},true,.2,modes,keys)
state=guard:update(w,true,.3,modes,keys,false,false,true)
assert(state.pilot and not state.pressed.pilot and not state.released.pilot)
for _,name in ipairs(M.names)do
    if name~='pilot'then assert(not state[name] and not state.pressed[name] and not state.pulse[name])end
end

-- Run the actual main input/action block through the existing lifecycle adapter.
local rawDofile,rawPrint=dofile,print
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local f=rawDofile('tests/lifecycle_test.lua');ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local function named(root,wanted,seen)
    if type(root)~='function'then return end
    seen=seen or {};if seen[root]then return end;seen[root]=true
    local children={}
    for i=1,100 do
        local name,value=debug.getupvalue(root,i);if not name then break end
        if name==wanted then return value,i,root end
        if type(value)=='function'then children[#children+1]=value end
    end
    for _,child in ipairs(children)do local v,i,o=named(child,wanted,seen);if v~=nil then return v,i,o end end
end
local function set(name,value)
    local _,i,o=named(f.tick,name);assert(i,'main upvalue '..name);assert(debug.setupvalue(o,i,value)==name)
end
local ok,err=pcall(function()
    print=function(message)if arg[2]=='--trace'then rawPrint(message)end end
    f.reset({bindings='117 3021 120 0 0 0 0 0',actionModes='2 0 1 0 0 0 0 0 0'})
    local inputSequence=0
    set('readFrameInput',function()
        inputSequence=inputSequence+1
        return {seq=inputSequence,time=100000,connected=true,focused=true,menu=false,
            axes={32767,32767,0,32767,0,0,p.axes[7],0},buttons=0}
    end)
    local line='5 1 100000 1 0 0 0 0 0 0 0 0 0 1'
    local reader=rawDofile('mod/Scripts/action_bindings.lua').new(function()return line end,function()return f.state().clock end,function()return 100 end)
    set('readActions',function()
        local a,r=reader()
        if arg[2]=='--trace'then rawPrint('action '..tostring(r)..' active='..tostring(a and a.active)..' hold='..tostring(a and a.pilotHeld)..' source='..tostring(a and a.sourceHeld))end
        return a,r
    end)
    if arg[1]=='--without-fix'then
        local h=assert(named(f.tick,'heldActions'));h.pilotContinuity=function(_,packet)return packet end
    end
    f.tick();f.advance(.12);line='5 2 100000 1 0 0 0 0 0 0 0 0 2 2';f.advance(.12)
    if arg[2]=='--trace'then
        local m=assert(named(f.tick,'actionModes'));local k=assert(named(f.tick,'pilot'))
        rawPrint('mode='..tostring(m.pilot)..' key='..tostring(k.keys[2])..' allowed='..tostring(named(f.tick,'lastActionAllowed'))..' pending='..tostring(named(f.tick,'pilotHoldPending')))
    end
    local s=f.state();assert(s.spawned==1 and s.pc.view==s.camera,'physical pilot press must start owned flight')
    f.advance(.3);s=f.state()
    assert(s.destroyed==0 and s.pc.view==s.camera,'18:36:21 regression: fresh high pilot axis must not become a release when only action sequence expires')
    -- The stale action channel remains expired: the witness cannot renew it.
    local no,reason=reader();assert(no==nil and reason=='sequence_lease_expired')
    -- Recovery primes new actions while preserving this established pilot hold.
    line='5 3 100000 1 0 9 9 9 9 9 9 9 255 3';f.tick()
    s=f.state();assert(s.destroyed==0 and s.pc.view==s.camera)
    line='5 4 100000 1 0 9 9 9 9 9 9 9 2 4';f.tick()
    p.axes[7]=0;f.advance(.3);s=f.state()
    assert(s.destroyed==1 and s.pc.view==s.pawn,'fresh physical pilot release still exits immediately')
    f.restored()
end)
f.cleanup();print=rawPrint;assert(ok,err)
print('PASS actual main: fresh controller retains only owned pilot across action lease expiry, stale actions remain rejected, recovery primes and physical release restores character')
