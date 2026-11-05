#pragma once
// Fixed literal vocabulary and private storage only. No observed name becomes
// its own expected identity; no arbitrary caller text or constructor override.
#include "ue4ss_camera_owner_profile.h"
#include <cstring>
#include <cstddef>
namespace zonefpv::camera_owner {
enum class Literal { CameraComponent, EnginePackage, BlendableInterface, AddFunction, RemoveFunction,
    BlendableParameter, WeightParameter, Count };
constexpr std::size_t ownerLiteralCount = static_cast<std::size_t>(Literal::BlendableParameter);
inline const wchar_t* text(Literal literal) {
    switch(literal) {
    case Literal::CameraComponent:return L"CameraComponent";
    case Literal::EnginePackage:return L"/Script/Engine";
    case Literal::BlendableInterface:return L"BlendableInterface";
    case Literal::AddFunction:return L"AddOrUpdateBlendable";
    case Literal::RemoveFunction:return L"RemoveBlendable";
    case Literal::BlendableParameter:return L"InBlendableObject";
    case Literal::WeightParameter:return L"InWeight";
    case Literal::Count:return nullptr;
    }
    return nullptr;
}
struct alignas(8) NameStorage { std::uint32_t comparison=0,number=0; };
static_assert(sizeof(NameStorage)==8 && offsetof(NameStorage,number)==4);
inline std::uint64_t word(const NameStorage& name) {std::uint64_t value=0;std::memcpy(&value,&name,8);return value;}
inline bool plain(std::uint64_t name) {return (name>>32)==0 && static_cast<std::uint32_t>(name)!=0;}
}
