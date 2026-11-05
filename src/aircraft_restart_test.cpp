#define wmain aircraftRestartInputMain
#include "input.cpp"
#undef wmain
#include <cassert>

namespace {
void write(const fs::path& path,const std::string& value){std::ofstream file(path,std::ios::binary);file<<value;assert(file.good());}
std::string read(const fs::path& path){std::ifstream file(path,std::ios::binary);return {std::istreambuf_iterator<char>(file),{}};}
void idle(){weatherMenu::pending=0;weatherMenu::commands.clear();weatherMenu::nextCommandAttempt=0;}
bool equal(const aircraftProfile::Profile& a,const aircraftProfile::Profile& b){for(size_t i=0;i<a.size();++i)if(std::abs(a[i]-b[i])>1e-6)return false;return true;}
}
int main(){
 const auto root=fs::current_path()/L"aircraft-restart-fixture";assert(!fs::exists(root));fs::create_directory(root);
 weatherMenu::root=root;weatherMenu::objectLimitPath=root/L"Engine.ini";write(weatherMenu::objectLimitPath,"[Other]\nForeign=keep\n");
 const auto customText=read(fs::current_path()/L"saved-custom.txt");aircraftProfile::Profile custom{};assert(aircraftProfile::parse(customText,custom));
 const auto foreground=GetForegroundWindow();weatherMenu::create();assert(weatherMenu::window.load()&&!IsWindowVisible(weatherMenu::window.load()));
 for(int id=1;id<=3;++id)for(int pack=0;pack<2;++pack){
  idle();write(root/L"aircraft-profile.txt",customText);assert(weatherMenu::aircraftSelectPreset(id));idle();
  auto expected=aircraftProfile::preset(id);aircraftProfile::set(expected,"presetId",0);
  const auto command=pack?"battery 1 1750 5":"flight 2.750000 33";
  if(pack){aircraftProfile::set(expected,"battery.enabled",1);aircraftProfile::set(expected,"battery.capacity",1750);aircraftProfile::set(expected,"battery.cells",5);}
  else {aircraftProfile::set(expected,"speed_preset",2.75);aircraftProfile::set(expected,"camera_tilt",33);}
  weatherMenu::send(command);assert(weatherMenu::pending);
  const auto text=read(root/L"aircraft-profile.txt");aircraftProfile::Profile committed{};assert(aircraftProfile::parse(text,committed));
  const auto output=fs::current_path()/(L"restart-"+std::to_wstring(id)+(pack?L"-battery":L"-flight"));fs::create_directory(output);
  write(output/L"aircraft-profile.txt",text);write(output/L"aircraft-preset.txt",read(root/L"aircraft-preset.txt"));write(output/L"expected.txt",aircraftProfile::serialize(expected));
  if(!equal(committed,expected)){std::cerr<<"FAIL basic edit must preserve the selected ready build, not resurrect the previous custom body; preset="<<id<<" pack="<<pack<<" savedX="<<aircraftProfile::get(committed,"physics.bodySizeM.x")<<" expectedX="<<aircraftProfile::get(expected,"physics.bodySizeM.x")<<"\n";return 1;}
  assert(weatherMenu::aircraftChoice==0&&aircraftProfile::chosenPreset(read(root/L"aircraft-preset.txt"),text,true)==0);
 }
 std::puts("PASS actual desktop send -> atomic complete profile for all3 ready builds, speed/camera and battery; explicit edit becomes custom without geometry/rates substitution");
 idle();fs::remove(root/L"aircraft-profile.txt");write(root/L"aircraft-preset.txt",aircraftProfile::choiceText(2,"",false));
 weatherMenu::send("flight 2.500000 31");aircraftProfile::Profile first{};assert(aircraftProfile::parse(read(root/L"aircraft-profile.txt"),first));
 assert(aircraftProfile::get(first,"presetId")==0&&aircraftProfile::get(first,"physics.bodySizeM.x")==aircraftProfile::get(aircraftProfile::preset(2),"physics.bodySizeM.x")&&aircraftProfile::get(first,"camera_tilt")==31);
 std::puts("PASS ready choice without a preserved custom file also edits the selected complete build");
 idle();write(root/L"aircraft-profile.txt",customText);assert(weatherMenu::aircraftSelectPreset(1));idle();
 const auto before=read(root/L"aircraft-profile.txt"),choice=read(root/L"aircraft-preset.txt");fs::create_directory(root/L"aircraft-profile.txt.tmp");
 weatherMenu::send("flight 3.000000 34");assert(!weatherMenu::pending&&weatherMenu::commands.empty());assert(read(root/L"aircraft-profile.txt")==before&&read(root/L"aircraft-preset.txt")==choice&&weatherMenu::aircraftChoice==1);fs::remove(root/L"aircraft-profile.txt.tmp");
 std::puts("PASS failed complete-profile replacement sends no command and preserves the previous custom/ready choice");
 idle();write(root/L"aircraft-profile.txt","invalid\n");weatherMenu::send("battery 1 1750 5");assert(!weatherMenu::pending&&weatherMenu::commands.empty()&&read(root/L"aircraft-profile.txt")=="invalid\n");
 std::puts("PASS invalid committed custom fails closed; no default/ready substitution");
 assert(read(weatherMenu::objectLimitPath)=="[Other]\nForeign=keep\n");assert(GetForegroundWindow()==foreground&&!IsWindowVisible(weatherMenu::window.load()));weatherMenu::cleanup();return 0;
}
