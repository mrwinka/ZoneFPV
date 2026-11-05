#define wmain audioFixtureInputMain
#include "input.cpp"
#undef wmain
#include <cassert>

namespace {
constexpr pdaSettings::Integer epoch=1700000000000ULL,session=1700000000000123ULL;
void file(const fs::path&p,const std::string&s){std::ofstream out(p,std::ios::binary);out<<s;assert(out.good());}
std::string content(const fs::path&p){std::ifstream in(p,std::ios::binary);return {std::istreambuf_iterator<char>(in),{}};}
struct Harness {
 fs::path root;action_bindings::Sample sample;pdaSettings::Bridge bridge;ULONGLONG now=1000;unsigned seq=1,id=1;
 Harness(){root=fs::current_path()/(L"audio-profile-fixture-"+std::to_wstring(GetCurrentProcessId()));assert(!fs::exists(root));fs::create_directory(root);
  weatherMenu::root=root;weatherMenu::objectLimitPath=root/L"Engine.ini";osd::root=root;file(weatherMenu::objectLimitPath,"[Other]\nForeign=keep\n");
  weatherMenu::commands.clear();weatherMenu::pending=0;weatherMenu::profileChoice=0;language::current=0;droneAudio::volume=.37f;droneAudio::soundProfile=0;
  controllers::available={{17,L"Fixture controller",{},1,0}};controllers::requested=controllers::active=17;weatherMenu::joystickConnected=true;
  sample.controller.device=17;sample.controller.backend=1;sample.controller.connected=true;sample.controller.axes.fill(32768);
 }
 void tick(ULONGLONG delay=50){now+=delay;sample.controller.timestamp=now;++seq;file(root/L"pda-settings-owner.txt","1 "+std::to_string(session)+" "+std::to_string(seq)+" "+std::to_string(epoch)+" 1 10 0 "+std::to_string(seq)+"\n");bridge.pump(root,sample,true,now,epoch);}
 void choose(int value){++id;file(root/L"pda-settings-request.txt","1 "+std::to_string(session)+" "+std::to_string(id)+" "+std::to_string(epoch)+" 10 audioprofile "+std::to_string(value)+" "+std::to_string(id)+"\n");tick();tick();}
 bool ack(){std::istringstream in(content(root/L"pda-settings-state.txt"));std::array<std::string,21> fields;for(auto&v:fields)assert(in>>v);assert(fields[4]==std::to_string(id));return fields[5]=="1";}
};
}
int main(){
 pdaSettings::Request request;for(int i=0;i<3;++i)assert(pdaSettings::parseRequest("1 12 3 1700000000000 10 audioprofile "+std::to_string(i)+" 3",request));
 for(const auto*s:{"1 12 3 1700000000000 9 audioprofile 1 3","1 12 3 1700000000000 10 audioprofile 3 3","1 12 3 1700000000000 10 audioprofile -1 3","1 12 3 1700000000000 10 audioprofile 1 2 3"})assert(!pdaSettings::parseRequest(s,request));
 Harness h;const auto foreground=GetForegroundWindow();h.tick();
 for(int profile:{1,2,0,2}){h.choose(profile);assert(h.ack()&&droneAudio::soundProfile==profile&&droneAudio::volume==.37f);
  assert(content(h.root/L"audio-profile.txt")==std::to_string(profile)+"\n");assert(content(h.root/L"pda-settings-state.txt").find("\nP 0 "+std::to_string(profile)+"\n")!=std::string::npos);}
 assert(weatherMenu::commands.empty()&&!weatherMenu::pending&&!fs::exists(h.root/L"environment.txt"));
 assert(weatherMenu::applyAudio(0));h.choose(1);assert(h.ack()&&droneAudio::volume==0&&droneAudio::soundProfile==1);
 std::puts("PASS actual owned PDA command/state/profile preference roundtrip; volume/mute unchanged and no flight reset command");
 fs::create_directory(h.root/L"audio-profile.txt.tmp");h.choose(2);assert(!h.ack()&&droneAudio::soundProfile==1&&content(h.root/L"audio-profile.txt")=="1\n");fs::remove(h.root/L"audio-profile.txt.tmp");
 std::puts("PASS failed profile persistence rejects ACK and retains current sound/volume/persisted selection");
 weatherMenu::create();const auto window=weatherMenu::window.load();assert(window&&!IsWindowVisible(window));assert(weatherMenu::soundProfileBox&&SendMessageW(weatherMenu::soundProfileBox,CB_GETCOUNT,0,0)==3);
 for(int profile:{0,1,2}){SendMessageW(weatherMenu::soundProfileBox,CB_SETCURSEL,profile,0);SendMessageW(window,WM_COMMAND,MAKEWPARAM(198,CBN_SELCHANGE),reinterpret_cast<LPARAM>(weatherMenu::soundProfileBox));
  assert(droneAudio::soundProfile==profile&&droneAudio::volume==0&&content(h.root/L"audio-profile.txt")==std::to_string(profile)+"\n");}
 assert(GetForegroundWindow()==foreground&&!IsWindowVisible(window));h.tick(300);
 file(fs::current_path()/L"audio-settings-state.txt",content(h.root/L"pda-settings-state.txt"));
 weatherMenu::cleanup();assert(!weatherMenu::soundProfileBox);
 std::puts("PASS real hidden desktop combo has exactly3 choices; selection shares persisted/PDA state without HWND activation");
 assert(content(weatherMenu::objectLimitPath)=="[Other]\nForeign=keep\n");return 0;
}
