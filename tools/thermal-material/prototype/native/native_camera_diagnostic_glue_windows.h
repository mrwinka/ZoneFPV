#pragma once
#include "native_camera_diagnostic_glue.h"
#ifdef _WIN32
namespace zonefpv::camera_diagnostic::glue {
class WindowsFiles final : public Files {
public:
    // Production entry derives this directory from its own module handle.
    static std::unique_ptr<WindowsFiles> forModule(HMODULE module);
    // Explicit directory seam for standalone real-filesystem tests only.
    static std::unique_ptr<WindowsFiles> forDirectory(std::wstring directory);
    ~WindowsFiles() override;
    bool clearStatus() override;
    bool consume(std::string& text) override;
    bool publish(std::string_view text) override;
    const std::wstring& directory() const { return directory_; }
private:
    WindowsFiles(HANDLE handle, std::wstring directory) : directoryHandle_(handle), directory_(std::move(directory)) {}
    HANDLE directoryHandle_ = INVALID_HANDLE_VALUE;
    std::wstring directory_{};
    std::wstring unique(const wchar_t* suffix) const;
    bool replace(std::string_view text);
};
} // namespace zonefpv::camera_diagnostic::glue
extern "C" __declspec(dllexport) int zonefpv_camera_diagnostic_open(void*) noexcept;
extern "C" __declspec(dllexport) int zonefpv_camera_diagnostic_query(void*) noexcept;
extern "C" __declspec(dllexport) int zonefpv_camera_diagnostic_close(void*) noexcept;
#endif
