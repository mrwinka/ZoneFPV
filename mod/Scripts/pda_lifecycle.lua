-- ClientRestart can replace UI ownership without changing the PC address.
-- The native hook only records an epoch. Cache disposal runs on EngineTick;
-- no UObject, hook parameter or old UI handle is read from the callback.
local M={}
local path='/Script/Engine.PlayerController:ClientRestart'
function M.new(opts)
    opts=opts or {}
    local self={nextProbe=0,epoch=0,consumed=0,ready=false}
    local function restarted()self.epoch=self.epoch+1 end
    function self:update(now)
        if not self.ready and now>=self.nextProbe then
            self.nextProbe=now+2
            local register=opts.registerHook or RegisterHook
            if type(register)=='function'then
                local ok,pre,post=pcall(register,path,restarted)
                if ok and type(pre)=='number'and type(post)=='number'then
                    self.ready=true;self.pre,self.post=pre,post
                    if opts.log then opts.log('PDA: ClientRestart cache invalidation armed')end
                elseif not self.reported then
                    self.reported=true
                    if opts.log then opts.log('PDA: ClientRestart observer pending; owner/context checks remain active')end
                end
            end
        end
        if self.epoch~=self.consumed then
            self.consumed=self.epoch
            return 'ClientRestart'
        end
    end
    return self
end
return M
