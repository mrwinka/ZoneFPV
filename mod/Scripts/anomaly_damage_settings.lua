-- Independent anomaly-to-drone damage coefficient. Existing saves keep1x;
-- it does not alter collision damage, attacks, anomaly actors or player HP.
local M={default=1}
function M.value(v)
    return type(v)=='number'and v==v and v>=0 and v<=5 and v or M.default
end
function M.parse(text)
    if type(text)~='string'or #text>24 then return end
    local token=text:match('^([%d%.]+)%s*$')
    if not token or not(token:match('^%d+$')or token:match('^%d+%.%d+$'))then return end
    local value=tonumber(token)
    if value and value>=0 and value<=5 then return value end
end
function M.load(root)
    local f=io.open(root..'anomaly-damage-settings.txt','r');if not f then return M.default end
    local value=M.parse(f:read(25));f:close();return value or M.default
end
function M.save(root,text)
    local value=M.parse(text);if value==nil then return false end
    local f=io.open(root..'anomaly-damage-settings.txt','w');if not f then return false end
    local wrote=f:write(string.format('%.6f\n',value));local closed=f:close()
    return not not(wrote and closed),value
end
return M
