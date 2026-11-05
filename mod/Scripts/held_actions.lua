-- Level actions require an eligible fresh source; repeats never catch up after
-- a menu/pause/stall and never replay a switch held across an in-game menu.
local M={names={'menu','pilot','reset','collect','flashlight','cameraDown','grenadeDrop','vision'},
    intervals={collect=.35,grenadeDrop=.25}}
-- The independent controller packet has already passed main's250ms sequence,
-- epoch and device guards. It may witness only an existing pilot hold when
-- the separate action exchange stalls; it cannot acquire/replay any action.
function M.pilotContinuity(packet,sample,reason,owned,mode,binding)
    if packet or reason~='sequence_lease_expired' or not owned or mode~=1
        or not sample or sample.connected~=true or sample.focused~=true
        or sample.menu or sample.paused or sample.staleInput
        or type(binding)~='number' or binding%1~=0 then return packet end
    local held=false
    if binding>=3001 and binding<=3024 then
        local value=sample.axes and sample.axes[math.floor((binding-3001)/3)+1]
        if type(value)~='number' or value~=value or value<0 or value>65535 then return packet end
        local position=(binding-3001)%3
        -- Match RuntimeActions::axisHeld's release regions for a held switch.
        held=position==0 and value<28000 or position==2 and value>37535
            or position==1 and value>20000 and value<45535
    elseif binding>=1001 and binding<=1032 then
        local buttons=sample.buttons
        if type(buttons)~='number' or buttons%1~=0 or buttons<0 or buttons>4294967295 then return packet end
        held=(buttons & (1 << (binding-1001)))~=0
    end
    if held then
        return {ready=true,focused=false,active=false,sourceHeld=2,pilotHeld=false,
            controllerPilotContinuity=true}
    end
    return packet
end
function M.new()
    local previous,blocked,nextRepeat={},{},{}
    local menuVision=false
    return {pilotContinuity=function(_,...)return M.pilotContinuity(...)end,
        clear=function()previous={};blocked={};nextRepeat={};menuVision=false end,
        update=function(_,packet,allowed,now,modes,keys,suspended,visualMenu,pilotPause)
            local result={pressed={},released={},pulse={}}
            local eligible=allowed and packet and packet.ready and packet.focused and packet.active~=false
                and type(now)=='number'and now==now and math.abs(now)<math.huge
            -- A bounded axis-only wait does not invalidate an independently
            -- fresh action source. Keep existing levels without new actions.
            local continuity=not eligible and suspended and packet and packet.ready and packet.focused and packet.active~=false
                and type(now)=='number'and now==now and math.abs(now)<math.huge
            for i,name in ipairs(M.names)do
                local raw=not not(packet and packet[name..'Held'])
                local source=packet and type(packet.sourceHeld)=='number'and (packet.sourceHeld & (1 << (i-1)))~=0 or raw
                -- Opening the owned F6 menu pauses controls, not an already
                -- held camera effect. Keep only that visual level from a
                -- fresh physical source; a new menu press never arms it.
                local visual=name=='vision'and packet and packet.ready and modes[name]==1 and keys[i]~=0
                    and type(now)=='number'and now==now and math.abs(now)<math.huge
                if name=='vision'then
                    menuVision=not not(visual and source and (menuVision or visualMenu and previous[name]))
                    if menuVision then raw=source end
                end
                -- A paused owned flight may retain its established pilot
                -- hold from the helper's independently sampled physical bit.
                -- No new paused press or another action can gain eligibility.
                local pilot=name=='pilot'and pilotPause and previous[name]and packet and packet.ready
                    and modes[name]==1 and keys[i]~=0 and type(now)=='number'and now==now and math.abs(now)<math.huge
                if pilot then raw=source end
                local keep=continuity or name=='vision'and menuVision or pilot
                if not eligible and not keep then blocked[name]=blocked[name]or source or previous[name]
                elseif keep and not previous[name]and source then blocked[name]=true
                elseif not source then blocked[name]=false end
                local held=not not((eligible or keep and previous[name])and not blocked[name]and modes[name]==1 and keys[i]~=0 and raw)
                result[name]=held;result.pressed[name]=held and not previous[name]or false
                result.released[name]=not held and previous[name]or false
                local interval=M.intervals[name]
                if interval and held and eligible then
                    if not previous[name]or not nextRepeat[name]or now>=nextRepeat[name]then
                        result.pulse[name]=true;nextRepeat[name]=now+interval
                    end
                else nextRepeat[name]=nil end
                previous[name]=held
            end
            return result
        end}
end
return M
