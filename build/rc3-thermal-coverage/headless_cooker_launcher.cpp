// Owned process forwarder, not engine code. The official GSC child chooses this
// absolute UnrealExe; only its exact bounded Cook invocation reaches the pinned
// SDK executable, with one additional -NullRHI argument. No persistent changes.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <bcrypt.h>
#include <shellapi.h>
#include <algorithm>
#include <array>
#include <cwctype>
#include <string>
#include <vector>

namespace {
constexpr wchar_t sdkExe[]=L"D:\\EpicGames\\STALKER2ZoneKit\\Stalker2\\Binaries\\Win64\\Stalker2ModEditor-Win64-Shipping-Cmd.exe";
constexpr wchar_t sdkCwd[]=L"D:\\EpicGames\\STALKER2ZoneKit\\Stalker2\\Binaries\\Win64";
constexpr char sdkHash[]="efc409414e50c02a345938afa03ac0d3c597c651da6bd27d17eab381a355c830";
const std::vector<std::wstring> required={
 L"-run=Cook",L"-Map=/Engine/Maps/Entry",
 L"-CookDir=D:/EpicGames/STALKER2ZoneKit/Stalker2/Mods/ZoneFPVThermal/ZoneFPVThermal.uplugin",
 L"-TargetPlatform=Windows",L"-ddc=ModEditorInstalledDerivedDataBackendGraph",L"-unversioned",
 L"-outputdir=D:/EpicGames/STALKER2ZoneKit/Stalker2/SavedMods/Cooked/ZoneFPVThermal/Windows/NewContent/Windows",
 L"-IgnoreMissingReferences",L"-NoSaveDevAR",L"-modcooknewcontent",L"-nowrite",L"-CookAgainstFixedBase",
 L"-CustomConfig=ZoneFPVThermalNewContent",L"-fileopenlog",L"-manifests",L"-dlcname=ZoneFPVThermal",
 L"-basedonreleaseversion=Latest",L"-stdout",L"-CrashForUAT",L"-unattended",L"-NoLogTimes"};
std::wstring normalized(std::wstring value){
 for(auto& c:value){if(c==L'/')c=L'\\';c=static_cast<wchar_t>(std::towlower(c));}return value;
}
bool valid(const std::vector<std::wstring>& args){
 if(args.size()<2||args.size()>32||normalized(args[0])!=normalized(L"D:/EpicGames/STALKER2ZoneKit/Stalker2/Stalker2.uproject"))return false;
 std::vector<bool> seen(required.size(),false);bool log=false,utf=false,verbosity=false;
 for(std::size_t i=1;i<args.size();++i){
  if(args[i].size()>4096)return false;const auto arg=normalized(args[i]);bool matched=false;
  for(std::size_t n=0;n<required.size();++n)if(arg==normalized(required[n])){if(seen[n])return false;seen[n]=true;matched=true;break;}
  if(matched)continue;
  if(arg==L"-utf8output"){if(utf)return false;utf=true;continue;}
  if(arg==L"-allowstdoutlogverbosity"){if(verbosity)return false;verbosity=true;continue;}
  const std::wstring prefix=normalized(L"-abslog=D:/EpicGames/STALKER2ZoneKit/Engine/Programs/AutomationTool/Saved/Cook-");
  if(log||arg.compare(0,prefix.size(),prefix)!=0||arg.size()<=prefix.size()+4||arg.substr(arg.size()-4)!=L".txt")return false;
  const auto stamp=arg.substr(prefix.size(),arg.size()-prefix.size()-4);
  if(stamp.find(L"..")!=std::wstring::npos||!std::all_of(stamp.begin(),stamp.end(),[](wchar_t c){return (c>=L'0'&&c<=L'9')||c==L'.'||c==L'-';}))return false;
  log=true;
 }
 return log&&std::all_of(seen.begin(),seen.end(),[](bool value){return value;});
}
std::wstring quote(const std::wstring& value){
 std::wstring result=L"\"";std::size_t slashes=0;
 for(const auto c:value){if(c==L'\\'){++slashes;continue;}result.append(c==L'"'?slashes*2+1:slashes,L'\\');slashes=0;result+=c;}
 result.append(slashes*2,L'\\');return result+L'"';
}
std::string utf8(const std::wstring& value){
 const int count=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,value.data(),static_cast<int>(value.size()),nullptr,0,nullptr,nullptr);
 if(count<=0)return {};std::string result(static_cast<std::size_t>(count),'\0');
 if(WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,value.data(),static_cast<int>(value.size()),result.data(),count,nullptr,nullptr)!=count)return {};return result;
}
std::string json(const std::wstring& value){
 std::string result="\"";for(const char c:utf8(value)){if(c=='\\'||c=='"')result+='\\';if(static_cast<unsigned char>(c)<32)return {};result+=c;}return result+'"';
}
struct File{HANDLE h=INVALID_HANDLE_VALUE;~File(){if(h!=INVALID_HANDLE_VALUE)CloseHandle(h);}};
bool fingerprint(HANDLE file){
 LARGE_INTEGER size{};if(!GetFileSizeEx(file,&size)||size.QuadPart!=452094512)return false;
 BCRYPT_ALG_HANDLE alg=nullptr;BCRYPT_HASH_HANDLE hash=nullptr;bool okay=false;
 if(BCryptOpenAlgorithmProvider(&alg,BCRYPT_SHA256_ALGORITHM,nullptr,0)<0)return false;
 DWORD objectSize=0,got=0;
 if(BCryptGetProperty(alg,BCRYPT_OBJECT_LENGTH,reinterpret_cast<PUCHAR>(&objectSize),sizeof(objectSize),&got,0)>=0){
  std::vector<UCHAR> object(objectSize),buffer(1048576);std::array<UCHAR,32> digest{};
  if(BCryptCreateHash(alg,&hash,object.data(),objectSize,nullptr,0,0)>=0){
   okay=true;DWORD bytes=0;
   for(;;){if(!ReadFile(file,buffer.data(),static_cast<DWORD>(buffer.size()),&bytes,nullptr)){okay=false;break;}if(!bytes)break;if(BCryptHashData(hash,buffer.data(),bytes,0)<0){okay=false;break;}}
   if(okay)okay=BCryptFinishHash(hash,digest.data(),static_cast<ULONG>(digest.size()),0)>=0;
   if(okay){constexpr char digits[]="0123456789abcdef";std::string encoded;for(const auto byte:digest){encoded+=digits[byte>>4];encoded+=digits[byte&15];}okay=encoded==sdkHash;}
   BCryptDestroyHash(hash);
  }
 }
 BCryptCloseAlgorithmProvider(alg,0);return okay;
}
int launch(const std::vector<std::wstring>& original){
 if(!valid(original))return 91;
 File sdk;sdk.h=CreateFileW(sdkExe,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
 if(sdk.h==INVALID_HANDLE_VALUE||!fingerprint(sdk.h))return 92;
 std::array<wchar_t,32768> ownPath{};const DWORD ownLength=GetModuleFileNameW(nullptr,ownPath.data(),static_cast<DWORD>(ownPath.size()));
 if(!ownLength||ownLength>=ownPath.size())return 93;
 const std::wstring own(ownPath.data(),ownLength);const auto slash=own.find_last_of(L"\\/");if(slash==std::wstring::npos)return 93;
 const auto receiptPath=own.substr(0,slash)+L"\\cook5-headless-attempt\\launcher-receipt.json";
 File receipt;receipt.h=CreateFileW(receiptPath.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
 if(receipt.h==INVALID_HANDLE_VALUE)return 94;
 auto args=original;args.push_back(L"-NullRHI");std::wstring command=quote(sdkExe);for(const auto& arg:args)command+=L" "+quote(arg);
 STARTUPINFOW start{};start.cb=sizeof(start);start.dwFlags=STARTF_USESTDHANDLES;
 start.hStdInput=GetStdHandle(STD_INPUT_HANDLE);start.hStdOutput=GetStdHandle(STD_OUTPUT_HANDLE);start.hStdError=GetStdHandle(STD_ERROR_HANDLE);
 PROCESS_INFORMATION process{};
 if(!CreateProcessW(sdkExe,command.data(),nullptr,nullptr,TRUE,CREATE_SUSPENDED|CREATE_NO_WINDOW,nullptr,sdkCwd,&start,&process))return 95;
 std::string body="{\"state\":\"child_created_suspended_pre_execution\",\"headless\":true,\"child_executable\":"+json(sdkExe)+",\"child_sha256\":\""+sdkHash+"\",\"cwd\":"+json(sdkCwd)+",\"child_pid\":"+std::to_string(process.dwProcessId)+",\"child_command_line\":"+json(command)+",\"child_arguments\":[";
 for(std::size_t i=0;i<args.size();++i){if(i)body+=',';body+=json(args[i]);}body+="]}\n";
 DWORD written=0;const bool recorded=WriteFile(receipt.h,body.data(),static_cast<DWORD>(body.size()),&written,nullptr)&&written==body.size()&&FlushFileBuffers(receipt.h);
 if(!recorded||ResumeThread(process.hThread)==static_cast<DWORD>(-1)){TerminateProcess(process.hProcess,96);CloseHandle(process.hThread);CloseHandle(process.hProcess);return 96;}
 const std::string line="ZoneFPVHeadlessCooker child_pid="+std::to_string(process.dwProcessId)+" command="+utf8(command)+"\n";
 WriteFile(start.hStdOutput,line.data(),static_cast<DWORD>(line.size()),&written,nullptr);
 const DWORD waited=WaitForSingleObject(process.hProcess,INFINITE);DWORD code=97;
 if(waited==WAIT_OBJECT_0&&!GetExitCodeProcess(process.hProcess,&code))code=97;
 CloseHandle(process.hThread);CloseHandle(process.hProcess);return static_cast<int>(code);
}
}
int wmain(int argc,wchar_t** argv){
 try{
  if(argc==2&&std::wstring(argv[1])==L"--self-test"){
  std::vector<std::wstring> args={L"D:/EpicGames/STALKER2ZoneKit/Stalker2/Stalker2.uproject"};args.insert(args.end(),required.begin(),required.end());args.push_back(L"-abslog=D:/EpicGames/STALKER2ZoneKit/Engine/Programs/AutomationTool/Saved/Cook-2026.10.20-23.00.00.txt");
  if(!valid(args))return 1;auto bad=args;bad.push_back(L"-NullRHI");if(valid(bad))return 2;bad=args;bad[1]=L"-run=pythonscript";if(valid(bad))return 3;bad=args;bad[3]=L"-CookDir=C:/foreign.uplugin";if(valid(bad))return 4;
  bad=args;bad[7]=L"-outputdir=C:/foreign";if(valid(bad))return 5;bad=args;bad.push_back(required[0]);if(valid(bad))return 6;
  for(const auto& value:std::vector<std::wstring>{L"",L"simple",L"with spaces",L"tail\\",L"quoted\"value",L"slash\\\"quote"}){const auto command=L"test.exe "+quote(value);int count=0;auto parsed=CommandLineToArgvW(command.c_str(),&count);const bool okay=parsed&&count==2&&parsed[1]==value;if(parsed)LocalFree(parsed);if(!okay)return 7;}
  return 0;
  }
  return launch(std::vector<std::wstring>(argv+1,argv+argc));
 }catch(...){return 98;}
}
