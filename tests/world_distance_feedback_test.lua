local M=dofile(arg[1]or'mod/Scripts/world_distance.lua')
assert(type(M.feedback)=='function'and type(M.encodeFeedback)=='function'and type(M.publishFeedback)=='function',
 'Saved10x must expose a separate bounded actual-state display protocol')
local render={selected=6,state=1,available=true,multiplier=10,clamped=false}
local s={worldDistanceStatus={selected=6,requested=0,effective=0,grids=10,total=10,limited=true,pending=true,cap=1,render=render}}
local value=M.feedback(s,6)
assert(value.active and value.selected==6 and value.requested==0 and value.effective==0 and value.limited)
local packet=M.encodeFeedback(value,7)
assert(packet=='ZFPVWD4 7 1 6 0 0 10 10 1 1 0 0 1 10000 1 0 0 0 0 0 0 0 0 0 0 7\n')
-- Deliberately keep partial readbacks distinct. A min over only three applied
-- grids is not confirmation that the entire world uses the displayed factor.
s.worldDistanceStatus={requested=3,effective=3,grids=3,total=10,limited=false,pending=true,cap=10,render=render}
value=M.feedback(s,6);assert(value.grids==3 and value.pending and value.requested==3)
assert(M.encodeFeedback(value,8):find('8 1 6 3 3 3 10 0 1 0 6 1 10000 1 0 0 0 0 0 0 0 0 0 0 8',1,true))
value.renderMilli=10001;assert(not M.encodeFeedback(value,9));value.renderMilli=10000
value.renderKnown=false;assert(not M.encodeFeedback(value,9));value.renderKnown=true
for _,bad in ipairs({0,1.5,math.huge,9007199254740992})do assert(not M.encodeFeedback(value,bad))end
value.grids=11;assert(not M.encodeFeedback(value,9));value.grids=3
value.pending=1;assert(not M.encodeFeedback(value,9));value.pending=true
local inactive=M.feedback(nil,6);assert(not inactive.active and inactive.requested==0 and not inactive.pending)
-- Fake only the module's own small display-file writes, never the preference.
local writes,closed={},0;local original=io.open
io.open=function(path,mode)
 assert(path=='fixture/world-distance-status.txt'and mode=='w')
 return {write=function(_,text)writes[#writes+1]=text;return true end,close=function()closed=closed+1;return true end}
end
assert(M.publishFeedback('fixture/',s,6,0))
for i=1,49 do assert(not M.publishFeedback('fixture/',s,6,i*.01))end
assert(M.publishFeedback('fixture/',s,6,.5)and #writes==2 and closed==2)
assert(M.publishFeedback('fixture/',nil,6,1)and writes[3]:find(' 0 6 0 0 0 10 0 0 0 6 ',1,true))
io.open=function()error('disk unavailable')end
assert(not M.publishFeedback('fixture/',s,6,1.5))
io.open=function()return{write=function()error('write unavailable')end,close=function()closed=closed+1;return true end}end
assert(not M.publishFeedback('fixture/',s,6,2)and closed==4)
io.open=original
print('PASS distance displayV2: selected10/render10/loading1 and partialN/10 distinct, boundedrendererfields, <=2Hzheartbeat, inactive and nonthrowingdiskfaults')

s.worldDistanceStatus={requested=6,effective=6,grids=11,total=11,pending=false,cap=10,render=render,treeGridState=1,trees={state=1,available=true,multiplier=2/.7,clamped=true}}
local forest=M.feedback(s,6);assert(forest.total==11 and forest.treeKnown and forest.treeMilli==2857 and forest.treeClamped and forest.treeGridState==1)
assert(M.encodeFeedback(forest,90):find('11 11 0 0 0 6 1 10000 1 0 1 2857 1 1 1 0 0 0 0 90',1,true))
forest.treeGridState=0;assert(not M.encodeFeedback(forest,91));forest.treeGridState=1
forest.treeMilli=10001;assert(not M.encodeFeedback(forest,91));forest.treeMilli=2857
forest.treeKnown=false;assert(not M.encodeFeedback(forest,91))
print('PASS V4 near trees use bounded actual/base ratio; optional11 requires matching support state, malformed/unknown values rejected')

s.worldDistanceStatus.distantTrees={available=true,multiplier=10,state=1,clamped=false}
forest=M.feedback(s,6);assert(forest.farKnown and forest.farMilli==10000 and forest.farState==1 and not forest.farClamped)
assert(M.encodeFeedback(forest,92):find('1 2857 1 1 1 1 10000 1 0 92',1,true))
forest.farMilli=10001;assert(not M.encodeFeedback(forest,93));forest.farMilli=10000
forest.farKnown=false;assert(not M.encodeFeedback(forest,93));forest.farKnown=true
forest.farState=0;assert(not M.encodeFeedback(forest,93));forest.farState=1
s.worldDistanceStatus.distantTrees={available=false,multiplier=0,state=3,clamped=false}
forest=M.feedback(s,6);assert(not forest.farKnown and forest.farMilli==0 and forest.farState==3 and M.encodeFeedback(forest,94))
forest.farClamped=true;assert(not M.encodeFeedback(forest,95))
print('PASS V4 distant-tree scalar has an independent bounded receipt and fail-closed known/state/ratio/clamp agreement')
