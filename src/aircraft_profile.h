#pragma once
#include <map>
#include <set>
#include <sstream>
#include <iomanip>
#include <cmath>
#include <charconv>
namespace aircraftProfile {
struct Field{const char* name;double minimum,maximum,initial;bool integer;int section;const char* caption;};
#define FIELD(name,low,high,initial,integer,section,caption) {name,low,high,initial,integer!=0,section,caption},
inline constexpr Field fields[]={
#include "../mod/Scripts/aircraft_profile_fields.inc"
};
#undef FIELD
inline constexpr size_t count=sizeof(fields)/sizeof(fields[0]);
using Profile=std::array<double,count>;
inline size_t index(const std::string& name){for(size_t i=0;i<count;++i)if(name==fields[i].name)return i;return count;}
inline double get(const Profile& p,const std::string& name){const auto i=index(name);return i<count?p[i]:0;}
inline void set(Profile& p,const std::string& name,double value){const auto i=index(name);if(i<count)p[i]=value;}
inline Profile defaults(){Profile p{};for(size_t i=0;i<count;++i)p[i]=fields[i].initial;return p;}
inline bool decimal(const std::string& text,double& result){
    if(text.empty()||text.size()>24)return false;size_t i=text[0]=='-'?1:0;if(i==text.size())return false;
    bool point=false;size_t digits=0;double value=0,scale=1;
    for(;i<text.size();++i){const char c=text[i];if(c=='.'){if(point||!digits||i+1==text.size())return false;point=true;continue;}
        if(c<'0'||c>'9')return false;++digits;if(point){scale*=.1;value+=(c-'0')*scale;}else value=value*10+c-'0';}
    const auto parsed=std::from_chars(text.data(),text.data()+text.size(),value,std::chars_format::fixed);if(parsed.ec!=std::errc{}||parsed.ptr!=text.data()+text.size()||!std::isfinite(value))return false;result=value;return true;
}
inline bool validate(const Profile& p){
    for(size_t i=0;i<count;++i)if(!std::isfinite(p[i])||p[i]<fields[i].minimum||p[i]>fields[i].maximum||(fields[i].integer&&p[i]!=std::floor(p[i])))return false;
    if(std::fmod(get(p,"battery.capacity"),50)!=0)return false;
    const auto model=static_cast<int>(get(p,"rates.model"));
    for(const auto axis:{"roll","pitch","yaw"}){const auto prefix=std::string("rates.")+axis+'.';
        if(get(p,prefix+"rcRate")>(model==1?200:255)||get(p,prefix+"superRate")>(model==2?100:200))return false;}
    for(const auto name:{"link.controlDropEvery","link.videoDropEvery"})if(get(p,name)>0&&get(p,name)<2)return false;
    return true;
}
// Only an explicit model transition converts the editor's unit-dependent
// values. Parsing/importing a complete profile must retain its exact tuning.
inline bool changeRateModel(Profile& p,int model){
    if(model<0||model>2||!validate(p))return false;
    if(get(p,"rates.model")==model)return true;
    auto next=p;set(next,"rates.model",model);
    for(const auto axis:{"roll","pitch","yaw"}){const auto prefix=std::string("rates.")+axis+'.';
        set(next,prefix+"rcRate",model==2?100:7);set(next,prefix+"superRate",model==2?70:67);
        set(next,prefix+"expo",0);set(next,prefix+"limit",1998);}
    if(!validate(next))return false;p=next;return true;
}
inline std::string number(double n){std::ostringstream s;s<<std::fixed<<std::setprecision(17)<<n;auto t=s.str();while(t.size()>1&&t.back()=='0')t.pop_back();if(t.back()=='.')t.pop_back();return t=="-0"?"0":t;}
inline std::string serialize(const Profile& p){if(!validate(p))return {};std::string text="ZoneFPVAircraft 1\n";for(size_t i=0;i<count;++i)text+=std::string(fields[i].name)+'='+number(p[i])+'\n';return text;}
// Same bounded preference format and Adler32 as flight_settings.lua. This is
// change detection for a saved custom profile, never a runtime authority token.
inline std::string choiceStamp(const std::string& custom,bool exists=true){
    if(!exists)return "-";unsigned a=1,b=0;for(const unsigned char c:custom){a=(a+c)%65521;b=(b+a)%65521;}
    std::ostringstream text;text<<std::hex<<std::setfill('0')<<std::setw(8)<<(b*65536u+a);return text.str();
}
inline std::string choiceText(int id,const std::string& custom,bool exists=true){
    return id>=0&&id<=3?std::to_string(id)+" "+choiceStamp(custom,exists)+"\n":std::string{};
}
inline int chosenPreset(const std::string& choice,const std::string& custom,bool usable,bool exists=true){
    if(!usable||choice.size()<3||choice.size()>32||choice[0]<'0'||choice[0]>'3'||choice[1]!=' ')return 0;
    const auto expected=choiceStamp(custom,exists);if(choice.compare(2,expected.size(),expected)!=0)return 0;
    for(size_t i=2+expected.size();i<choice.size();++i)if(choice[i]!=' '&&choice[i]!='\t'&&choice[i]!='\r'&&choice[i]!='\n'&&choice[i]!='\v'&&choice[i]!='\f')return 0;
    return choice[0]-'0';
}
inline bool parse(const std::string& text,Profile& output){
    if(text.size()>16384||text.find('\0')!=std::string::npos)return false;
    std::istringstream lines(text);std::string line;if(!std::getline(lines,line))return false;if(!line.empty()&&line.back()=='\r')line.pop_back();if(line!="ZoneFPVAircraft 1")return false;
    Profile p{};std::array<bool,count> seen{};
    while(std::getline(lines,line)){if(!line.empty()&&line.back()=='\r')line.pop_back();if(line.empty())continue;const auto equal=line.find('=');if(equal==std::string::npos)return false;
        const auto i=index(line.substr(0,equal));if(i==count||seen[i]||!decimal(line.substr(equal+1),p[i]))return false;seen[i]=true;}
    if(std::find(seen.begin(),seen.end(),false)!=seen.end())return false;
    const auto speed=index("speed_preset");if(p[speed]>=0&&p[speed]<1)p[speed]=1;
    if(!validate(p))return false;output=p;return true;
}
inline std::string trim(const std::string& text){const auto a=text.find_first_not_of(" \t\r");if(a==std::string::npos)return {};const auto b=text.find_last_not_of(" \t\r");return text.substr(a,b-a+1);}
inline bool importCLI(const std::string& text,const Profile& base,Profile& output,int& assigned,int& ignored,std::string& reason){
    if(text.size()>32768||text.find('\0')!=std::string::npos){reason="size_or_binary";return false;}
    Profile p=base;std::istringstream lines(text);std::string line;std::map<std::string,std::string> seen;int blocks=0;assigned=ignored=0;
    while(std::getline(lines,line)){
        if(line.size()>512){reason="line_too_long";return false;}line=trim(line.substr(0,line.find('#')));if(line.empty())continue;
        std::istringstream words(line);std::string verb,key,equal,value,extra;words>>verb;
        if(verb=="rateprofile"){unsigned int profile=0;if(!(words>>profile)||profile>5||(words>>extra)){reason="rateprofile_syntax";return false;}if(++blocks>1){reason="multiple_rateprofiles";return false;}continue;}
        if(verb!="set"){++ignored;continue;}
        const auto assignment=trim(line.substr(3));const auto delimiter=assignment.find('=');key=trim(assignment.substr(0,delimiter));
        std::string target;bool model=key=="rates_type";
        for(const auto axis:{"roll","pitch","yaw"})for(const auto& entry:std::array<std::pair<const char*,const char*>,4>{{{"rc_rate","rcRate"},{"srate","superRate"},{"expo","expo"},{"rate_limit","limit"}}})
            if(key==std::string(axis)+'_'+entry.first)target=std::string("rates.")+axis+'.'+entry.second;
        if(!model&&target.empty()){++ignored;continue;}
        if(delimiter==std::string::npos){reason="invalid_assignment";return false;}value=trim(assignment.substr(delimiter+1));if(value.empty()||value.find_first_of(" \t\r=")!=std::string::npos){reason="invalid_assignment";return false;}
        const auto old=seen.find(key);if(old!=seen.end()&&old->second!=value){reason="conflicting_duplicate";return false;}if(old==seen.end())++assigned;seen[key]=value;
        if(model){if(value!="ACTUAL"&&value!="BETAFLIGHT"){reason="unsupported_model";return false;}set(p,"rates.model",value=="ACTUAL"?1:2);}
        else {double parsed=0;if(value.size()>4||!decimal(value,parsed)||parsed<0||parsed!=std::floor(parsed)||value.find_first_not_of("0123456789")!=std::string::npos){reason="invalid_integer";return false;}set(p,target,parsed);}
    }
    if(!assigned||seen.find("rates_type")==seen.end()){reason="rates_type_required";return false;}
    if(!validate(p)){reason="out_of_range";return false;}set(p,"presetId",0);output=p;return true;
}
inline double degrees(const Profile& p,const char* axis,double input){
    double x=std::clamp(input,-1.,1.);const auto db=get(p,"deadband");if(std::abs(x)<=db)return 0;x=std::copysign((std::abs(x)-db)/(1-db),x);
    const int model=static_cast<int>(get(p,"rates.model"));if(!model){const auto expo=get(p,"expo");return get(p,std::string(axis)+"_rate")*((1-expo)*x+expo*x*x*x);}
    const auto prefix=std::string("rates.")+axis+'.';const auto rate=get(p,prefix+"rcRate"),super=get(p,prefix+"superRate"),expo=get(p,prefix+"expo")/100,limit=get(p,prefix+"limit");
    const auto a=std::abs(x);double y=0;
    if(model==1){const auto center=rate*10;y=x*center+std::max(0.,super*10-center)*a*(std::pow(x,5)*expo+x*(1-expo));}
    else {double rc=rate/100;if(rc>2)rc+=14.54*(rc-2);y=200*rc*(x*a*a*a*expo+x*(1-expo))/std::clamp(1-a*super/100,.01,1.);}
    return std::clamp(y,-limit,limit);
}
inline Profile preset(int id){
    auto p=defaults();set(p,"presetId",std::clamp(id,0,3));
    if(id>=1&&id<=3){set(p,"physics.enabled",1);set(p,"roll_rate",360);set(p,"pitch_rate",360);set(p,"yaw_rate",300);set(p,"expo",.25);set(p,"rate_response",.06);set(p,"motor_response",.035);}
    if(id==1||id==3){set(p,"physics.batteryMassAuto",0);set(p,"physics.propDiameterM",id==1?.0762:.1778);}
    if(id==1){set(p,"physics.bodyMassKg",.22);set(p,"physics.batteryMassKg",.105);set(p,"physics.cameraMassKg",.025);set(p,"physics.bodySizeM.x",.14);set(p,"physics.bodySizeM.y",.14);set(p,"physics.bodySizeM.z",.04);set(p,"physics.batterySizeM.x",.055);set(p,"physics.batterySizeM.y",.03);set(p,"physics.batterySizeM.z",.035);set(p,"physics.armLengthM",.06);set(p,"physics.cameraPosition.x",.045);set(p,"battery.capacity",850);set(p,"battery.cells",4);set(p,"physics.torqueNm.roll",.12);set(p,"physics.torqueNm.pitch",.12);set(p,"physics.torqueNm.yaw",.045);set(p,"camera_tilt",20);set(p,"radius",.10);set(p,"thrust_to_weight",3.5);}
    if(id==3){set(p,"physics.bodyMassKg",.48);set(p,"physics.batteryMassKg",.40);set(p,"physics.cameraMassKg",.04);set(p,"physics.bodySizeM.x",.28);set(p,"physics.bodySizeM.y",.28);set(p,"physics.bodySizeM.z",.05);set(p,"physics.batterySizeM.x",.10);set(p,"physics.batterySizeM.y",.045);set(p,"physics.batterySizeM.z",.05);set(p,"physics.armLengthM",.125);set(p,"physics.cameraPosition.x",.09);set(p,"battery.capacity",3000);set(p,"battery.cells",6);set(p,"physics.torqueNm.roll",.5);set(p,"physics.torqueNm.pitch",.5);set(p,"physics.torqueNm.yaw",.16);set(p,"camera_tilt",25);set(p,"radius",.16);set(p,"thrust_to_weight",4);}
    return p;
}
inline std::array<double,4> massInertia(const Profile& p){
    const char* bodies[]={"body","battery","camera"};const char* axes[]={"x","y","z"};double mass[3]{},pos[3][3]{},size[3][3]{},center[3]{},total=0;
    for(int body=0;body<3;++body){const auto prefix=std::string("physics.")+bodies[body];mass[body]=get(p,prefix+"MassKg");total+=mass[body];
        for(int a=0;a<3;++a){pos[body][a]=body?get(p,prefix+"Position."+axes[a]):0;size[body][a]=get(p,prefix+"SizeM."+axes[a]);center[a]+=mass[body]*pos[body][a];}}
    if(get(p,"physics.batteryMassAuto")==1){const auto automatic=.025+3.7*get(p,"battery.cells")*(get(p,"battery.capacity")/1000)/155;total+=automatic-mass[1];for(int a=0;a<3;++a)center[a]+=(automatic-mass[1])*pos[1][a];mass[1]=automatic;}
    for(auto& coordinate:center)coordinate/=total;std::array<double,4> result{total,0,0,0};
    for(int body=0;body<3;++body)for(int a=0;a<3;++a){const auto b=(a+1)%3,c=(a+2)%3;result[a+1]+=mass[body]*((size[body][b]*size[body][b]+size[body][c]*size[body][c])/12+std::pow(pos[body][b]-center[b],2)+std::pow(pos[body][c]-center[c],2));}
    return result;
}
}
