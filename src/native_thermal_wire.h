#pragma once
#include "native_thermal_rpc.h"
#include <charconv>
#include <cstdarg>
#include <cstdio>
#include <limits>

namespace zonefpv::thermal_wire {
// Fixed ASCII tokens, never a general-purpose JSON command or arbitrary path.
// Only the reply uses JSON. The native dispatcher recognizes a finite verb set.
struct Request {
    std::array<std::string_view,32> words{};
    std::size_t count=0;
    bool parse(std::string_view input) noexcept {
        count=0;words={};
        if(input.empty()||input.size()>thermal_rpc::inputLimit)return false;
        while(!input.empty()){
            const auto end=input.find(' ');const auto token=input.substr(0,end);
            if(token.empty()||token.size()>128||count==words.size())return false;
            for(const unsigned char c:token)if(c<33||c>126||c=='"'||c=='\\')return false;
            words[count++]=token;
            if(end==input.npos)break;
            input.remove_prefix(end+1);if(input.empty())return false;
        }
        return count>=2&&words[0]=="ZTW1";
    }
    std::string_view at(std::size_t n)const noexcept{return n<count?words[n]:std::string_view{};}
    bool number(std::size_t n,std::uint64_t& value,int base=10)const noexcept {
        value=0;const auto s=at(n);if(s.empty()||s[0]=='+'||s[0]=='-')return false;
        const auto r=std::from_chars(s.data(),s.data()+s.size(),value,base);
        return r.ec==std::errc{}&&r.ptr==s.data()+s.size();
    }
    bool integer(std::size_t n,std::int32_t& value)const noexcept {
        value=0;const auto s=at(n);if(s.empty()||s[0]=='+')return false;
        const auto r=std::from_chars(s.data(),s.data()+s.size(),value);
        return r.ec==std::errc{}&&r.ptr==s.data()+s.size();
    }
};
class Json {
    thermal_rpc::Output& output_;bool good_=true;
public:
    explicit Json(thermal_rpc::Output& out):output_(out){output_.size=0;}
    bool good()const noexcept{return good_;}
    Json& raw(std::string_view s) noexcept {
        if(!good_||s.size()>thermal_rpc::outputLimit-output_.size){good_=false;return *this;}
        std::memcpy(output_.bytes+output_.size,s.data(),s.size());output_.size+=s.size();return *this;
    }
    Json& text(std::string_view s) noexcept {
        raw("\"");for(const unsigned char c:s){
            if(c<32||c>126){good_=false;return *this;}
            if(c=='"'||c=='\\')raw("\\");
            const char v=static_cast<char>(c);raw({&v,1});
        }return raw("\"");
    }
    Json& number(std::uint64_t v) noexcept {
        char b[24]{};const auto r=std::to_chars(b,b+sizeof(b),v);
        if(r.ec!=std::errc{})good_=false;else raw({b,static_cast<std::size_t>(r.ptr-b)});return *this;
    }
    Json& integer(std::int32_t v) noexcept {
        char b[16]{};const auto r=std::to_chars(b,b+sizeof(b),v);
        if(r.ec!=std::errc{})good_=false;else raw({b,static_cast<std::size_t>(r.ptr-b)});return *this;
    }
    Json& boolean(bool v)noexcept{return raw(v?"true":"false");}
};
}
