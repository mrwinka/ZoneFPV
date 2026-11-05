-- Rate equations checked against Betaflight 4.5.2 src/main/fc/rc.c,
-- applyBetaflightRates / applyActualRates (lines 155-200), and
-- fc/controlrate_profile.c ratesSettingLimits and fc/rc_controls.h rate limits.
-- Raw CLI integer units are kept.
-- https://github.com/betaflight/betaflight/blob/4.5.2/src/main/fc/rc.c
local M={source='https://github.com/betaflight/betaflight/blob/4.5.2/src/main/fc/rc.c',version='4.5.2'}
local function finite(v)return type(v)=='number' and v==v and math.abs(v)<math.huge end
local function clamp(v,a,b)return math.max(a,math.min(b,v))end
local axes={'roll','pitch','yaw'}
function M.defaults(model)
    local p={model=model or 'LEGACY'}
    for _,axis in ipairs(axes)do p[axis]={rcRate=p.model=='BETAFLIGHT' and 100 or 7,superRate=p.model=='BETAFLIGHT' and 70 or 67,expo=0,limit=1998}end
    return p
end
function M.validate(p)
    if type(p)~='table'or(p.model~='LEGACY'and p.model~='ACTUAL'and p.model~='BETAFLIGHT')then return false end
    for _,axis in ipairs(axes)do
        local a=p[axis];if type(a)~='table'then return false end
        for _,name in ipairs({'rcRate','superRate','expo','limit'})do if not finite(a[name])or a[name]%1~=0 or a[name]<0 then return false end end
        if a.rcRate>(p.model=='ACTUAL'and 200 or 255)or a.superRate>(p.model=='BETAFLIGHT'and 100 or 200)or a.expo>100 or a.limit<200 or a.limit>1998 then return false end
    end
    return true
end
function M.degrees(p,axis,stick,legacyRate,legacyExpo,deadband)
    if not finite(stick)then return 0 end
    local x=clamp(stick,-1,1);local db=finite(deadband)and clamp(deadband,0,.25)or 0
    if math.abs(x)<=db then return 0 end
    x=(x<0 and -1 or 1)*(math.abs(x)-db)/(1-db)
    if not p or p.model=='LEGACY'then return (legacyRate or 650)*((1-(legacyExpo or .35))*x+(legacyExpo or .35)*x*x*x)end
    local a=p[axis];if not a then return 0 end
    local magnitude=math.abs(x);local e=a.expo/100;local result
    if p.model=='ACTUAL'then
        local center=a.rcRate*10
        result=x*center+math.max(0,a.superRate*10-center)*magnitude*(x^5*e+x*(1-e))
    elseif p.model=='BETAFLIGHT'then
        local shaped=x*magnitude^3*e+x*(1-e)
        local rc=a.rcRate/100;if rc>2 then rc=rc+14.54*(rc-2)end
        result=200*rc*shaped/clamp(1-magnitude*a.superRate/100,.01,1)
    else return 0 end
    return clamp(result,-a.limit,a.limit)
end
function M.angularVelocity(p,axis,stick,legacyRate,legacyExpo,deadband)return math.rad(M.degrees(p,axis,stick,legacyRate,legacyExpo,deadband))end
-- Data only: a bounded single-rate-profile CLI excerpt. Unknown commands and
-- unrelated set keys are counted and ignored; no command is ever executed.
-- Multiple rateprofile blocks are rejected instead of silently mixing profiles.
function M.importCLI(text,base)
    if type(text)~='string'or #text>32768 or text:find('%z')then return nil,'size_or_binary' end
    local p=M.defaults(base and base.model or 'ACTUAL')
    if base then for _,axis in ipairs(axes)do for key,v in pairs(base[axis])do p[axis][key]=v end end end
    local seen,assigned,ignored,blocks={},0,0,0
    for line in (text..'\n'):gmatch('(.-)\n')do
        if #line>512 then return nil,'line_too_long'end
        line=line:gsub('\r$',''):gsub('#.*$',''):match('^%s*(.-)%s*$')
        if line~=''then
            if line:match('^rateprofile')then local selected=line:match('^rateprofile%s+(%d+)$');if not selected or #selected>1 or tonumber(selected)>5 then return nil,'rateprofile_syntax'end;blocks=blocks+1;if blocks>1 then return nil,'multiple_rateprofiles'end
            else
                local key,value=line:match('^set%s+([a-z_]+)%s*=%s*([%w_]+)%s*$')
                local axis,suffix;if key then axis,suffix=key:match('^(%a+)_(.+)$')end
                local field=({rc_rate='rcRate',srate='superRate',expo='expo',rate_limit='limit'})[suffix]
                if key=='rates_type'or(field and(axis=='roll'or axis=='pitch'or axis=='yaw'))then
                    if seen[key]and seen[key]~=value then return nil,'conflicting_duplicate'end
                    if not seen[key]then assigned=assigned+1 end;seen[key]=value
                    if key=='rates_type'then if value~='ACTUAL'and value~='BETAFLIGHT'then return nil,'unsupported_model'end;p.model=value
                    else if not value:match('^%d+$')or #value>4 then return nil,'invalid_integer'end;p[axis][field]=tonumber(value)end
                elseif line:match('^set%s+(rates_type)%s*=')or line:match('^set%s+[a-z]+_rc_rate%s*=')or line:match('^set%s+[a-z]+_srate%s*=')or line:match('^set%s+[a-z]+_expo%s*=')or line:match('^set%s+[a-z]+_rate_limit%s*=')then return nil,'invalid_assignment'
                else ignored=ignored+1 end
            end
        end
    end
    if assigned==0 then return nil,'no_supported_fields'end
    if not seen.rates_type then return nil,'rates_type_required'end
    if not M.validate(p)then return nil,'out_of_range'end
    return p,{assigned=assigned,ignored=ignored}
end
return M
