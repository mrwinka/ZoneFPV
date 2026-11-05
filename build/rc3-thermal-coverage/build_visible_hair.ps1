[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$EngineRoot,
    [string]$EditorExecutable,
    [string]$ProjectPath,
    [string]$PackageRoot,
    [string]$OfficialModReceipt,
    [switch]$IncludeEncoder,
    [switch]$AuthorOnly,
    [switch]$AuthorNullRHI,
    [switch]$ValidateOnly
)

$ErrorActionPreference = 'Stop'
if ($AuthorNullRHI -and -not $AuthorOnly) { throw 'AuthorNullRHI is limited to AuthorOnly graph creation; real cook must compile the shader separately.' }
$projectDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../tools/thermal-material'))
$defaultProjectPath = Join-Path $projectDir 'ZoneFPVThermal.uproject'
$selectedProjectPath = if ($ProjectPath) { [IO.Path]::GetFullPath($ProjectPath) } else { $defaultProjectPath }
$selectedProjectDir = Split-Path -Parent $selectedProjectPath
$externalProject = $selectedProjectPath -ine $defaultProjectPath
if ([IO.Path]::GetExtension($selectedProjectPath) -ine '.uproject') { throw 'ProjectPath must name an existing .uproject file.' }
if (-not $PackageRoot) { $PackageRoot = '/Game/ZoneFPV/Thermal' }
$PackageRoot = $PackageRoot.TrimEnd('/')
$isolatedPlugin = $PackageRoot -cmatch '^/ZoneFPVThermal(?:/[A-Za-z0-9_]+)*$'
$privateGame = $PackageRoot -cmatch '^/Game/ZoneFPV/Thermal(?:/[A-Za-z0-9_]+)*$'
if (-not $isolatedPlugin -and -not $privateGame) {
    throw 'Only the private /Game/ZoneFPV/Thermal or managed /ZoneFPVThermal namespace is writable.'
}
$authorPath = Join-Path $PSScriptRoot 'author_material_visible_hair.py'
$shaderPath = Join-Path $projectDir 'thermal_composite.hlsl'
$namespaceHelper = Join-Path $projectDir 'mod_namespace.py'
$discoveryHelper = Join-Path $projectDir 'asset_discovery.py'
$encoderPath = Join-Path $projectDir 'author_encoder.py'
$officialMod = -not [string]::IsNullOrWhiteSpace($OfficialModReceipt)
if ($IncludeEncoder -and (-not $officialMod -or $PackageRoot -cne '/ZoneFPVThermal/Thermal' -or (-not $AuthorOnly -and -not $ValidateOnly))) {
    throw 'IncludeEncoder requires official-mod AuthorOnly; cook the bundle with the official GSC NewContent pipeline.'
}
if ($officialMod -and (-not $isolatedPlugin -or [IO.Path]::GetFileName($selectedProjectPath) -ine 'Stalker2.uproject')) {
    throw 'OfficialModReceipt requires the SDK project and the isolated /ZoneFPVThermal namespace.'
}
$relativePackage = if ($isolatedPlugin) {
    $(if ($officialMod) { 'Mods' } else { 'Plugins' }) + '/ZoneFPVThermal/Content' + $PackageRoot.Substring('/ZoneFPVThermal'.Length)
} else { 'Content' + $PackageRoot.Substring('/Game'.Length) }
$expectedSourceMaterial = [IO.Path]::GetFullPath((Join-Path $selectedProjectDir "$relativePackage/M_PP_ThermalStencilComposite.uasset"))

