-- Stable saved IDs: v9/v10 modes 0..8 keep their meaning.
-- NIR/SWIR are visible-light camera approximations, not spectral simulation.
local M={max=15,count=16}
M.modes={
    [0]={name='Off'},
    [1]={name='Night Vision',exposure=2,gamma=1.2},
    [2]={name='NIR',exposure=1.25,gamma=1.15},
    [3]={name='White Hot',thermal=true},
    [4]={name='Black Hot',thermal=true},
    [5]={name='Rainbow',thermal=true},
    [6]={name='Ironbow',thermal=true},
    [7]={name='Lava',thermal=true},
    [8]={name='Graded Fire',thermal=true},
    [9]={name='Fusion',thermal=true,fusion=true},
    [10]={name='SWIR',exposure=.5,gamma=1.1},
    [11]={name='Red Hot / High Contrast',thermal=true},
    [12]={name='IR LED',exposure=.5,gamma=1.15,illuminator=true},
    [13]={name='Arctic',thermal=true},
    [14]={name='Sepia',thermal=true},
    [15]={name='Coverage diagnostic (temporary)',thermal=true},
}
-- Stable saved IDs remain usable by internal diagnostic tools. Product menus
-- expose the supported camera/thermal paths, not spectral approximations or
-- the signed-depth coverage diagnostic.
M.publicIds={0,1,3,4,5,6,7,8,9,11,13,14}
function M.normalize(mode)
    if mode==2 or mode==10 or mode==12 then return 1 end
    if mode==15 then return 3 end
    return mode
end
function M.nextPublic(mode,direction)
    mode=M.normalize(mode)
    for i,value in ipairs(M.publicIds)do
        if value==mode then return M.publicIds[(i-1+direction)%#M.publicIds+1]end
    end
    return 0
end
function M.valid(mode)return type(mode)=='number' and mode%1==0 and M.modes[mode]~=nil end
function M.needsTargets(mode)return M.valid(mode) and M.modes[mode].thermal==true end
return M
