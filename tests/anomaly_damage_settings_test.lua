local M=dofile('mod/Scripts/anomaly_damage_settings.lua')
local bytes,opens,writes=nil,0,0
local failOpen,failWrite,failClose=false,false,false
local original=io.open
io.open=function(path,mode)
    assert(path=='fixture/anomaly-damage-settings.txt');opens=opens+1
    if failOpen or(mode=='r'and bytes==nil)then return end
    return {read=function(_,n)return bytes:sub(1,n)end,
        write=function(_,v)writes=writes+1;if failWrite then return end;bytes=v;return true end,
        close=function()if not failClose then return true end end}
end
local ok,why=xpcall(function()
    assert(M.load('fixture/')==1)
    for _,v in ipairs({'0','0.125','2.75','5'})do
        local saved,value=M.save('fixture/',v);assert(saved and value==tonumber(v))
        assert(M.load('fixture/')==tonumber(v) and bytes==string.format('%.6f\n',tonumber(v)))
    end
    local previous,oldWrites,oldOpens=bytes,writes,opens
    for _,bad in ipairs({'-1','5.00001','nan','inf','1e0','1 2','0\ncommand','1..0',''})do
        assert(not M.save('fixture/',bad)and bytes==previous)
    end
    assert(writes==oldWrites and opens==oldOpens,'invalid values may not open/truncate the saved setting')
    for _,bad in ipairs({'-1','6','nan','0'..string.rep(' ',25)})do bytes=bad;assert(M.load('fixture/')==1)end
    assert(M.value(0)==0 and M.value(5)==5 and M.value(0/0)==1 and M.value(math.huge)==1)
    failOpen=true;assert(not M.save('fixture/','2'));failOpen=false
    failWrite=true;assert(not M.save('fixture/','2'));failWrite=false
    failClose=true;assert(not M.save('fixture/','2'));failClose=false
end,debug.traceback)
io.open=original;assert(ok,why)
print('PASS anomaly scalar: default1, zero/fraction/max roundtrip, strict grammar, no invalid truncation, explicit write failures')
