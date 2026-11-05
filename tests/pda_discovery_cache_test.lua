-- Reuse the retained native-shaped adapter, without executing its UI cases.
local f=assert(io.open('tests/pda_menu_test.lua','rb'))
local fixture=f:read('*a');f:close()
local prefix=assert(fixture:match('^(.-)\nlocal menu=setup%(%)'),'Retained adapter boundary changed')
-- Archived sources still resolve their actual sibling modules from Scripts.
local loader="local source=assert(io.open(arg[1]or'mod/Scripts/pda_menu.lua','rb'));local body=source:read('*a');source:close();local M=assert(load(body,'@mod/Scripts/pda_menu.lua'))()"
local replacements
prefix,replacements=prefix:gsub("local M=dofile%(arg%[1%] or 'mod/Scripts/pda_menu.lua'%)",function()return loader end,1)
assert(replacements==1,'Retained adapter module loader changed')
local cases=[=[
local searchCounts={}
local findAll=FindAllOf
FindAllOf=function(name)searchCounts[name]=(searchCounts[name]or 0)+1;return findAll(name)end
local function queries()
 return(searchCounts.PDAView or 0)+(searchCounts.W_PDABookView_C or 0)+(searchCounts.UIBaseManager or 0)
end
local function closed()
 nativeSeed=true;blueprintSeed=false;searchCounts={}
 local menu=setup();view.viewport=false;manager.OpenViews={}
 assert(menu:update(0,pc)==false and not menu.root and created==0)
 return menu
end
local function tick(menu,first,last)
 for n=first,last do menu:update(n*.11,pc)end
end
local function newBook()
 local v=obj('ReplacementPDA');v.WidgetName=enumPDA;v.viewport=true
 v.class=view.class;v.Container=obj('Overlay');v.Switcher=obj('Switcher');v.WidgetTree=obj('Tree')
 v.NavigationPanel=obj('Navigation');v.NavigationPanel.SlotContainer=obj('Tabs');v.NavigationPanel.PDASectionSwitch=0
 nativePages(v);return v
end
local function group(name,fn)
 fn();print('PASS '..name)
end
group('closed-current-local-book-avoids-five-second-global-reseeds',function()
 local menu=closed();local initial=queries();assert(initial==3)
 tick(menu,1,227)
 print('METRIC closed25s globalDiscoveryQueries='..queries()..' created='..created)
 assert(queries()==initial,'Closed current local PDA must not repeat the three global class searches every5s')
 assert(created==0 and not menu.root,'Discovery cache must not construct a closed native PDA')
end)
group('missed-notification-manager-replacement-remains-immediate',function()
 local menu=closed();tick(menu,1,50);local initial=queries()
 local fresh=newBook();view=fresh;manager.OpenViews={fresh}
 menu:update(5.7,pc)
 assert(menu.view==fresh and menu.root,'Fresh manager-owned PDA must be discovered without constructor notification')
 assert(queries()==initial,'Current manager list must suffice without another global discovery')
end)
group('notification-outside-manager-remains-immediate',function()
 local menu=closed();tick(menu,1,50);local initial=queries()
 local fresh=newBook();view=fresh;callback(fresh)
 menu:update(5.7,pc)
 assert(menu.view==fresh and menu.root and queries()==initial,'Queued local replacement must bypass the closed cache')
end)
group('explicit-open-demand-reseeds-an-omitted-unnotified-book',function()
 local menu=closed();tick(menu,1,50);local initial=queries()
 local fresh=newBook();view=fresh
 assert(menu:requestOpen(5.7,pc)==true and menu.view==fresh,'Open demand must find a new book omitted by manager and notification')
 assert(queries()>initial,'Open demand must not trust only the old closed candidate')
end)
group('sparse-fallback-finds-manual-open-with-both-signals-missed',function()
 local menu=closed();tick(menu,1,227);local initial=queries()
 local fresh=newBook();view=fresh
 tick(menu,228,285)
 assert(menu.view==fresh and menu.root,'Sparse fallback must eventually find an omitted unnotified manual game-open')
 assert(queries()>initial and queries()<=initial+3,'Positive cache fallback remains bounded to one distributed seed')
end)
group('foreign-or-reused-candidate-cannot-suppress-fallback',function()
 local menu=closed();local old=view;old.kind='ReusedAddressDifferentName'
 local fresh=newBook();view=fresh
 tick(menu,1,51)
 assert(menu.view==fresh and menu.root,'Identity replacement must restore ordinary5s fallback')
 menu=closed();local foreign=obj('ForeignPC');view.GetOwningPlayer=function()return foreign end
 tick(menu,1,51)
 assert(queries()>=6 and not menu.root,'Foreign ownership must not acquire a positive discovery cache')
end)
group('context-retirement-and-native-book-restrictions-still-preempt',function()
 local menu=closed();tick(menu,1,50);local previous=view
 previous.SetVisibility=function()error('Retired native view must not receive writes')end
 local previousPC=pc;previous.GetOwningPlayer=function()return previousPC end
 local replacement=setup();local currentView=view;view.viewport=false;manager.OpenViews={}
 menu:update(5.7,pc)
 assert(not menu.root and menu.ownerContext and menu.pc==pc,'New player context must discard the old discovery authority')
 local book=obj('NativeUpgrade');book.WidgetName=enumUpgrade;book.viewport=true
 manager.OpenViews={book};menu:update(5.9,pc)
 assert(menu.nativeBlocked and not menu:requestOpen(6.0,pc)and not menu.root,'Native technician/book restrictions must remain authoritative')
 assert(not currentView.removed and replacement~=menu)
end)
print('PASS all7 PDA discovery cache groups')
]=]
assert(load(prefix..'\n'..cases,'@tests/pda_discovery_cache_test.lua'))()
