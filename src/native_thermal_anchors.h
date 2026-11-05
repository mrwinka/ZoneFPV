#pragma once
// Explicit cold weak-ID bootstrap for the one observed Manager serial0 gate.
// This MUTATES the actual object-table serial. It neither roots a borrowed
// UObject nor relaxes camera_view's positive-serial read-only proof.
#include "../tools/thermal-material/prototype/native/native_camera_view_provider.h"
#include "../tools/thermal-material/prototype/native/native_material_holder_provider.h"
#include <memory>
namespace zonefpv::thermal_anchors {
namespace cr=camera_reflection;namespace cv=camera_view;namespace hn=holder_native;namespace cp=camera_prototype;
enum class Status { Unavailable, Rejected, Context, Reentry, Budget, ReadFault,
    GetterFault, Schema, Changed, AlreadyAttempted, Capacity, Allocated, Uncertain };
struct Result {Status status=Status::Unavailable;cp::Identity identity{};
    std::size_t calls=0,reads=0;bool mutationAttempted=false;std::int32_t returnedSerial=0;};
class Provider {
    struct Impl;std::unique_ptr<Impl> impl_;
public:
    Provider(cr::Bindings,hn::Bindings);
    ~Provider();Provider(const Provider&)=delete;Provider&operator=(const Provider&)=delete;
    // `failed` is the actual immediately preceding native observe() result in
    // the same Host call. Never reconstruct it from JSON, a Lua table or flags.
    // Caller owns actual native stack/EngineTick before+after and finishes all
    // native state before Lua output. Next full observe() must run from scratch.
    Result acquireManager(cr::Memory,cr::Context actual,const cv::Observation& failed) noexcept;
};
} // namespace zonefpv::thermal_anchors
