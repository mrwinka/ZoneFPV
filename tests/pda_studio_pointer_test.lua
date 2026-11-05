-- Actual PDA menu input path; only native widget/geometry/navigation bindings are modeled.
-- An optional menu source argument permits an exact preserved-before RED control.
local file=assert(io.open('tests/pda_menu_test.lua','rb'));local fixture=file:read('a');file:close()
local prefix=assert(fixture:match('^(.-)\nlocal menu=setup%(%)'))
local loader="local f=assert(io.open(arg[1]or'mod/Scripts/pda_menu.lua','rb'));local source=f:read('a');f:close();local M=assert(load(source,'@mod/Scripts/pda_menu.lua'))()"
prefix=prefix:gsub("local M=dofile%(arg%[1%] or 'mod/Scripts/pda_menu.lua'%)",function()return loader end,1)
local body=[=[
local OSD=dofile('mod/Scripts/pda_osd.lua')
local count=0
local function near(a,b)return math.abs(a-b)<1e-9 end
local function check(name,fn)fn();count=count+1;print('PASS '..name)end
local function workbench(x,y,size)
 local keys={q=false,e=false,qSeq=0,eSeq=0,mouse=false,mouseSeq=0}
 local menu=setup(function()return keys end)
 snapshot.osd=OSD.defaults();snapshot.osd.selectedItemID=4
 for _,e in ipairs(snapshot.osd.items)do e.visible=e.id==4 end
 local item=snapshot.osd.items[5];item.x,item.y,item.size=x,y,size
 local writes=0
 menu.opts.osd={execute=function(action,v)
  if action=='selectItem'then snapshot.osd.selectedItemID=v.id
  elseif action=='position'then local e=snapshot.osd.items[v.id+1];e.x,e.y=v.x,v.y;writes=writes+1
  elseif action=='item'then snapshot.osd.items[v.id+1][v.field]=v.value;writes=writes+1
  else error('unexpected OSD action '..action)end
  return true,'saved'
 end}
 assert(menu:update(0,pc)and menu:requestOpen(.01,pc));menu.page,menu.section=2,2
 -- Offset and scale model a moved center column on a monitor with signed origin.
 menu.previewBody.geometry={width=1000,height=600,x=-3440,y=-200,scale=1.5}
 menu.nextRefresh=0;menu:update(.12,pc)
 local function aim(nx,ny)local g=menu.previewBody.geometry;pointer.X=g.x+nx*g.width*g.scale;pointer.Y=g.y+ny*g.height*g.scale end
 local function tick(now,pressed)keys.mouse=pressed;menu:update(now,pc)end
 local function press(now,nx,ny)aim(nx,ny);keys.mouseSeq=keys.mouseSeq+1;tick(now,true)end
 return menu,item,aim,tick,press,function()return writes end
end
check('outside initial presses cannot capture resize handles across any clipped preview edge',function()
 for _,case in ipairs({{name='right properties column',x=.98,y=.5,size=24,axis='x',value=1.003},
  {name='below preview',x=.5,y=.98,size=24,axis='y',value=1.007},
  {name='left of preview',x=0,y=.5,size=14,axis='x',value=-.001},
  {name='above preview',x=.5,y=0,size=14,axis='y',value=-.001}})do
  local menu,item,aim,tick,press,writes=workbench(case.x,case.y,case.size)
  local before=OSD.serialize(snapshot.osd);local b=menu.previewLayout.bounds[5]
  local x,y=b.x+b.width,b.y+b.height
  if case.axis=='x'then x=case.value else y=case.value end
  assert(x<0 or x>1 or y<0 or y>1,'press must start outside clipped preview')
  assert(math.abs(x-b.x-b.width)*1000<=12 and math.abs(y-b.y-b.height)*600<=12,
   'probe must exercise the former expanded resize-handle hit area')
  press(.14,x,y)
  assert(not menu.previewDrag and not menu.previewDraft and writes()==0,case.name..' must not begin preview capture')
  aim(.5,.5);tick(.16,true)
  assert(not menu.previewDrag,'holding an outside press while entering preview cannot manufacture an inside press')
  tick(.18,false)
  assert(writes()==0 and OSD.serialize(snapshot.osd)==before,case.name..' cannot save position or size')
 end
end)
check('captured movement can release outside and commits the final clamped position once',function()
 local menu,item,aim,tick,press,writes=workbench(.5,.5,48)
 press(.14,.5,.5);assert(menu.previewDrag and not menu.previewDrag.resize)
 aim(1.4,-.2);tick(.16,true)
 assert(menu.previewDraft and near(menu.previewDraft.x,.98)and near(menu.previewDraft.y,.02)and writes()==0)
 tick(.18,false)
 assert(writes()==1 and near(item.x,.98)and near(item.y,.02)and item.size==48,
  'initial hit guard must not cancel a capture moving outside the canvas')
 tick(.20,false);assert(writes()==1 and not menu.previewDrag)
end)
check('captured resize can release outside and saves size once without moving the anchor',function()
 local menu,item,aim,tick,press,writes=workbench(.5,.5,24)
 local b=menu.previewLayout.bounds[5]
 press(.14,b.x+b.width,b.y+b.height);assert(menu.previewDrag and menu.previewDrag.resize)
 aim(1.05,1.05);tick(.16,true)
 assert(menu.previewDraft and menu.previewDraft.size==72 and writes()==0)
 tick(.18,false)
 assert(writes()==1 and item.size==72 and item.x==.5 and item.y==.5,
  'already captured resize must keep outside continuation/release and preserve its original anchor')
 tick(.20,false);assert(writes()==1 and not menu.previewDrag)
end)
print('PASS '..count..' actual-menu Studio pointer boundary groups')
]=]
assert(load(prefix..'\n'..body,'@tests/pda_studio_pointer_test.lua'))()
