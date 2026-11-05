#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include "action_bindings.h"
#include "action_exchange.h"
#include <cassert>
#include <iostream>
#include <sstream>
namespace {
template<class T>auto visual(T& value,int)->decltype(value.visualHeld()){return value.visualHeld();}
template<class T>bool visual(T&,long){return false;}
template<class W>auto publish(W& w,const std::filesystem::path& p,bool eligible,const std::array<bool,8>& edges,const std::array<bool,8>& held,bool v,int)
 ->decltype(w.publish(p,eligible,edges,held,v)){return w.publish(p,eligible,edges,held,v);}
template<class W>bool publish(W& w,const std::filesystem::path& p,bool eligible,const std::array<bool,8>& edges,const std::array<bool,8>& held,bool,long){return w.publish(p,eligible,edges,held);}
struct Fixture {
 action_bindings::RuntimeActions actions;actionExchange::Writer writer;action_bindings::Bindings bindings{};
 action_bindings::Sample sample{};std::filesystem::path dir;std::ofstream steps;ULONGLONG now=1000;
 explicit Fixture(const wchar_t* name){dir=std::filesystem::current_path()/name;assert(std::filesystem::create_directory(dir));steps.open(dir/L"steps.txt");bindings[7]='V';}
 void tick(const char* label,bool game,bool menu,bool blocked,bool down,bool expected){
  now+=16;sample.keys['V']=down;
  const auto edges=actions.poll(bindings,sample,game,menu,blocked,now);
  const bool eligible=game&&!menu&&!blocked;
  assert(publish(writer,dir,eligible,edges,actions.held(),visual(actions,0),0));
  std::ifstream f(dir/L"action-input.txt");std::string packet;std::getline(f,packet);
  steps<<(eligible?1:0)<<'\t'<<(menu?1:0)<<'\t'<<(expected?1:0)<<'\t'<<label<<'\t'<<packet<<'\n';
  if(menu){for(size_t i=0;i<7;++i)assert(!edges[i]&&!actions.held()[i]);}
 }
};
}
int main(int argc,char**){
 {Fixture f(L"held-menu");f.tick("prime",true,false,false,false,false);f.tick("fresh-prime",true,false,false,false,false);
  f.tick("press",true,false,false,true,true);f.tick("F6-open",false,true,false,true,true);
  f.tick("F6-heartbeat",false,true,false,true,true);f.tick("F6-close",true,false,false,true,true);
  f.tick("release",true,false,false,false,false);f.tick("new-press",true,false,false,true,true);
  f.tick("external-focus",false,false,false,true,false);f.tick("focus-return",true,false,false,true,false);
  f.tick("release-again",true,false,false,false,false);f.tick("next-press",true,false,false,true,true);
  f.tick("capture",true,true,true,true,false);}
 {Fixture f(L"held-new-menu");f.tick("prime",true,false,false,false,false);f.tick("fresh-prime",true,false,false,false,false);
  f.tick("F6-empty",false,true,false,false,false);f.tick("new-menu-press",false,true,false,true,false);
  f.tick("close-held",true,false,false,true,false);f.tick("release",true,false,false,false,false);
  f.tick("new-eligible-press",true,false,false,true,true);}
 if(argc==1){action_bindings::RuntimeActions actions;action_bindings::Bindings keys{};keys[7]=1001;action_bindings::Sample s;
  s.controller.connected=true;s.controller.device=1;s.controller.backend=1;s.controller.timestamp=1000;
  actions.poll(keys,s,true,false,false,1000);s.controller.timestamp=1016;actions.poll(keys,s,true,false,false,1016);
  s.controller.timestamp=1032;s.controller.buttonStates[0]=true;actions.poll(keys,s,true,false,false,1032);assert(visual(actions,0));
  actions.poll(keys,s,false,true,false,1048);assert(visual(actions,0));
  actions.poll(keys,s,false,true,false,1300);assert(!visual(actions,0)&&"Stale controller must revoke visual continuity before ordinary750ms hold grace");
  s.controller.timestamp=1316;actions.poll(keys,s,false,true,false,1316);assert(!visual(actions,0));}
 std::cout<<"PASS actual action producer packets, established-only menu continuity, external focus/capture and stale-controller revocation\n";
}
