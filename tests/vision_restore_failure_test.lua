ZONEFPV_VISION_FIXTURE_ONLY=true
local f=dofile('tests/vision_test.lua');ZONEFPV_VISION_FIXTURE_ONLY=nil
local v=f.vision;local s,pp=f.session();f.ready(s,1)
local values={};for k,x in pairs(pp)do values[k]=x;pp[k]=nil end
local fail=true
setmetatable(pp,{__index=values,__newindex=function(_,k,x)
 if k=='ColorGradingLUT'and x==nil and fail then fail=false;error('typed ObjectProperty write rejected once')end
 values[k]=x
end})
v.apply(s,0,f.log)
assert(s.vision and s.vision.legacyStopping,'restoration failure must retain owned camera transaction')
assert(pp.bOverride_ColorGradingLUT==false,'failed value setter cannot leave owned override active')
v.update(s,1)
assert(s.vision==nil and pp.bOverride_ColorGradingLUT==false,'retry must complete typed null restoration')
print('PASS actual vision nullable setter failure retains ownership, disables its override and restores on next update')
