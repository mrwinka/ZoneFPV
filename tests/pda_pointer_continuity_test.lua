-- Actual menu + navigation parser; native widgets/geometry and disk exchange are fixture boundaries.
local file=assert(io.open('tests/pda_menu_test.lua','rb'));local fixture=file:read('a');file:close()
local prefix=assert(fixture:match('^(.-)\nlocal menu=setup%(%)'))
local loader="local f=assert(io.open(arg[1]or'mod/Scripts/pda_menu.lua'));local body=f:read('a');f:close();local M=assert(load(body,'@mod/Scripts/pda_menu.lua'))()"
prefix=prefix:gsub("local M=dofile%(arg%[1%] or 'mod/Scripts/pda_menu.lua'%)",function()return loader end,1)
local oldDofile=dofile
if arg[2]then dofile=function(path)
 if path=='mod/Scripts/pda_navigation_keys.lua'then local f=assert(io.open(arg[2]));local b=f:read('a');f:close();return assert(load(b,'@mod/Scripts/pda_navigation_keys.lua'))()end
 return oldDofile(path)
end end
local body=[=[
local OSD=dofile('mod/Scripts/pda_osd.lua')
local Navigation=dofile('mod/Scripts/pda_navigation_keys.lua')
local count=0
local function near(a,b)return math.abs(a-b)<1e-9 end
local function check(name,fn)fn();count=count+1;print('PASS '..name)end
local function fixture(size)
 local s={time=0,publication=0,mouse=false,mouseSeq=0,focus=true,epoch=1700000000,mode='normal',writes=0,logs={},reads=0,geometryReads=0}
 local provider=Navigation.new(function()
  s.reads=s.reads+1;if s.mode=='throw'then error('sharing violation')end
  if s.mode=='missing'then return nil elseif s.mode=='invalid'then return 'partial packet'end
  return s.line
 end,function()return s.time end,function()return s.epoch end)
 local menu=setup(provider);s.menu=menu
 menu.opts.log=function(message)s.logs[#s.logs+1]=message end
 snapshot.osd=OSD.defaults();snapshot.osd.selectedItemID=3
 for _,e in ipairs(snapshot.osd.items)do e.visible=e.id==3 end
 snapshot.osd.items[4].size=size or 72
 menu.opts.osd={execute=function(action,v)
  if action=='selectItem'then snapshot.osd.selectedItemID=v.id
  elseif action=='position'then local e=snapshot.osd.items[v.id+1];e.x,e.y=v.x,v.y;s.writes=s.writes+1
  elseif action=='item'then snapshot.osd.items[v.id+1][v.field]=v.value;s.writes=s.writes+1
  else error(action)end;return true,'saved'
 end}
 local query=menu.geometry.query;menu.geometry.query=function(...)s.geometryReads=s.geometryReads+1;return query(...)end
 function s:tick(now,mouse)
  self.time=now;if mouse~=nil then self.mouse=mouse end
  if self.mode=='normal'and not self.cached then
   self.publication=self.publication+1
   local values=self.v1 and{1,self.publication,(self.stamp or self.epoch*1000),self.focus and 1 or 0,0,0,0,0,self.publication}
    or{2,self.publication,(self.stamp or self.epoch*1000),self.focus and 1 or 0,0,0,0,0,self.mouse and 1 or 0,self.mouseSeq,self.publication}
   self.line=table.concat(values,' ')
  end
  return menu:update(now,pc)
 end
 function s:aim(x,y)local g=menu.previewBody.geometry;pointer.X=g.x+x*g.width*g.scale;pointer.Y=g.y+y*g.height*g.scale end
 s:tick(0,false);assert(menu:requestOpen(.01,pc));menu.page,menu.section=2,2
 menu.previewBody.geometry={width=1000,height=600,x=-3440,y=-200,scale=1.5}
 menu.nextRefresh=0;s:tick(.12,false)
 function s:press(now,x,y)self:aim(x or .6,y or .6);self.mouseSeq=self.mouseSeq+1;self:tick(now,true);assert(menu.previewDrag,'qualified actual press starts capture')end
 return s
end
check('one read miss preserves painted Horizon and full fresh held continuation/release',function()
 local s=fixture();local m=s.menu;s:press(.14);s:aim(.8,.7);s:tick(.16,true)
 assert(near(m.previewDraft.x,.7)and near(m.previewDraft.y,.6));local layout=m.previewLayout
 local reads=s.geometryReads;s.mode='missing';s:tick(.18)
 assert(m.previewDrag and m.previewDraft and near(m.previewDraft.x,.7),'one unavailable read must not snap the existing Horizon to saved centre')
 assert(m.previewLayout==layout and s.geometryReads==reads and s.writes==0,'unavailable sample cannot query pointer/geometry, repaint or publish')
 s.mode='normal';s:aim(.83,.74);s:tick(.20,true)
 assert(m.previewDrag and not m.previewDrag.suspended and near(m.previewDraft.x,.73)and near(m.previewDraft.y,.64),'fresh same-held sequence resumes the original grab, not a new anchor')
 for n=1,180 do
  local now=.20+n/60;local x=.5+math.sin(n*.05)*.16;local y=.5+math.cos(n*.04)*.14
  if n%17==0 then snapshot.osd.items[4].x=.1;snapshot.osd.items[4].y=.9;snapshot.osd.fontChoice=n%8 end
  s:aim(x+.1,y+.1);s:tick(now,true);assert(near(m.previewDraft.x,x)and near(m.previewDraft.y,y)and s.writes==0)
 end
 s:aim(.68,.72);s:tick(3.22,false)
 assert(s.writes==1 and near(snapshot.osd.items[4].x,.58)and near(snapshot.osd.items[4].y,.62),'fresh release persists final continued drag exactly once')
end)
check('repeated misses consume original publication lease without renewal or stale commit',function()
 local s=fixture();local m=s.menu;s:press(.14);s:aim(.8,.7);s:tick(.16,true)
 s.mode='throw';s:tick(.20);assert(m.previewDrag and m.previewDrag.suspended)
 s:tick(.39);assert(m.previewDrag and m.previewDraft and s.writes==0)
 s:tick(.411);assert(not m.previewDrag and not m.previewDraft and s.writes==0,'original .16+.25 lease must expire')
 s.mode='normal';s:tick(.42,true);assert(not m.previewDrag,'held state after expiry cannot create a new press')
 s:tick(.44,false);assert(s.writes==0)
 s=fixture();m=s.menu;s:press(.14);s.cached=true;s:aim(.8,.7);s:tick(.30,true)
 s.mode='missing';s:tick(.35);assert(m.previewDrag and m.previewDrag.suspended)
 s:tick(.391);assert(not m.previewDrag and s.writes==0,'a repeated cached publication cannot renew the .14+.25 deadline')
end)
check('explicit focus loss, malformed/stale samples and restarted/new mouse sequence cancel',function()
 for _,mode in ipairs({'focus','invalid','stale','v1','metadata','restart','newpress','clock'})do
  local s=fixture();local m=s.menu;s:press(.14);s:aim(.8,.7);s:tick(.16,true)
  if mode=='focus'then s.focus=false;s:tick(.18)
  elseif mode=='invalid'then s.mode='invalid';s:tick(.18)
  elseif mode=='stale'then s.stamp=s.epoch*1000-2001;s:tick(.18)
  elseif mode=='v1' then s.v1=true;s.menu.previewInput.pressed=false;s:tick(.18)
  elseif mode=='metadata'then local provider=s.menu.opts.navigationKeys;s.menu.opts.navigationKeys=function()local keys=provider();return keys end;s:tick(.18)
  else
   s.mode='missing';s:tick(.18);assert(m.previewDrag)
   s.mode='normal'
   if mode=='restart'then s.publication=0;s:tick(.20,true)
   elseif mode=='newpress'then s.mouseSeq=s.mouseSeq+1;s:tick(.20,true)
   else s.mode='missing';s:tick(.15)end
  end
  assert(not m.previewDrag and s.writes==0,'cancel unsafe capture: '..mode)
 end
end)
check('release after unknown gap never commits; a subsequent genuine press works',function()
 local s=fixture();s:press(.14);s:aim(.8,.7);s:tick(.16,true)
 s.mode='missing';s:tick(.18);s.mode='normal';s:tick(.20,false)
 assert(not s.menu.previewDrag and s.writes==0)
 s:press(.22,.6,.6);s:aim(.7,.7);s:tick(.24,true);s:tick(.26,false)
 assert(s.writes==1 and near(snapshot.osd.items[4].x,.6)and near(snapshot.osd.items[4].y,.6))
end)
check('resize corner resumes without changing item anchor or publishing while unavailable',function()
 local s=fixture(24);local m=s.menu;local b=m.previewLayout.bounds[4];local x,y=b.x+b.width,b.y+b.height
 s:press(.14,x,y);assert(m.previewDrag.resize)
 s:aim(x+.01,y+.01);s:tick(.16,true);local before=m.previewDraft.size;local reads=s.geometryReads
 s.mode='missing';s:tick(.18);assert(m.previewDraft.size==before and s.geometryReads==reads and s.writes==0)
 s.mode='normal';s:aim(x+.04,y+.03);s:tick(.20,true);assert(m.previewDraft.size>before)
 local expected=m.previewDraft.size;s:tick(.22,false)
 assert(s.writes==1 and snapshot.osd.items[4].size==expected and snapshot.osd.items[4].x==.5 and snapshot.osd.items[4].y==.5)
end)
check('context retirement discards suspended draft; cancellation diagnostics remain bounded',function()
 local s=fixture();s:press(.14);s:aim(.8,.7);s:tick(.16,true);s.mode='missing';s:tick(.18)
 s.menu:invalidate('fixture owner replaced');s.mode='normal';s:tick(.20,false)
 assert(not s.menu.previewDrag and s.writes==0,'retired owner cannot complete suspended capture')
 s=fixture();for n=1,8 do
  local t=.14+(n-1)*.1;s.focus=true;s:tick(t,false);s:press(t+.01,.6,.6)
  s.focus=false;s:tick(t+.02)
 end
 local logs=0;for _,v in ipairs(s.logs)do if v:find('OSD drag canceled:',1,true)then logs=logs+1;assert(v:find('reason=unfocused',1,true)and v:find('mouse_seq=',1,true)and v:find('geometry=',1,true))end end
 assert(logs==1 and s.writes==0,'many cancellations within five seconds produce one aggregate diagnostic')
end)
print('PASS '..count..' actual navigation/menu continuity groups')
]=]
assert(load(prefix..'\n'..body,'@tests/pda_pointer_continuity_test.lua'))()
dofile=oldDofile
