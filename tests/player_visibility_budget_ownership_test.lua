-- Execute the unchanged ownership suite through resumable transactions.
local rawDofile=dofile
local source=arg[1]or'mod/Scripts/player_visibility.lua'
dofile=function(path)
    if path~='mod/Scripts/player_visibility.lua'then return rawDofile(path)end
    local module=rawDofile(source);local update=module.update;local clock=0
    module.clock=function()clock=clock+.001;return clock end
    module.update=function(s,now)
        update(s,now,4)
        for _=1,1000 do
            if not module.pending(s)then return end
            update(s,now,4)
        end
        error('resumable ownership cycle did not complete')
    end
    return module
end
local ok,err=pcall(rawDofile,'tests/player_visibility_test.lua')
dofile=rawDofile;assert(ok,err)
print('PASS unchanged ownership suite through resumable EngineTick-sized passes')
