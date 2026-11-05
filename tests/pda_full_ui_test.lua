local f=assert(io.open('tests/pda_menu_test.lua','rb'));local fixture=f:read('*a');f:close()
local prefix=assert(fixture:match('^(.-)\nlocal menu=setup%(%)'))
local loader="local source=assert(io.open(arg[1]or'mod/Scripts/pda_menu.lua','rb'));local body=source:read('*a');source:close();local M=assert(load(body,'@mod/Scripts/pda_menu.lua'))()"
prefix=prefix:gsub("local M=dofile%(arg%[1%] or 'mod/Scripts/pda_menu.lua'%)",function()return loader end,1)
local cases=[=[
local OSD=dofile('mod/Scripts/pda_osd.lua')
local Profile=dofile('mod/Scripts/aircraft_profiles.lua')
local Model=dofile('mod/Scripts/pda_model.lua')
local count=0
local function test(name,fn)if not arg[2]or arg[2]==name then fn();count=count+1;print('PASS '..name)end end
local function workbench()
 local mouse={q=false,e=false,qSeq=0,eSeq=0,mouse=false,mouseSeq=0};local live=true
 local menu=setup(function()if live then return mouse end end)
 snapshot.cfg.aircraftProfile=Profile.defaults();snapshot.osd=OSD.defaults();snapshot.osd.selectedItemID=0;snapshot.osd.previewDown=false
 local writes=0
 menu.opts.osd={execute=function(action,args)
  if action=='selectItem'then snapshot.osd.selectedItemID=args.id
  elseif action=='position'then local item=snapshot.osd.items[args.id+1];item.x,item.y=args.x,args.y;writes=writes+1
  elseif action=='item'then snapshot.osd.items[args.id+1][args.field]=args.value;writes=writes+1
  else error('Unexpected action '..action)end
  return true,action=='selectItem'and'selected'or'saved'
 end}
 assert(menu:update(0,pc));assert(menu:requestOpen(.01,pc));menu.page,menu.section=2,2;menu.nextRefresh=0
 menu.previewBody.geometry={width=1000,height=600,x=0,y=0,scale=1};menu:update(.12,pc)
 menu.previewInput.pressed=false;menu.previewInput.hovered=false
 local function aim(x,y)pointer.X,pointer.Y=x*1000,y*600 end
 return menu,mouse,aim,function()return writes end,function(v)live=v end
end
test('held-mouse-under-UIOnly',function()
 local menu,mouse,aim,writes=workbench();local b=menu.previewLayout.bounds[1]
 aim(b.x+b.width*.5,b.y+b.height*.5);mouse.mouse=true;mouse.mouseSeq=1;menu:update(.14,pc)
 assert(menu.previewDrag and menu.previewDrag.id==0,'Fresh foreground held mouse must start drag even when native UButton.IsPressed stays false')
 local before=snapshot.osd.items[1].x;pointer.X=pointer.X+80;menu:update(.16,pc)
 assert(menu.previewDraft.x>before and snapshot.osd.items[1].x==before and writes()==0,'Held movement is a local draft, not per-frame disk writes')
 mouse.mouse=false;menu:update(.18,pc)
 assert(not menu.previewDrag and snapshot.osd.items[1].x>before and writes()==1,'Release commits one actual position change')
end)
test('corner-resize-and-cancel',function()
 local menu,mouse,aim,writes,focus=workbench();local b=menu.previewLayout.bounds[1]
 aim(b.x+b.width,b.y+b.height);mouse.mouse=true;mouse.mouseSeq=1;menu:update(.14,pc)
 assert(menu.previewDrag and menu.previewDrag.resize,'Selected lower-right handle must start size drag')
 local x,y,size=snapshot.osd.items[1].x,snapshot.osd.items[1].y,snapshot.osd.items[1].size
 pointer.X=pointer.X+35;pointer.Y=pointer.Y+20;menu:update(.16,pc)
 assert(menu.previewDraft.size>size and snapshot.osd.items[1].size==size and writes()==0)
 mouse.mouse=false;menu:update(.18,pc)
 assert(writes()==1 and snapshot.osd.items[1].size>size and snapshot.osd.items[1].x==x and snapshot.osd.items[1].y==y)
 b=menu.previewLayout.bounds[1];aim(b.x+b.width*.5,b.y+b.height*.5);mouse.mouse=true;mouse.mouseSeq=2;menu:update(.20,pc)
 assert(menu.previewDrag);pointer.X=pointer.X+20;menu:update(.22,pc);focus(false);menu:update(.24,pc)
 assert(not menu.previewDrag and writes()==1,'Lost foreground/transport lease cancels without committing')
 focus(true);menu:update(.26,pc);assert(not menu.previewDrag,'Held mouse on focus return is a baseline, not a new drag')
 mouse.mouse=false;menu:update(.28,pc);mouse.mouse=true;mouse.mouseSeq=3;menu:update(.30,pc);assert(menu.previewDrag)
 mouse.mouseSeq=0;menu:update(.32,pc);assert(not menu.previewDrag and writes()==1,'Restarted pointer writer cancels the previous held gesture')
end)
test('palette-legacy-and-size-math',function()
 local state=OSD.defaults();assert(#OSD.colorNames==12 and OSD.colorCount==12)
 for id=0,11 do state.items[1].color=id;local bytes=assert(OSD.serialize(state));assert(bytes:match('^9 '));assert(OSD.parse(bytes).items[1].color==id)end
 state.items[1].color=4;local legacy=OSD.serialize(state):gsub('^9 ','8 ');assert(OSD.parse(legacy).items[1].color==4)
 state.items[1].color=11;assert(not OSD.parse(OSD.serialize(state):gsub('^9 ','8 ')),'Old versions must retain their original color bound')
 assert(OSD.dragSize(state,0,.4,.4,.3,.3,24,.1,.1).size==72)
 assert(OSD.dragSize(state,0,0,0,.3,.3,24,.1,.1).size==14)
 assert(not OSD.dragSize(state,0,0/0,0,.3,.3,24,.1,.1))
 assert(not OSD.dragSize(state,0,.4,.4,.3,.3,24,nil,.1))
 assert(not OSD.dragSize(state,0,1e308,1e308,.3,.3,24,1e308,1e308))
end)
test('rates-graph-and-general-placement',function()
 local profile=Profile.defaults();profile['rates.model']=1
 profile['rates.roll.rcRate'],profile['rates.roll.superRate'],profile['rates.roll.expo']=20,80,30
 local s={cfg={aircraftProfile=profile},options={god=true},experiments={anomalyDamageMultiplier=1}}
 local graph=assert(Model.rateCurves(s));assert(#graph.axes==3 and #graph.axes[1].points==21)
 local x=.5;local expected=x*200+(800-200)*x*(x^5*.3+x*.7)
 assert(math.abs(graph.axes[1].points[11].value-expected)<1e-9 and graph.axes[1].points[1].value==0)
 local sections=Model.sections(s);local god,imports,exports
 for _,section in ipairs(sections)do for _,row in ipairs(section.rows)do
  if row.key=='Неуязвимость персонажа'then god=section.id;assert(row.command()=='FPVOption god 0')end
  if row.rateFile=='rates-import.txt'then imports=section.id;local command,args=row.command();assert(command=='settings'and args.action=='ratesimport')end
  if row.rateFile=='rates-export.txt'then exports=section.id end
 end end
 assert(god==10 and imports==11 and exports==11,'Character invulnerability belongs to General; rate transfer belongs to rates section')
 local menu=workbench();menu.page,menu.section=5,4;menu.nextRefresh=0;menu:update(.20,pc)
 assert(menu.rateGraph:GetVisibility()==3 and #menu.rateGraphLines==60 and menu.rateGraphLabels[4].lastText:find('°/s',1,true))
 assert(menu.telemetry.lastText==''and menu.telemetry.widget:GetVisibility()==1,'PDA must not show a current-flight/STANDBY telemetry strip')
 snapshot.cfg.aircraftProfile['rates.model']=99;menu.nextRefresh=0;menu:update(.22,pc)
 assert(menu.rateGraph:GetVisibility()==1,'Invalid rates cannot leave a previous curve displayed as current')
end)
test('public-vision-choices',function()
 local public={0,1,3,4,5,6,7,8,9,11,13,14}
 for i,id in ipairs(public)do
  local row=Model.sections({vision=id})[3].rows[2]
  assert(row.command(1)=='FPVVision '..public[i%#public+1])
 end
 for _,id in ipairs({2,10,12})do local row=Model.sections({vision=id})[3].rows[2];assert(row.value=='Night Vision'and row.command(1)=='FPVVision 3')end
 local diagnostic=Model.sections({vision=15})[3].rows[2];assert(diagnostic.value=='White Hot'and diagnostic.command(1)=='FPVVision 4')
end)
test('actual-font-label-textures',function()
 local original=StaticFindObject;local imports,writes=0,0
 local library=obj('Default__KismetRenderingLibrary')
 library.ImportFileAsTexture2D=nativeCall(function(_,context,path)
  assert(context==pc and path:match('^fonts/font%-previews/font%-%d%.png$'));imports=imports+1
  return obj('PrivateFontTexture')
 end)
 methods.SetBrushFromTexture=nativeCall(function(self,texture,matchSize)
  assert(self.outer.kind=='OwnedTree'and texture.kind=='PrivateFontTexture'and matchSize);self.fontTexture=texture;writes=writes+1
 end)
 StaticFindObject=nativeCall(function(path)
  if path=='/Script/Engine.Default__KismetRenderingLibrary'then return library end
  return original(path)
 end)
 local menu=workbench();assert(imports==8 and writes==8 and #menu.osdFonts==8)
 menu.osdFontExpanded=true;menu.nextRefresh=0;menu:update(.20,pc)
 for _,button in ipairs(menu.osdFonts)do assert(button.fontTexture and button.image.fontTexture and button.image:GetVisibility()==3 and button.text.widget:GetVisibility()==1)end
 for n=1,20 do menu:update(.20+n*.01,pc)end
 assert(imports==8,'Repainting/holding open must not reimport font textures')
 StaticFindObject=original
end)
test('font-import-owner-retirement',function()
 local original=StaticFindObject;local library=obj('Default__KismetRenderingLibrary');local menu;local textureWrites=0
 library.ImportFileAsTexture2D=nativeCall(function()
  menu:invalidate('retired inside import');return obj('PrivateFontTexture')
 end)
 methods.SetBrushFromTexture=nativeCall(function()textureWrites=textureWrites+1 end)
 StaticFindObject=nativeCall(function(path)
  if path=='/Script/Engine.Default__KismetRenderingLibrary'then return library end
  return original(path)
 end)
 menu=setup();snapshot.osd=OSD.defaults();snapshot.osd.selectedItemID=0
 menu:update(0,pc)
 assert(textureWrites==0 and not menu.root,'Retirement during a texture import must revoke old-widget writes')
 StaticFindObject=original
end)
test('font-library-lookup-owner-retirement',function()
 local original=StaticFindObject;local menu;local imports=0;local library=obj('Default__KismetRenderingLibrary')
 library.ImportFileAsTexture2D=nativeCall(function()imports=imports+1;return obj('PrivateFontTexture')end)
 StaticFindObject=nativeCall(function(path)
  if path=='/Script/Engine.Default__KismetRenderingLibrary'then menu:invalidate('retired inside library lookup');return library end
  return original(path)
 end)
 menu=setup();snapshot.osd=OSD.defaults();snapshot.osd.selectedItemID=0;menu:update(0,pc)
 assert(imports==0 and not menu.root,'Library lookup retirement must stop import using the departed controller')
 StaticFindObject=original
end)
test('font-late-host-guard-owner-retirement',function()
 local original=StaticFindObject;local menu;local imports,writes,armed=0,0,false
 local library=obj('Default__KismetRenderingLibrary')
 library.ImportFileAsTexture2D=nativeCall(function()imports=imports+1;armed=true;return obj('PrivateFontTexture')end)
 methods.SetBrushFromTexture=nativeCall(function()writes=writes+1 end)
 StaticFindObject=nativeCall(function(path)
  if path=='/Script/Engine.Default__KismetRenderingLibrary'then return library end
  return original(path)
 end)
 menu=setup();local tabs=view.NavigationPanel.SlotContainer
 tabs.GetClass=nativeCall(function()
  if armed then armed=false;menu:invalidate('retired inside final host identity getter')end
  return classes.GenericUObject
 end)
 snapshot.osd=OSD.defaults();snapshot.osd.selectedItemID=0;menu:update(0,pc)
 assert(imports==1 and writes==0 and not menu.root,'Late host-guard owner retirement must stop the departed widget texture write')
 StaticFindObject=original
end)
print('PASS '..count..' full UI groups')
]=]
assert(load(prefix..'\n'..cases,'@tests/pda_full_ui_test.lua'))()