# Explicit engine selection only; do not install, download, or discover one by
# launching a project association. No game directory is accepted or modified.
if (-not (Test-Path -LiteralPath $EngineRoot -PathType Container)) {
    throw "EngineRoot does not exist: $EngineRoot. Supply an installed Unreal Engine 5.5 root."
}
$resolvedEngine = (Resolve-Path -LiteralPath $EngineRoot).Path
$editorCandidate = if ($EditorExecutable) { [IO.Path]::GetFullPath($EditorExecutable) } else { Join-Path $resolvedEngine 'Engine/Binaries/Win64/UnrealEditor-Cmd.exe' }
$versionPath = Join-Path $resolvedEngine 'Engine/Build/Build.version'
if (-not (Test-Path -LiteralPath $editorCandidate -PathType Leaf)) {
    throw "Editor executable is absent: $editorCandidate. Zone Kit requires explicit -EditorExecutable pointing to Stalker2/Binaries/Win64/Stalker2ModEditor-Win64-Shipping-Cmd.exe."
}
$editor = (Resolve-Path -LiteralPath $editorCandidate).Path
$enginePrefix = $resolvedEngine.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
if (-not $editor.StartsWith($enginePrefix, [StringComparison]::OrdinalIgnoreCase) -or
    [IO.Path]::GetFileName($editor) -notin @('UnrealEditor-Cmd.exe','Stalker2ModEditor-Win64-Shipping-Cmd.exe')) {
    throw 'EditorExecutable must be a supported commandlet editor inside the explicitly selected EngineRoot.'
}
if ([IO.Path]::GetFileName($selectedProjectPath) -ieq 'Stalker2.uproject' -and
    [IO.Path]::GetFileName($editor) -ine 'Stalker2ModEditor-Win64-Shipping-Cmd.exe') {
    throw 'Open the SDK Stalker2 project only with its own explicit Zone Kit editor. Use the standalone project for stock UE validation.'
}
if (-not (Test-Path -LiteralPath $versionPath -PathType Leaf)) {
    throw "EngineRoot must contain Engine/Build/Build.version."
}
$version = Get-Content -LiteralPath $versionPath -Raw | ConvertFrom-Json
if ($version.MajorVersion -ne 5 -or $version.MinorVersion -ne 5) {
    throw "Unreal Engine 5.5 is required; received $($version.MajorVersion).$($version.MinorVersion)."
}
foreach ($required in @($selectedProjectPath, $authorPath, $shaderPath, $discoveryHelper)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Missing authoring source: $required" }
}
if ($IncludeEncoder -and -not (Test-Path -LiteralPath $encoderPath -PathType Leaf)) { throw 'Encoder authoring source is absent.' }
$pythonPlugin = Join-Path $resolvedEngine 'Engine/Plugins/Experimental/PythonScriptPlugin/PythonScriptPlugin.uplugin'
$scriptingPlugin = Join-Path $resolvedEngine 'Engine/Plugins/Editor/EditorScriptingUtilities/EditorScriptingUtilities.uplugin'
foreach ($requiredPlugin in @($pythonPlugin, $scriptingPlugin)) {
    if (-not (Test-Path -LiteralPath $requiredPlugin -PathType Leaf)) { throw "Required editor scripting plugin is absent: $requiredPlugin" }
}
if ($officialMod) {
    $OfficialModReceipt = [IO.Path]::GetFullPath($OfficialModReceipt)
    if (-not (Test-Path -LiteralPath $OfficialModReceipt -PathType Leaf) -or
        -not (Test-Path -LiteralPath $namespaceHelper -PathType Leaf)) { throw 'Official mod receipt/namespace helper is absent.' }
    $receipt = Get-Content -LiteralPath $OfficialModReceipt -Raw | ConvertFrom-Json
    $ownedModRoot = [IO.Path]::GetFullPath((Join-Path $selectedProjectDir 'Mods/ZoneFPVThermal'))
    $ownedDescriptor = Join-Path $ownedModRoot 'ZoneFPVThermal.uplugin'
    if ($receipt.schema -ne 1 -or $receipt.state -cne 'official_mod_created' -or
        $receipt.creator -cne 'GSCCreatePlainMod' -or $receipt.absent_before -ne $true -or
        $receipt.exit_code -ne 0 -or $receipt.mod_name -cne 'ZoneFPVThermal' -or
        [IO.Path]::GetFullPath($receipt.project) -ine $selectedProjectPath -or
        [IO.Path]::GetFullPath($receipt.path) -ine $ownedModRoot -or
        [IO.Path]::GetFullPath($receipt.descriptor) -ine $ownedDescriptor -or
        (Get-FileHash -LiteralPath $ownedDescriptor).Hash.ToLowerInvariant() -cne $receipt.descriptor_sha256 -or
        (Get-FileHash -LiteralPath $receipt.creation_log).Hash.ToLowerInvariant() -cne $receipt.creation_log_sha256) {
        throw 'Official mod creation receipt does not match the exact selected project/descriptor/log.'
    }
    $sdkEngineConfig = Join-Path $selectedProjectDir 'Config/DefaultEngine.ini'
    $sdkModConfig = Join-Path $selectedProjectDir 'Config/Custom/ModCookNewContent/DefaultGame.ini'
    if (-not (Test-Path -LiteralPath $sdkModConfig -PathType Leaf) -or
        -not (Select-String -LiteralPath $sdkEngineConfig -SimpleMatch '[ModEditorInstalledDerivedDataBackendGraph]' -Quiet)) {
        throw 'The shipped SDK mod cook config/cache graph is absent.'
    }
}
if ($ValidateOnly) {
    [ordered]@{
        validation_only=$true; editor_executable=$editor; engine_root=$resolvedEngine
        project=$selectedProjectPath; package_root=$PackageRoot; engine_version=$version
        namespace_guard_passed=$true; asset_ownership_verified=$false
        required_plugin_descriptors=@($pythonPlugin,$scriptingPlugin); plugin_loading_verified=$false
        editor_invoked=$false; authored=$false; cooked=$false; installed=$false
    } | ConvertTo-Json -Depth 5
    return
}
if ($isolatedPlugin -and -not $officialMod) {
    # A content-only mount keeps generated assets outside SDK /Game packages.
    # Existing project/config/vanilla assets are never rewritten or copied.
    $pluginDir = Join-Path $selectedProjectDir 'Plugins/ZoneFPVThermal'
    $pluginDescriptor = Join-Path $pluginDir 'ZoneFPVThermal.uplugin'
    $ownerName = 'ZoneFPV thermal material authoring'
    if (Test-Path -LiteralPath $pluginDir) {
        if (-not (Test-Path -LiteralPath $pluginDescriptor -PathType Leaf)) { throw "Existing unmanaged plugin directory: $pluginDir" }
        $existingPlugin = Get-Content -LiteralPath $pluginDescriptor -Raw | ConvertFrom-Json
        if ($existingPlugin.CreatedBy -cne $ownerName) { throw "Refusing to adopt an unrelated plugin: $pluginDescriptor" }
    }
    else {
        New-Item -ItemType Directory -Path (Join-Path $pluginDir 'Content') -Force | Out-Null
        [ordered]@{
            FileVersion = 3; Version = 1; VersionName = '1.0'; FriendlyName = 'ZoneFPV Thermal'
            Description = 'Isolated generated thermal compositor authoring content.'
            Category = 'Rendering'; CreatedBy = $ownerName; CanContainContent = $true; EnabledByDefault = $true
            Plugins = @(@{ Name = 'PythonScriptPlugin'; Enabled = $true }, @{ Name = 'EditorScriptingUtilities'; Enabled = $true })
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $pluginDescriptor -Encoding utf8
    }
}

$saved = Join-Path $projectDir 'Saved'
New-Item -ItemType Directory -Path $saved -Force | Out-Null
$buildToken = [Guid]::NewGuid().ToString('N')
$authorLog = Join-Path $saved "thermal-authoring-$buildToken.log"
$cookLog = Join-Path $saved "thermal-cook-$buildToken.log"
$authorStatus = Join-Path $saved 'thermal-authoring.json'
$buildStatus = Join-Path $saved 'thermal-build.json'
$status = [ordered]@{
    schema = 1; state = 'authoring_running'; build_token = $buildToken
    engine_root = $resolvedEngine; editor_executable = $editor; project = $selectedProjectPath; package_root = $PackageRoot
    editor_sha256 = (Get-FileHash -LiteralPath $editor -Algorithm SHA256).Hash.ToLowerInvariant()
    engine_build_version = $version; build_version_sha256 = (Get-FileHash -LiteralPath $versionPath -Algorithm SHA256).Hash.ToLowerInvariant()
    ue_cook_succeeded = $false
    ue_material_compile_verified = $false; shader_dependencies_verified = $false
    game_compatibility_verified = $false; live_visual_qa_verified = $false; installed = $false
    material = $null; hlsl_sha256 = $null; author_log = $authorLog; cook_log = $null
    cooked_materials = @(); cooked_package_files = @(); shader_library_candidates = @()
    author_script_sha256 = (Get-FileHash -LiteralPath $authorPath -Algorithm SHA256).Hash.ToLowerInvariant()
    asset_discovery_sha256 = (Get-FileHash -LiteralPath $discoveryHelper).Hash.ToLowerInvariant()
    build_script_sha256 = (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant()
    required_plugin_descriptors = @($pythonPlugin,$scriptingPlugin)
    author_command = @(); cook_command = @(); author_exit_code = $null; cook_exit_code = $null
    sdk_custom_editor = ([IO.Path]::GetFileName($editor) -ieq 'Stalker2ModEditor-Win64-Shipping-Cmd.exe')
}
$status | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $buildStatus -Encoding utf8
$priorToken = $env:ZONEFPV_THERMAL_BUILD_TOKEN
$priorProject = $env:ZONEFPV_THERMAL_PROJECT_PATH
$priorPackage = $env:ZONEFPV_THERMAL_PACKAGE_ROOT
$priorModReceipt = $env:ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT
$priorIncludeEncoder = $env:ZONEFPV_THERMAL_INCLUDE_ENCODER
function Invoke-ThermalEditor([string[]]$Arguments, [string]$LogPath, [string]$Phase) {
    & $editor @Arguments
    $status[($Phase + '_exit_code')] = $LASTEXITCODE
    if ($LASTEXITCODE -ne 0) { throw "Selected editor failed with exit code $LASTEXITCODE. Log: $LogPath" }
    if (-not (Test-Path -LiteralPath $LogPath -PathType Leaf)) { throw "Editor did not produce its expected log: $LogPath" }
    $errors = Select-String -LiteralPath $LogPath -Pattern 'Failed to compile Material|LogShaderCompilers: Error|LogMaterial: Error|LogCook: Error|CookResults: Error|LogPython: Error|error X[0-9]{4}|\[SM6\].*error' -CaseSensitive:$false
    if ($errors) { throw "Material/shader compilation errors reported. Log: $LogPath" }
}

function Get-ThermalFileRecord([IO.FileInfo]$File) {
    [ordered]@{ path=$File.FullName; bytes=$File.Length; last_write_utc=$File.LastWriteTimeUtc.ToString('o')
        sha256=(Get-FileHash -LiteralPath $File.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
}

try {
    if ($IncludeEncoder) { $status['encoder_script_sha256'] = (Get-FileHash -LiteralPath $encoderPath).Hash.ToLowerInvariant() }
    if ($officialMod) {
        $status['official_mod_receipt'] = $OfficialModReceipt
        $status['namespace_helper_sha256'] = (Get-FileHash -LiteralPath $namespaceHelper).Hash.ToLowerInvariant()
        $status['sdk_session_profile'] = @('-DDC=ModEditorInstalledDerivedDataBackendGraph','-CustomConfig=ModCookNewContent')
        $status['sdk_profile_files'] = @($sdkEngineConfig,$sdkModConfig | ForEach-Object {
            [ordered]@{path=$_;sha256=(Get-FileHash -LiteralPath $_).Hash.ToLowerInvariant()}
        })
    }
    $env:ZONEFPV_THERMAL_BUILD_TOKEN = $buildToken
    $env:ZONEFPV_THERMAL_PROJECT_PATH = $selectedProjectPath
    $env:ZONEFPV_THERMAL_PACKAGE_ROOT = $PackageRoot
    $env:ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT = if ($officialMod) { $OfficialModReceipt } else { $null }
    $env:ZONEFPV_THERMAL_INCLUDE_ENCODER = if ($IncludeEncoder) { '1' } else { $null }
    # Session-only plugin activation does not edit the SDK .uproject/config.
    # PythonScriptCommandlet parses its quoted script value as a Python string:
    # native backslashes (for example \2026 or \tools) become octal/tab escapes.
    # Forward slashes preserve Windows paths through that second parser.
    $enablePlugins = 'PythonScriptPlugin,EditorScriptingUtilities' + $(if ($isolatedPlugin) { ',ZoneFPVThermal' } else { '' })
    $authorArgs = @($selectedProjectPath, '-run=pythonscript', ('-EnablePlugins=' + $enablePlugins), ('-script="{0}"' -f $authorPath.Replace('\', '/')),
        '-unattended', '-nop4', '-nosplash', '-stdout', '-FullStdOutLogOutput', ('-abslog="{0}"' -f $authorLog.Replace('\', '/')))
    if ($officialMod) { $authorArgs += $status.sdk_session_profile }
    if ($AuthorNullRHI) { $authorArgs += '-NullRHI' }
    $status.author_command = $authorArgs
    $status | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $buildStatus -Encoding utf8
    Invoke-ThermalEditor -Arguments $authorArgs -LogPath $authorLog -Phase author
    $authored = Get-Content -LiteralPath $authorStatus -Raw | ConvertFrom-Json
    if ($authored.state -ne 'editor_asset_authored' -or $authored.build_token -ne $buildToken) {
        throw "The current authoring run did not confirm material creation. Status: $authorStatus"
    }
    if ($authored.project -ine $selectedProjectPath -or $authored.package_root -cne $PackageRoot -or
        $authored.material -cne "$PackageRoot/M_PP_ThermalStencilComposite.M_PP_ThermalStencilComposite" -or
        [IO.Path]::GetFullPath($authored.source_material) -ine $expectedSourceMaterial) {
        throw 'Authoring evidence names an unexpected project, package or material file.'
    }
    $shaderHash = (Get-FileHash -LiteralPath $shaderPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($authored.hlsl_sha256 -ne $shaderHash) { throw 'Authored material does not match the current HLSL source.' }
    if ($authored.author_script_sha256 -ne $status.author_script_sha256) { throw 'The current authoring script was not confirmed.' }
    if ($authored.asset_discovery_sha256 -cne $status.asset_discovery_sha256 -or
        (Get-FileHash -LiteralPath $discoveryHelper).Hash.ToLowerInvariant() -cne $status.asset_discovery_sha256) {
        throw 'The current asset discovery helper was not confirmed.'
    }
    if ($officialMod -and (-not $authored.official_mod_namespace.sdk_namespace_readback_verified -or
        $authored.namespace_helper_sha256 -cne $status.namespace_helper_sha256)) {
        throw 'Official mod namespace/helper readback was not confirmed.'
    }
    if (-not $authored.material_properties_readback_verified) { throw 'Generated material property readback was not confirmed.' }
    if ($IncludeEncoder) {
        $encoder = $authored.encoder
        $encoderSource = Join-Path (Split-Path -Parent $expectedSourceMaterial) 'M_ThermalEncoder.uasset'
        if ($encoder.state -cne 'editor_encoder_asset_authored' -or $encoder.build_token -cne $buildToken -or
            $encoder.project -ine $selectedProjectPath -or $encoder.package_root -cne '/ZoneFPVThermal/Thermal' -or
            $encoder.material -cne '/ZoneFPVThermal/Thermal/M_ThermalEncoder.M_ThermalEncoder' -or
            [IO.Path]::GetFullPath($encoder.source_material) -ine $encoderSource -or
            $encoder.author_script_sha256 -cne $status.encoder_script_sha256 -or
            $encoder.namespace_helper_sha256 -cne $status.namespace_helper_sha256 -or
            $encoder.asset_discovery_sha256 -cne $status.asset_discovery_sha256 -or
            -not $encoder.material_properties_readback_verified -or -not $encoder.skeletal_usage_readback_verified -or
            -not $encoder.connection_acknowledgements_verified -or
            (Get-FileHash -LiteralPath $encoderSource).Hash.ToLowerInvariant() -cne $encoder.source_material_sha256) {
            throw 'Owned encoder asset/script/hash/readback evidence was not confirmed.'
        }
        $status['encoder'] = $encoder
    }
    if (-not (Test-Path -LiteralPath $authored.source_material -PathType Leaf) -or
        (Get-FileHash -LiteralPath $authored.source_material -Algorithm SHA256).Hash.ToLowerInvariant() -ne $authored.source_material_sha256) {
        throw 'The saved editor material package does not match current authoring evidence.'
    }
    $status.state = 'editor_asset_authored'
    $status.material = $authored.material
    $status.hlsl_sha256 = $shaderHash
    $status['source_material'] = $authored.source_material
    $status['source_material_sha256'] = $authored.source_material_sha256
    $status['author_log_sha256'] = (Get-FileHash -LiteralPath $authorLog -Algorithm SHA256).Hash.ToLowerInvariant()
    if (-not $AuthorOnly) {
        if ($authored.cook_map -ne '/Engine/Maps/Entry' -or -not $authored.cook_map_available) {
            throw 'The bounded empty engine cook map /Engine/Maps/Entry is unavailable. Select no SDK gameplay map implicitly.'
        }
        # Explicit empty engine map avoids adopting the SDK's default world.
        # Iteration preserves any existing SDK cook sandbox; no cleanup/install.
        $cookArgs = @($selectedProjectPath, '-run=Cook', '-TargetPlatform=Windows', ('-CookDir="{0}"' -f (Split-Path -Parent $authored.source_material).Replace('\', '/')),
            '-Map=/Engine/Maps/Entry', '-NoGameAlwaysCook', '-NoDefaultMaps', '-CookSkipRequests', '-iterate',
            '-unversioned', '-unattended', '-nop4', '-nosplash', '-stdout', '-FullStdOutLogOutput',
            ('-abslog="{0}"' -f $cookLog.Replace('\', '/')))
        if ($officialMod) { $cookArgs += $status.sdk_session_profile }
        $status.cook_command = $cookArgs
        $status['cook_started_utc'] = [DateTime]::UtcNow.ToString('o')
        Invoke-ThermalEditor -Arguments $cookArgs -LogPath $cookLog -Phase cook
        $projectName = [IO.Path]::GetFileNameWithoutExtension($selectedProjectPath)
        $cookedRoot = Join-Path $selectedProjectDir "Saved/Cooked/Windows/$projectName"
        $cookedPackageRoot = Join-Path $cookedRoot $relativePackage
        $cooked = @(Get-ChildItem -LiteralPath $cookedPackageRoot -File -Filter 'M_PP_ThermalStencilComposite.uasset')
        if ($cooked.Count -eq 0) { throw "Cook returned without the requested cooked material under $cookedRoot" }
        $sourceWriteUtc = (Get-Item -LiteralPath $authored.source_material).LastWriteTimeUtc
        if (@($cooked | Where-Object { $_.LastWriteTimeUtc -lt $sourceWriteUtc }).Count -ne 0) {
            throw 'A stale cooked material predates the current saved source. Current cook evidence is insufficient.'
        }
        $packageFiles = @(Get-ChildItem -LiteralPath $cookedPackageRoot -File | Where-Object {
            $_.BaseName -eq 'M_PP_ThermalStencilComposite' -and $_.Extension -in @('.uasset','.uexp','.ubulk','.uptnl')
        })
        # Shader libraries may be shared across the SDK. These are candidates,
        # not a declaration that all dependencies are safe to package/install.
        $libraryRoots = @((Join-Path $cookedRoot 'Content'), (Join-Path $cookedRoot 'Plugins/ZoneFPVThermal/Content'))
        $shaderLibraries = @($libraryRoots | Where-Object { Test-Path -LiteralPath $_ -PathType Container } | ForEach-Object {
            Get-ChildItem -LiteralPath $_ -File | Where-Object { $_.Name -like 'ShaderArchive-*' -or $_.Extension -in @('.ushaderbytecode','.ushadercode') }
        })
        $status.state = 'cooked_not_game_validated'
        $status.ue_cook_succeeded = $true
        $status.cook_log = $cookLog
        $status.cooked_materials = @($cooked | ForEach-Object { $_.FullName })
        $status.cooked_package_files = @($packageFiles | ForEach-Object { Get-ThermalFileRecord $_ })
        $status.shader_library_candidates = @($shaderLibraries | ForEach-Object { Get-ThermalFileRecord $_ })
        $status['cook_log_sha256'] = (Get-FileHash -LiteralPath $cookLog -Algorithm SHA256).Hash.ToLowerInvariant()
        $status['dependency_review_required'] = $true
        $status['shared_shader_settings_verified'] = $false
    }
    $status | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $buildStatus -Encoding utf8
    Write-Output "Thermal material status: $buildStatus"
    Write-Output 'Output remains under the explicitly selected authoring project. Game compatibility and live image quality are not yet verified.'
}
catch {
    $status.state = 'build_failed'
    $status.ue_cook_succeeded = $false
    $status['error'] = $_.Exception.Message
    $status | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $buildStatus -Encoding utf8
    throw
}
finally {
    $env:ZONEFPV_THERMAL_BUILD_TOKEN = $priorToken
    $env:ZONEFPV_THERMAL_PROJECT_PATH = $priorProject
    $env:ZONEFPV_THERMAL_PACKAGE_ROOT = $priorPackage
    $env:ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT = $priorModReceipt
    $env:ZONEFPV_THERMAL_INCLUDE_ENCODER = $priorIncludeEncoder
}
