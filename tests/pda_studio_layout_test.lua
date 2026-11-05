-- Actual owned UMG-shaped widgets, not a separate HTML approximation.
-- Native font/geometry wrappers are modeled; this is not live pixel evidence.
local file=assert(io.open('tests/pda_menu_test.lua','rb'));local source=file:read('*a');file:close()
local prefix=assert(source:match('^(.-)\nlocal menu=setup%(%)'))
local loader="local f=assert(io.open(arg[1]or'mod/Scripts/pda_menu.lua','rb'));local bytes=f:read('*a');f:close();local M=assert(load(bytes,'@mod/Scripts/pda_menu.lua'))()"
prefix=prefix:gsub("local M=dofile%(arg%[1%] or 'mod/Scripts/pda_menu.lua'%)",function()return loader end,1)
local cases=[=[
local OSD=dofile('mod/Scripts/pda_osd.lua')
local function rect(widget,width,height)
 local a=assert(widget.Slot.anchors)
 return {x=a.Minimum.X*width,y=a.Minimum.Y*height,w=(a.Maximum.X-a.Minimum.X)*width,h=(a.Maximum.Y-a.Minimum.Y)*height}
end
local function inside(a,b)
 return a.x>=b.x-.001 and a.y>=b.y-.001 and a.x+a.w<=b.x+b.w+.001 and a.y+a.h<=b.y+b.h+.001
end
local menu=setup();snapshot.osd=OSD.defaults();snapshot.osd.selectedItemID=0
assert(menu:update(0,pc)and menu:requestOpen(.01,pc));menu.page,menu.section=2,2
local initialCreated=created;local captionChecks=0
for n,v in ipairs({{981,548,1.5},{1280,720,1},{1600,900,1.25},{1920,1080,2}})do
 local width,height,scale=v[1],v[2],v[3]
 menu.body.geometry={width=width,height=height,x=-1920,y=-90,scale=scale};menu.geometrySizes={}
 menu.nextRefresh=0;menu:update(1+n,pc)
 local left=rect(menu.osdItemScroll,width,height);local center=rect(menu.preview,width,height);local right=rect(menu.scroll,width,height)
 assert(left.x+left.w<center.x and center.x+center.w<right.x,'Actual native Studio columns overlap or remain stacked')
 assert(left.y+left.h<=height*.915 and right.y+right.h<=height*.915)
 assert(left.h>height*.65 and right.h>height*.65,'Both independent native scroll columns must use the available workspace height')
 assert(menu.rowList.parent==menu.scroll and menu.rowList.Slot.halign==0 and menu.osdItemList.parent==menu.osdItemScroll and menu.osdItemList.Slot.halign==0)
 assert(menu.osdCoordinateRow.parent==menu.rowList and menu.osdX.parent==menu.osdCoordinateCanvas and menu.osdY.parent==menu.osdCoordinateCanvas)
 assert(menu.osdX.Slot.anchors.Maximum.Y<menu.osdY.Slot.anchors.Minimum.Y,'Narrow inspector coordinates need separate usable rows')
 assert(menu.osdX.Slot.anchors.Maximum.X<=1 and menu.osdY.Slot.anchors.Maximum.X<=1)
 assert(#menu.osdItemButtons==15 and #menu.osdFonts==8 and #menu.osdColorButtons==12 and #menu.osdProfileButtons==4)
 for _,button in ipairs(menu.osdItemButtons)do
  assert(button.root.parent==menu.osdItemList and button.widget:GetVisibility()==0)
  local available=(left.w-12)*.86-16;local desired=button.text.widget:GetDesiredSize()
  assert(desired.X<=available+.01 and desired.Y<=button.root.heightOverride-6+.01,'Actual library caption overflows its allocated list row')
 end
 for id=0,14 do
  snapshot.osd.selectedItemID=id;menu.nextRefresh=0;menu:update(1+n+.001+id*.001,pc)
  local title=rect(menu.osdPropertyTitle.widget,width,height);local desired=menu.osdPropertyTitle.widget:GetDesiredSize()
  assert(title.x>=right.x-.001 and title.x+title.w<=right.x+right.w+.001 and title.y+title.h<right.y)
  assert(desired.X<=title.w+.01 and desired.Y<=title.h+.01,'Actual selected property heading clips at this PDA size')
  captionChecks=captionChecks+1
 end
 for _,button in ipairs(menu.osdProfileButtons)do
  local card=rect(button.background,width,height);local desired=button.text.widget:GetDesiredSize();local pad=button.background.padding
  assert(card.x>=center.x-.001 and card.x+card.w<=center.x+center.w+.001 and card.y>center.y+center.h)
  assert(desired.X<=card.w-pad.Left-pad.Right+.01 and desired.Y<=card.h-pad.Top-pad.Bottom+.01,'Actual profile caption does not fit its native card')
 end
 menu.preview.geometry={width=center.w,height=center.h,x=0,y=0,scale=scale};menu.geometrySizes={};menu.nextRefresh=0;menu:update(1+n+.1,pc)
 local canvasWidth,canvasHeight=center.w-8,center.h-8
 local inner=rect(menu.previewBody,canvasWidth,canvasHeight)
 assert(math.abs(inner.w/inner.h-16/9)<1e-10,'Preview fitting must include real frame padding and retain exact16:9')
 assert(inner.y>=.07*canvasHeight and inner.y+inner.h<=.90*canvasHeight+.01)
 assert(menu.previewBody.clipping==1 and menu.previewInput.parent==menu.previewBody)
 local input=rect(menu.previewInput,inner.w,inner.h)
 assert(input.x==0 and input.y==0 and math.abs(input.w-inner.w)<.001 and math.abs(input.h-inner.h)<.001)
 assert(#menu.previewScene==4)
 for _,band in ipairs(menu.previewScene)do assert(band.parent==menu.previewBody and band:GetVisibility()==3,'Static backdrop must remain noninteractive behind the clipped preview')end
 local title=rect(menu.title.widget,width,height);local toggle=rect(menu.osdGridButton.widget,width,height)
 assert(title.x+title.w<toggle.x and toggle.x+toggle.w<=width,'Grid control must have its own header space')
 assert(#menu.osdGridWidgets==32 and snapshot.osd.enabled)
 local saved=assert(OSD.serialize(snapshot.osd));local writes=#commands
 menu.osdGridButton.action()
 assert(menu.osdGridVisible==false and #commands==writes and OSD.serialize(snapshot.osd)==saved,'Preview grid toggling must not dispatch or save OSD settings')
 for _,widget in ipairs(menu.osdGridWidgets)do assert(widget:GetVisibility()==1)end
 for _,line in ipairs(menu.osdGuideLines)do assert(line:GetVisibility()==1)end
 for _,edge in ipairs(menu.previewOutline)do assert(edge:GetVisibility()==3,'Selection stays visible when grid is hidden')end
 assert(menu.previewResizeHandle:GetVisibility()==3 and menu.previewInput:GetVisibility()~=1)
 menu.osdGridButton.action()
 for _,widget in ipairs(menu.osdGridWidgets)do assert(widget:GetVisibility()==3)end
 assert(menu.osdGridVisible==true and #commands==writes and OSD.serialize(snapshot.osd)==saved)
 menu.osdFontExpanded=true;menu.nextRefresh=0;menu:update(1+n+.2,pc)
 local fontRow=menu.osdRowWidgets[2]
 for _,button in ipairs(menu.osdFonts)do
  local desired=button.text.widget:GetDesiredSize();local a=button.widget.Slot.anchors
  assert(desired.X<=(a.Maximum.X-a.Minimum.X)*(right.w-16)+.01)
  assert(desired.Y<=(a.Maximum.Y-a.Minimum.Y)*(fontRow.root.heightOverride-8)+.01,'Font choice label needs a compact measured button')
 end
 menu.osdFontExpanded=false
 assert(menu.osdPropertyTab==nil and menu.sectionTabs[1].widget:GetVisibility()==1)
 assert(created==initialCreated,'Viewport, selection and font expansion must reuse the same native widgets')
 print(string.format('PASS actual Studio UMG geometry %dx%d DPI%.2f: separate columns,15items, single inspector,8fonts/12colors/4profiles,16:9clipped preview',width,height,scale))
end
assert(captionChecks==60)
print('PASS Studio selected headings across all15 HUD items at4 PDA sizes; no target/game access')
]=]
assert(load(prefix..'\n'..cases,'@tests/pda_studio_layout_test.lua'))()
