-- Passive source diagnostics do not prove live World Partition residency.
local overlay=dofile('mod/Scripts/scan_overlay.lua')
overlay.nativeBridge=nil;overlay.view=nil
local function object(fields)
    local value=fields or{};function value:IsValid()return not self.invalid end;return value
end
local n=0
local function test(name,fn)fn();n=n+1;print('PASS '..name)end
test('absent and throwing engine getters remain unavailable without fallback methods',function()
    local absent=object();local row=overlay.streamingSourceSnapshot(absent)
    assert(row.state=='getter_unavailable'and row.enabled==nil and row.location==nil and row.rotation==nil)
    local enabled,location=0,0
    local throwing=object({IsStreamingSourceEnabled=function()enabled=enabled+1;error('missing reflected method')end,
        GetStreamingSourceLocationAndRotation=function()location=location+1;error('unsupported getter')end})
    row=overlay.streamingSourceSnapshot(throwing)
    assert(row.state=='getter_unavailable'and enabled==1 and location==1)
    throwing.invalid=true;row=overlay.streamingSourceSnapshot(throwing)
    assert(row.state=='controller_unavailable'and enabled==1 and location==1,'invalid controller grants no getter calls')
end)
test('out parameters retain only finite primitive source coordinates and rotation',function()
    local enabled,location=0,0
    local controller=object({IsStreamingSourceEnabled=function()enabled=enabled+1;return false end,
        GetStreamingSourceLocationAndRotation=function(_,p,r)
            location=location+1;p.X,p.Y,p.Z=100,200,-300;r.Pitch,r.Yaw,r.Roll=10,20,30
        end})
    local row=overlay.streamingSourceSnapshot(controller)
    assert(row.state=='ready'and row.enabled==false and row.location.X==100 and row.location.Z==-300 and row.rotation.Yaw==20)
    assert(enabled==1 and location==1)
    controller.GetStreamingSourceLocationAndRotation=function(_,p,r)p.X,p.Y,p.Z=0/0,0,0;r.Pitch,r.Yaw,r.Roll=0,0,math.huge end
    row=overlay.streamingSourceSnapshot(controller)
    assert(row.state=='getter_unavailable'and row.location==nil and row.rotation==nil,'non-finite outputs cannot enter diagnostics')
end)
test('source getters run exactly once per existing residency diagnostic interval',function()
    local rawOpen=io.open
    io.open=function(_,mode)
        if mode=='r'then return nil end
        return {write=function()return true end,close=function()return true end}
    end
    local enabled,location=0,0
    local controller=object({IsStreamingSourceEnabled=function()enabled=enabled+1;return true end,
        GetStreamingSourceLocationAndRotation=function(_,p,r)
            location=location+1;p.X,p.Y,p.Z=1000,2000,3000;r.Pitch,r.Yaw,r.Roll=1,2,3
        end})
    local function actor(x,y,z)return object({K2_GetActorLocation=function()return {X=x,Y=y,Z=z}end})end
    local s={pc=controller,pawn=actor(1000,2000,-2000),camera=actor(1000,2000,3000),
        movement=object({MovementMode=0,IsComponentTickEnabled=function()return true end}),
        worldExperiments={options={characters=true},markers={}},flight={p={x=10,y=20,z=30}}}
    local logs={};local writer=overlay.new('mock-streaming/',{}, {},function(line)logs[#logs+1]=line end)
    writer(0,s);assert(enabled==0 and location==0)
    writer(1.1,s);assert(enabled==1 and location==1)
    for frame=1,450 do writer(1.1+frame/100,s)end
    assert(enabled==1 and location==1,'high frequency publication cannot probe streaming getters')
    writer(6.2,s);assert(enabled==2 and location==2)
    local samples=0
    for _,line in ipairs(logs)do
        if line:find('NPC residency:',1,true)then
            samples=samples+1
            assert(line:find('wp_source_enabled=true',1,true)and line:find('wp_source_cm=1000,2000,3000',1,true)
                and line:find('wp_camera_gap_m=0.00',1,true)and line:find('wp_state=ready',1,true))
        end
    end
    assert(samples==2);io.open=rawOpen
end)
print('PASS '..n..' passive World Partition source contracts; injected getters only')
