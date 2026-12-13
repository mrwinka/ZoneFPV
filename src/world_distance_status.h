#pragma once
#include <array>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <string>

// Display-only, bounded scalar telemetry. This reader never writes preferences,
// issues engine commands, or converts a partial grid receipt into global range.
namespace worldDistanceStatus {
struct Snapshot {
    std::uint64_t sequence=0;
    bool active=false,limited=false,pending=false,restoring=false,renderKnown=false,renderClamped=false;
    int selected=0,requested=0,effective=0,grids=0,total=10,cap=0,limitKind=0;
    int renderMilli=0,renderState=0;
    bool treeKnown=false,treeClamped=false;int treeMilli=0,treeState=0,treeGridState=0;
    bool farKnown=false,farClamped=false;int farMilli=0,farState=0;
};
inline bool decimal(const std::string& raw,std::uint64_t maximum,std::uint64_t& out){
    if(raw.empty()||raw.size()>16||(raw.size()>1&&raw[0]=='0'))return false;
    std::uint64_t value=0;
    for(const auto c:raw){if(c<'0'||c>'9')return false;const auto digit=static_cast<unsigned>(c-'0');if(digit>maximum||value>(maximum-digit)/10)return false;value=value*10+digit;}
    if(value>maximum)return false;out=value;return true;
}
inline bool parse(const std::string& raw,Snapshot& out){
    if(raw.empty()||raw.size()>192)return false;
    for(const auto c:raw)if(!((c>='0'&&c<='9')||(c>='A'&&c<='Z')||c==' '||c=='\r'||c=='\n'||c=='\t'))return false;
    std::istringstream in(raw);std::string tag,extra;std::array<std::uint64_t,26> values{};
    if(!(in>>tag)||(tag!="ZFPVWD2"&&tag!="ZFPVWD3"&&tag!="ZFPVWD4"&&tag!="ZFPVWD5"))return false;
    const bool hasReason=tag=="ZFPVWD5",trees=tag!="ZFPVWD2",hasFar=hasReason||tag=="ZFPVWD4";
    const size_t count=hasReason?26:hasFar?25:trees?21:16;
    const std::array<std::uint64_t,26> maxima{{9007199254740991ULL,1,6,6,6,13,13,1,1,1,6,1,10000,4,1,1,10000,4,1,2,1,10000,4,1,3,9007199254740991ULL}};
    for(size_t i=0;i<count;++i){std::string value;const auto maximum=i==count-1?9007199254740991ULL:maxima[i];if(!(in>>value)||!decimal(value,maximum,values[i]))return false;}
    if((in>>extra)||values[0]==0||values[0]!=values[count-1]||values[5]>values[6]||(!trees&&values[6]!=10)||(trees&&(values[6]<10||values[6]>13)))return false;
    Snapshot next{};next.sequence=values[0];next.active=values[1]!=0;next.selected=static_cast<int>(values[2]);
    next.total=static_cast<int>(values[6]);next.requested=static_cast<int>(values[3]);next.effective=static_cast<int>(values[4]);next.grids=static_cast<int>(values[5]);
    next.limited=values[7]!=0;next.pending=values[8]!=0;next.restoring=values[9]!=0;next.cap=static_cast<int>(values[10]);
    next.renderKnown=values[11]!=0;next.renderMilli=static_cast<int>(values[12]);next.renderState=static_cast<int>(values[13]);next.renderClamped=values[14]!=0;
    if(next.renderKnown!=(next.renderMilli>0)||next.renderKnown!=(next.renderState==1||next.renderState==2))return false;
    if(trees){next.treeKnown=values[15]!=0;next.treeMilli=static_cast<int>(values[16]);next.treeState=static_cast<int>(values[17]);next.treeClamped=values[18]!=0;next.treeGridState=static_cast<int>(values[19]);
        // MainGrid/HLOD_MainGrid are admitted as a pair. The independent
        // optional non-distant-tree grid is present only for odd totals.
        if(next.treeKnown!=(next.treeMilli>0)||next.treeKnown!=(next.treeState==1||next.treeState==2)||(next.treeClamped&&!next.treeKnown)||(next.treeGridState==1)!=(next.total==11||next.total==13))return false;}
    if(hasFar){next.farKnown=values[20]!=0;next.farMilli=static_cast<int>(values[21]);next.farState=static_cast<int>(values[22]);next.farClamped=values[23]!=0;
        if(next.farKnown!=(next.farMilli>0)||next.farKnown!=(next.farState==1||next.farState==2)||(next.farClamped&&!next.farKnown))return false;}
    if(hasReason){next.limitKind=static_cast<int>(values[24]);if(!next.active||!next.limited||!next.limitKind)return false;}
    if(!next.active&&(next.requested||next.effective||next.grids||next.limited||next.pending||next.restoring||next.renderKnown||next.renderMilli||next.renderState||next.renderClamped||next.treeKnown||next.treeMilli||next.treeState||next.treeClamped||next.treeGridState||next.farKnown||next.farMilli||next.farState||next.farClamped))return false;
    out=next;return true;
}
struct Reader {
    Snapshot value{};
    std::uint64_t changedAt=0;
    bool seen=false,available=false;
    bool accept(const std::string& raw,bool freshFile,std::uint64_t now){
        Snapshot next{};available=false;
        if(!freshFile||!parse(raw,next))return false;
        // A game restart may reset sequence. The duplicate tail and fresh file
        // still have to agree; touching an unchanged packet cannot extend life.
        if(!seen||next.sequence!=value.sequence||now<changedAt){changedAt=now;value=next;seen=true;}
        if(now-changedAt>2000)return false;
        value=next;available=true;return true;
    }
    bool read(const std::filesystem::path& path,std::uint64_t now){
        std::error_code error;const auto stamp=std::filesystem::last_write_time(path,error);
        const auto age=error?std::filesystem::file_time_type::duration::max():std::filesystem::file_time_type::clock::now()-stamp;
        if(error||age<std::filesystem::file_time_type::duration::zero()||age>std::chrono::seconds(2)){available=false;return false;}
        std::ifstream file(path,std::ios::binary);std::array<char,193> buffer{};
        if(!file){available=false;return false;}file.read(buffer.data(),static_cast<std::streamsize>(buffer.size()));
        const auto count=file.gcount();
        if(count<=0||count>192||file.bad()){available=false;return false;}
        return accept(std::string(buffer.data(),static_cast<size_t>(count)),true,now);
    }
};
}
