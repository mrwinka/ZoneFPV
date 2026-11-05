#pragma once
// The single process-owned thermal coordinator. All incoming values remain
// candidates; no serialized diagnostics or Lua flags can create a capability.
#include "native_thermal_rpc.h"
#include "native_thermal_materials.h"
#include "native_thermal_camera.h"
#include <memory>

namespace zonefpv::thermal_runtime {
class Service {
#ifdef ZFPV_THERMAL_SERVICE_TEST
    friend struct TestAccess;
#endif
    struct Impl;
    std::unique_ptr<Impl> impl_;
    static thermal_materials::RootToken materialRoot(holder_native::Context,camera_prototype::Identity,camera_prototype::Identity,const thermal_materials::AssetQualification&,bool);
    static thermal_camera::Material cameraMaterial(camera_prototype::Identity,std::uint64_t,std::uint64_t);
public:
    Service();
    ~Service();
    Service(const Service&)=delete;
    Service& operator=(const Service&)=delete;
    // Called only by the genuine Lua C entry. It owns the protected output
    // boundary and ends every native phase before any Lua allocation occurs.
    int invoke(void* incoming) noexcept;
};
// Deliberately process-lifetime allocation, outside loader-lock initialization.
Service& processService();
}
