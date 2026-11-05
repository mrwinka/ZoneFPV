#define wmain rateFixtureInputMain
#include "input.cpp"
#undef wmain
#include <cassert>
namespace {
constexpr pdaSettings::Integer epoch=1700000000000ULL,session=1700000000000123ULL;
void write(const fs::path& p,const std::string& s){std::ofstream f(p,std::ios::binary);f<<s;assert(f.good());}
std::string read(const fs::path&p){std::ifstream f(p,std::ios::binary);return {std::istreambuf_iterator<char>(f),{}};}
void idle(){weatherMenu::commands.clear();weatherMenu::pending=0;weatherMenu::nextCommandAttempt=0;}
struct Harness{
 fs::path root;action_bindings::Sample sample;pdaSettings::Bridge bridge;ULONGLONG now=1000;unsigned seq=1,id=1;
 Harness(){root=fs::current_path()/L"rate-model-fixture";assert(!fs::exists(root));fs::create_directory(root);weatherMenu::root=root;weatherMenu::objectLimitPath=root/L"Engine.ini";osd::root=root;write(weatherMenu::objectLimitPath,"[Other]\nForeign=keep\n");sample.controller.connected=true;sample.controller.timestamp=now;sample.controller.device=17;sample.controller.axes.fill(32768);}
 void tick(){now+=50;++seq;sample.controller.timestamp=now;write(root/L"pda-settings-owner.txt","1 "+std::to_string(session)+" "+std::to_string(seq)+" "+std::to_string(epoch)+" 1 11 0 "+std::to_string(seq)+"\n");bridge.pump(root,sample,true,now,epoch);}
 void model(int value){idle();++id;write(root/L"pda-settings-request.txt","1 "+std::to_string(session)+" "+std::to_string(id)+" "+std::to_string(epoch)+" 11 aircraftfield "+std::to_string(aircraftProfile::index("rates.model"))+" 0 "+std::to_string(value*1000000)+" "+std::to_string(id)+"\n");tick();tick();}
 bool ack(){std::istringstream in(read(root/L"pda-settings-state.txt"));std::array<std::string,6> f;for(auto&v:f)assert(in>>v);assert(f[4]==std::to_string(id));return f[5]=="1";}
 void install(const aircraftProfile::Profile&p){idle();const auto text=aircraftProfile::serialize(p);write(root/L"aircraft-profile.txt",text);write(root/L"aircraft-preset.txt",aircraftProfile::choiceText(0,text));weatherMenu::aircraftDirty=false;weatherMenu::refreshAircraftPreferences();}
 aircraftProfile::Profile saved(){aircraftProfile::Profile p{};assert(aircraftProfile::parse(read(root/L"aircraft-profile.txt"),p));return p;}
};
}
int main(){
 Harness h;const auto foreground=GetForegroundWindow();weatherMenu::create();assert(!IsWindowVisible(weatherMenu::window.load()));
 aircraftProfile::Profile original{};assert(aircraftProfile::parse(read(fs::current_path()/L"saved-custom.txt"),original));
 h.tick();h.install(original);h.model(2);assert(h.ack());auto pda=h.saved();const auto maximum=aircraftProfile::degrees(pda,"roll",1);
 if(maximum<600){std::cerr<<"FAIL actual PDA model transition must use Betaflight percentage units like desktop; fullstick="<<maximum<<" dps instead of666.667\n";return 1;}
 for(size_t i=0;i<aircraftProfile::count;++i){const std::string n=aircraftProfile::fields[i].name;if(n!="presetId"&&n.compare(0,6,"rates.")!=0)assert(pda[i]==original[i]);}
 h.install(original);SendMessageW(weatherMenu::ratesModel,CB_SETCURSEL,2,0);SendMessageW(weatherMenu::window.load(),WM_COMMAND,MAKEWPARAM(600,CBN_SELCHANGE),reinterpret_cast<LPARAM>(weatherMenu::ratesModel));assert(weatherMenu::aircraftSave());assert(h.saved()==pda);
 write(fs::current_path()/L"pda-betaflight.txt",aircraftProfile::serialize(pda));
 std::puts("PASS actual owned PDA request/ACK and hidden desktop selection/save produce identical correct Betaflight units; geometry/battery/legacy rates unchanged");
 h.install(original);assert(weatherMenu::aircraftSelectPreset(1));h.model(2);assert(h.ack());const auto namedPda=h.saved();
 h.install(original);assert(weatherMenu::aircraftSelectPreset(1));idle();SendMessageW(weatherMenu::ratesModel,CB_SETCURSEL,2,0);SendMessageW(weatherMenu::window.load(),WM_COMMAND,MAKEWPARAM(600,CBN_SELCHANGE),reinterpret_cast<LPARAM>(weatherMenu::ratesModel));assert(weatherMenu::aircraftSave());
 if(h.saved()!=namedPda){std::cerr<<"FAIL named ready model edit must persist the same explicit custom0 identity on desktop and PDA\n";return 1;}
 assert(aircraftProfile::get(namedPda,"presetId")==0&&aircraftProfile::get(namedPda,"physics.bodySizeM.x")==.14);
 std::puts("PASS named ready model edit preserves its actual14cm plant and becomes the same complete custom0 profile on both menus");
 auto tuned=pda;aircraftProfile::set(tuned,"rates.roll.rcRate",128);aircraftProfile::set(tuned,"rates.roll.superRate",81);aircraftProfile::set(tuned,"rates.roll.expo",37);aircraftProfile::set(tuned,"rates.yaw.limit",900);
 h.install(tuned);const auto before=read(h.root/L"aircraft-profile.txt"),choice=read(h.root/L"aircraft-preset.txt");h.model(2);assert(h.ack()&&read(h.root/L"aircraft-profile.txt")==before&&read(h.root/L"aircraft-preset.txt")==choice&&weatherMenu::commands.empty()&&!weatherMenu::pending);
 idle();weatherMenu::aircraftDraft=tuned;weatherMenu::aircraftDirty=false;weatherMenu::aircraftSync();SendMessageW(weatherMenu::window.load(),WM_COMMAND,MAKEWPARAM(600,CBN_SELCHANGE),reinterpret_cast<LPARAM>(weatherMenu::ratesModel));assert(weatherMenu::aircraftDraft==tuned&&!weatherMenu::aircraftDirty);
 aircraftProfile::Profile parsed{};assert(aircraftProfile::parse(before,parsed)&&parsed==tuned);
 std::puts("PASS same-model PDA/desktop actions and complete-profile parsing retain exact custom tuning; no save or flight reload");
 for(int model:{1,0}){h.model(model);assert(h.ack());const auto changed=h.saved();h.install(tuned);SendMessageW(weatherMenu::ratesModel,CB_SETCURSEL,model,0);SendMessageW(weatherMenu::window.load(),WM_COMMAND,MAKEWPARAM(600,CBN_SELCHANGE),reinterpret_cast<LPARAM>(weatherMenu::ratesModel));assert(weatherMenu::aircraftSave());assert(h.saved()==changed);h.install(tuned);}
 std::puts("PASS explicit Actual/Legacy transitions share desktop defaults; full profile import remains untouched");
 h.install(original);fs::create_directory(h.root/L"aircraft-profile.txt.tmp");h.model(2);assert(!h.ack()&&h.saved()==original&&!weatherMenu::pending&&weatherMenu::commands.empty());fs::remove(h.root/L"aircraft-profile.txt.tmp");
 std::puts("PASS failed persistence rejects PDA ACK without profile or queued-command change");
 assert(read(weatherMenu::objectLimitPath)=="[Other]\nForeign=keep\n"&&GetForegroundWindow()==foreground&&!IsWindowVisible(weatherMenu::window.load()));weatherMenu::cleanup();return 0;
}
