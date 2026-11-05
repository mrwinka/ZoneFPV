-- Actual PDA renderer/input route; only modeled native widget bindings.
local file=assert(io.open('tests/pda_menu_test.lua','rb'));local fixture=file:read('a');file:close()
local prefix=assert(fixture:match('^(.-)\nlocal menu=setup%(%)'))
local loader="local input=assert(io.open(arg[1]or'mod/Scripts/pda_menu.lua','rb'));local source=input:read('a');input:close();local M=assert(load(source,'@mod/Scripts/pda_menu.lua'))()"
prefix=prefix:gsub("local M=dofile%(arg%[1%] or 'mod/Scripts/pda_menu.lua'%)",function()return loader end,1)
local oldDofile=dofile
if arg[2]then dofile=function(path)
 if path=='mod/Scripts/pda_osd.lua'then local f=assert(io.open(arg[2],'rb'));local body=f:read('a');f:close();return assert(load(body,'@mod/Scripts/pda_osd.lua'))()end
 return oldDofile(path)
end end
local body=[=[
local OSD=dofile('mod/Scripts/pda_osd.lua')
local count=0
local function near(a,b)return math.abs(a-b)<1e-9 end
local function check(name,fn)fn();count=count+1;print('PASS '..name)end
local function workbench(x,y,w,h,originX,originY,scale)
 local keys={q=false,e=false,qSeq=0,eSeq=0,mouse=false,mouseSeq=0};local focused=true
 local menu=setup(function()return focused and keys or nil end)
 snapshot.osd=OSD.defaults();for _,e in ipairs(snapshot.osd.items)do e.visible=false end
 snapshot.osd.selectedItemID=0;snapshot.osd.items[1].visible=true;snapshot.osd.items[1].x=x;snapshot.osd.items[1].y=y
 local writes=0
 menu.opts.osd={execute=function(action,args)
  if action=='selectItem'then snapshot.osd.selectedItemID=args.id
  elseif action=='position'then snapshot.osd.items[args.id+1].x=args.x;snapshot.osd.items[args.id+1].y=args.y;writes=writes+1
  elseif action=='item'then snapshot.osd.items[args.id+1][args.field]=args.value;writes=writes+1
  else error('unexpected action '..action)end
  return true,action=='selectItem'and'selected'or'saved'
 end}
 assert(menu:update(0,pc));assert(menu:requestOpen(.01,pc));menu.page,menu.section=2,2
 menu.previewBody.geometry={width=1000,height=600,x=originX or 0,y=originY or 0,scale=scale or 1}
 menu.previewTexts[1].widget.desiredSize={X=w*1000,Y=h*600};menu.previewTexts[1].desiredWidth=nil
 menu.nextRefresh=0;menu:update(.12,pc);menu.previewInput.pressed=false
 local function aim(nx,ny)local g=menu.previewBody.geometry;pointer.X=g.x+nx*g.width*g.scale;pointer.Y=g.y+ny*g.height*g.scale end
 local function centre()local b=menu.previewLayout.bounds[1];return b.x+b.width/2,b.y+b.height/2 end
 return menu,keys,aim,centre,function()return writes end,function(v)focused=v end
end
check('clipped displayed centre follows first movement with no dead zone and reaches actual centre',function()
 local menu,k,aim,centre,writes=workbench(.02,.02,.4,.16,-1600,-200,1.5)
 local x,y=centre();assert(near(x,.2)and near(y,.08));local before=OSD.serialize(snapshot.osd)
 aim(x,y);k.mouse=true;k.mouseSeq=1;menu:update(.14,pc)
 assert(menu.previewDrag and not menu.previewDrag.resize and menu.previewDrag.id==0,'press retains the hit item, not its resize corner')
 assert(writes()==0 and OSD.serialize(snapshot.osd)==before,'mousedown cannot normalize or save an imported edge anchor')
 local nx,ny=centre();assert(near(nx,x)and near(ny,y),'mousedown is visually stationary')
 aim(x+.01,y+.01);menu:update(.16,pc);nx,ny=centre()
 assert(near(nx,x+.01)and near(ny,y+.01),'visible clipped label must follow first movement; hidden saved-anchor offset cannot create a dead zone')
 aim(.5,.5);menu:update(.18,pc);nx,ny=centre();assert(near(nx,.5)and near(ny,.5),'grabbing displayed centre must reach actual preview centre')
 assert(writes()==0 and snapshot.osd.items[1].x==.02)
 aim(.5531,.5179);k.mouse=false;menu:update(.20,pc)
 assert(writes()==1 and near(snapshot.osd.items[1].x,.5531)and near(snapshot.osd.items[1].y,.5179),'release saves final exact position once; no centre snap')
 menu:update(.22,pc);assert(writes()==1)
end)
check('right-bottom clipping and off-centre grabs preserve visible relative offset',function()
 local menu,k,aim,centre,writes=workbench(.98,.98,.4,.16,250,-900,2)
 local x,y=centre();assert(near(x,.8)and near(y,.92));aim(x-.03,y-.01);k.mouse=true;k.mouseSeq=1;menu:update(.14,pc)
 aim(.47,.49);menu:update(.16,pc);local nx,ny=centre();assert(near(nx,.5)and near(ny,.5),'relative grab point is measured from displayed text centre')
 k.mouse=false;menu:update(.18,pc);assert(writes()==1 and near(snapshot.osd.items[1].x,.5)and near(snapshot.osd.items[1].y,.5))
end)
check('ordinary anchor profiles retain exact grab offset through signed desktop origin and scale changes',function()
 local menu,k,aim,centre,writes=workbench(.6,.4,.1,.1,-3440,100,1.25)
 aim(.63,.41);k.mouse=true;k.mouseSeq=1;menu:update(.14,pc)
 menu.previewBody.geometry.x=-1920;menu.previewBody.geometry.scale=2
 aim(.5,.5);menu:update(.16,pc);local x,y=centre();assert(near(x,.47)and near(y,.49))
 k.mouse=false;menu:update(.18,pc);assert(writes()==1 and near(snapshot.osd.items[1].x,.47)and near(snapshot.osd.items[1].y,.49))
end)
check('stationary imported edge click and stale-focus cancellation do not save or rebase anchors',function()
 local menu,k,aim,centre,writes,focus=workbench(0,1,.4,.16)
 local x,y=centre();aim(x,y);k.mouse=true;k.mouseSeq=1;menu:update(.14,pc);k.mouse=false;menu:update(.16,pc)
 assert(writes()==0 and snapshot.osd.items[1].x==0 and snapshot.osd.items[1].y==1)
 k.mouse=true;k.mouseSeq=2;menu:update(.18,pc);aim(.5,.5);menu:update(.20,pc);assert(menu.previewDraft)
 focus(false);k.mouse=false;menu:update(.22,pc);assert(not menu.previewDrag and writes()==0 and snapshot.osd.items[1].x==0)
end)
check('symbols keep their real geometric origin; malformed measured text bounds cannot start a drag',function()
 local s=OSD.defaults();local saved=OSD.serialize(s)
 s.items[5].x=.02;s.items[5].y=.03
 local x,y=OSD.dragOffsets(s,4,.04,.05,{id=4,visible=true,x=0,y=0,width=.1,height=.1})
 assert(near(x,.02)and near(y,.02),'clipped line symbols must not be recentered like repositioned text')
 for _,b in ipairs({{}, {id=1,visible=true,x=0,y=0,width=.2,height=.2},{id=0,visible=false,x=0,y=0,width=.2,height=.2},{id=0,visible=true,x=0/0,y=0,width=.2,height=.2},{id=0,visible=true,x=0,y=0,width=0,height=.2}})do assert(not OSD.dragOffsets(s,0,.2,.3,b))end
 assert(not OSD.dragOffsets(s,0,math.huge,.3,{})and not OSD.dragOffsets({},0,.2,.3,{}))
 s.items[5].x=.5;s.items[5].y=.5;assert(OSD.serialize(s)==saved,'geometry helpers cannot mutate saved profiles')
end)
print('PASS '..count..' actual-menu drag-anchor groups')
]=]
assert(load(prefix..'\n'..body,'@tests/pda_drag_anchor_test.lua'))()
dofile=oldDofile
