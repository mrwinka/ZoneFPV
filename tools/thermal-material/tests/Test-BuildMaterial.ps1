[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
# An executable fixture exercises process arguments/status boundaries. No UE,
# SDK or game executable is used, and all outputs stay in a temporary directory.
$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('zonefpv-author-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fixtureRoot | Out-Null
$resolvedFixtureRoot = [IO.Path]::GetFullPath($fixtureRoot)
try {
    $toolRoot = Join-Path $fixtureRoot '2026 tool'
    $engine = Join-Path $fixtureRoot 'engine'
    $sdkProjectDir = Join-Path $engine 'Stalker2'
    $exe = Join-Path $sdkProjectDir 'Binaries/Win64/Stalker2ModEditor-Win64-Shipping-Cmd.exe'
    New-Item -ItemType Directory -Path $toolRoot,(Split-Path -Parent $exe),(Join-Path $engine 'Engine/Build'),(Join-Path $engine 'Engine/Plugins/Experimental/PythonScriptPlugin'),(Join-Path $engine 'Engine/Plugins/Editor/EditorScriptingUtilities') -Force | Out-Null
    foreach ($file in @('build_material.ps1','author_material.py','thermal_composite.hlsl','ZoneFPVThermal.uproject','mod_namespace.py','author_encoder.py','asset_discovery.py')) {
        Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) $file) -Destination $toolRoot
    }
    '{"MajorVersion":5,"MinorVersion":5,"PatchVersion":4}' | Set-Content -LiteralPath (Join-Path $engine 'Engine/Build/Build.version')
    '{}' | Set-Content -LiteralPath (Join-Path $engine 'Engine/Plugins/Experimental/PythonScriptPlugin/PythonScriptPlugin.uplugin')
    '{}' | Set-Content -LiteralPath (Join-Path $engine 'Engine/Plugins/Editor/EditorScriptingUtilities/EditorScriptingUtilities.uplugin')
    $project = Join-Path $sdkProjectDir 'Stalker2.uproject'
    '{"FileVersion":3}' | Set-Content -LiteralPath $project
    $source = @'
using System;
using System.IO;
using System.Collections.Generic;
using System.Linq;
using System.Security.Cryptography;
using System.Web.Script.Serialization;
public class ThermalEditorFixture {
  static string Hash(string p) { using(var h=SHA256.Create()) return BitConverter.ToString(h.ComputeHash(File.ReadAllBytes(p))).Replace("-","").ToLowerInvariant(); }
  static string Value(string[] args, string key) { return args.First(x=>x.StartsWith(key,StringComparison.OrdinalIgnoreCase)).Substring(key.Length).Trim('"'); }
  public static int Main(string[] args) {
    try {
      string mode=Environment.GetEnvironmentVariable("ZONEFPV_THERMAL_FIXTURE") ?? "ok";
      string project=args[0], dir=Path.GetDirectoryName(project);
      File.AppendAllText(Path.Combine(dir,"fixture-called.txt"),"called\n");
      string log=Value(args,"-abslog=");
      if (log.Contains("\\")) return 23;
      Directory.CreateDirectory(Path.GetDirectoryName(log));
      if (args.Contains("-run=pythonscript")) {
        bool official=!String.IsNullOrEmpty(Environment.GetEnvironmentVariable("ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT"));
        if (!args.Contains("-EnablePlugins=PythonScriptPlugin,EditorScriptingUtilities"+(official?",ZoneFPVThermal":""))) return 20;
        if (official && (!args.Contains("-DDC=ModEditorInstalledDerivedDataBackendGraph") || !args.Contains("-CustomConfig=ModCookNewContent"))) return 25;
        string script=Value(args,"-script=");
        if (script.Contains("\\")) return 24;
        string tool=Path.GetDirectoryName(script), shader=Path.Combine(tool,"thermal_composite.hlsl");
        string package=official?"/ZoneFPVThermal/Thermal":"/Game/ZoneFPV/Thermal";
        string source=official?Path.Combine(dir,"Mods","ZoneFPVThermal","Content","Thermal","M_PP_ThermalStencilComposite.uasset"):
          Path.Combine(dir,"Content","ZoneFPV","Thermal","M_PP_ThermalStencilComposite.uasset");
        Directory.CreateDirectory(Path.GetDirectoryName(source)); File.WriteAllText(source,"fixture source, not a UE asset");
        var status=new Dictionary<string,object> {
          {"state","editor_asset_authored"},{"build_token",mode=="token"?"stale":Environment.GetEnvironmentVariable("ZONEFPV_THERMAL_BUILD_TOKEN")},
          {"material",package+"/M_PP_ThermalStencilComposite.M_PP_ThermalStencilComposite"},
          {"project",project},{"package_root",package},
          {"hlsl_sha256",Hash(shader)},{"author_script_sha256",Hash(script)},
          {"asset_discovery_sha256",Hash(Path.Combine(tool,"asset_discovery.py"))},
          {"source_material",mode=="path"?Path.Combine(dir,"Content","Vanilla.uasset"):source},{"source_material_sha256",Hash(source)},
          {"material_properties_readback_verified",true},{"cook_map","/Engine/Maps/Entry"},{"cook_map_available",mode!="map"}
        };
        if(official) {
          status["namespace_helper_sha256"]=Hash(Path.Combine(tool,"mod_namespace.py"));
          status["official_mod_namespace"]=new Dictionary<string,object>{{"sdk_namespace_readback_verified",true}};
          if(Environment.GetEnvironmentVariable("ZONEFPV_THERMAL_INCLUDE_ENCODER")=="1") {
            string enc=Path.Combine(dir,"Mods","ZoneFPVThermal","Content","Thermal","M_ThermalEncoder.uasset");
            File.WriteAllText(enc,"fixture encoder, not a UE asset");
            status["encoder"]=new Dictionary<string,object>{
              {"state","editor_encoder_asset_authored"},{"build_token",Environment.GetEnvironmentVariable("ZONEFPV_THERMAL_BUILD_TOKEN")},
              {"project",project},{"package_root",package},{"material",package+"/M_ThermalEncoder.M_ThermalEncoder"},
              {"source_material",enc},{"source_material_sha256",Hash(enc)},
              {"author_script_sha256",mode=="encoderhash"?"stale":Hash(Path.Combine(tool,"author_encoder.py"))},
              {"namespace_helper_sha256",Hash(Path.Combine(tool,"mod_namespace.py"))},
              {"asset_discovery_sha256",Hash(Path.Combine(tool,"asset_discovery.py"))},
              {"material_properties_readback_verified",true},{"skeletal_usage_readback_verified",true},
              {"connection_acknowledgements_verified",true}};
          }
        }
        File.WriteAllText(Path.Combine(tool,"Saved","thermal-authoring.json"),new JavaScriptSerializer().Serialize(status));
        File.WriteAllText(log,"fixture author completed"); return 0;
      }
      if (!args.Contains("-run=Cook") || !args.Contains("-NoGameAlwaysCook") || !args.Contains("-NoDefaultMaps") || !args.Contains("-CookSkipRequests")) return 21;
      if (!Path.IsPathRooted(Value(args,"-CookDir=")) || Value(args,"-CookDir=").Contains("\\")) return 22;
      if (mode=="shader") { File.WriteAllText(log,"LogShaderCompilers: Error: fixture compile failure"); return 0; }
      string cooked=Path.Combine(dir,"Saved","Cooked","Windows","Stalker2","Content");
      string target=Path.Combine(cooked,"ZoneFPV","Thermal","M_PP_ThermalStencilComposite.uasset");
      Directory.CreateDirectory(Path.GetDirectoryName(target)); File.WriteAllText(target,"fixture cooked, not a UE asset");
      File.WriteAllText(Path.ChangeExtension(target,".uexp"),"fixture sidecar");
      File.WriteAllText(Path.Combine(cooked,"ShaderArchive-Fixture-PCD3D_SM6.ushaderbytecode"),"fixture shared shader library");
      if(mode=="stale") File.SetLastWriteTimeUtc(target,new DateTime(2000,1,1));
      File.WriteAllText(log,"fixture cook completed"); return 0;
    } catch(Exception e) { Console.Error.WriteLine(e); return 90; }
  }
}
'@
    $fixtureSource = Join-Path $fixtureRoot 'ThermalEditorFixture.cs'
    Set-Content -LiteralPath $fixtureSource -Value $source -Encoding utf8
    $compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
    if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) { throw 'Fixture requires the Windows .NET Framework C# compiler, not Unreal Engine.' }
    & $compiler '/nologo' '/target:exe' '/r:System.Core.dll' '/r:System.Web.Extensions.dll' ('/out:' + $exe) $fixtureSource
    if ($LASTEXITCODE -ne 0) { throw 'Could not compile the commandlet process fixture.' }
    $builder = Join-Path $toolRoot 'build_material.ps1'
    $params = @{EngineRoot=$engine;ProjectPath=$project;EditorExecutable=$exe;PackageRoot='/Game/ZoneFPV/Thermal'}
    $before = (Get-FileHash -LiteralPath $project).Hash
    $validation = & $builder @params -ValidateOnly | ConvertFrom-Json
    if (-not $validation.validation_only -or $validation.editor_invoked -or (Test-Path -LiteralPath (Join-Path $toolRoot 'Saved'))) { throw 'ValidateOnly unexpectedly executed or mutated.' }
    $priorFixture = $env:ZONEFPV_THERMAL_FIXTURE
    $priorAuthorToken = $env:ZONEFPV_THERMAL_BUILD_TOKEN
    $priorAuthorProject = $env:ZONEFPV_THERMAL_PROJECT_PATH
    $priorAuthorPackage = $env:ZONEFPV_THERMAL_PACKAGE_ROOT
    $priorModReceipt = $env:ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT
    $priorIncludeEncoder = $env:ZONEFPV_THERMAL_INCLUDE_ENCODER
    $failurePatterns = @{stale='stale cooked material';shader='compilation errors';token='current authoring run';map='empty engine cook map';path='unexpected project, package or material'}
    foreach ($case in @('ok','stale','shader','token','map','path')) {
        $env:ZONEFPV_THERMAL_FIXTURE = $case
        $failed = $false
        try { & $builder @params | Out-Null } catch { $failed = $true }
        $status = Get-Content -LiteralPath (Join-Path $toolRoot 'Saved/thermal-build.json') -Raw | ConvertFrom-Json
        if ($case -eq 'ok') {
            if ($failed -or -not $status.ue_cook_succeeded -or $status.cooked_package_files.Count -ne 2 -or $status.shader_library_candidates.Count -ne 1) { throw 'Current cook/sidecar inventory fixture failed.' }
            if ($status.game_compatibility_verified -or $status.shader_dependencies_verified -or $status.installed) { throw 'Fixture falsely claimed runtime verification.' }
        } elseif (-not $failed -or $status.state -ne 'build_failed' -or $status.ue_cook_succeeded -or $status.error -notmatch $failurePatterns[$case]) { throw "Failure was incorrectly accepted: $case" }
        if ($env:ZONEFPV_THERMAL_BUILD_TOKEN -cne $priorAuthorToken -or $env:ZONEFPV_THERMAL_PROJECT_PATH -cne $priorAuthorProject -or $env:ZONEFPV_THERMAL_PACKAGE_ROOT -cne $priorAuthorPackage -or $env:ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT -cne $priorModReceipt) { throw 'Author environment variables were not restored.' }
    }
    $env:ZONEFPV_THERMAL_FIXTURE = $priorFixture
    if ((Get-FileHash -LiteralPath $project).Hash -ne $before) { throw 'SDK project fixture changed.' }
    $params.PackageRoot = '/Game/Vanilla'
    $foreignRejected = $false
    try { & $builder @params -ValidateOnly | Out-Null } catch { $foreignRejected = $true }
    if (-not $foreignRejected) { throw 'Foreign namespace was accepted.' }
    $stock = Join-Path $engine 'Engine/Binaries/Win64/UnrealEditor-Cmd.exe'
    New-Item -ItemType Directory -Path (Split-Path -Parent $stock) -Force | Out-Null
    Copy-Item -LiteralPath $exe -Destination $stock
    $params.EditorExecutable = $stock
    $params.PackageRoot = '/Game/ZoneFPV/Thermal'
    $stockRejected = $false
    try { & $builder @params -ValidateOnly | Out-Null } catch { $stockRejected = $_.Exception.Message -match 'only with its own explicit Zone Kit editor' }
    if (-not $stockRejected) { throw 'Stock editor was allowed to open the SDK project.' }
    $modRoot = Join-Path $sdkProjectDir 'Mods/ZoneFPVThermal'
    New-Item -ItemType Directory -Path (Join-Path $modRoot 'Content') -Force | Out-Null
    $descriptor = Join-Path $modRoot 'ZoneFPVThermal.uplugin'
    '{"FriendlyName":"ZoneFPVThermal","CanContainContent":true}' | Set-Content -LiteralPath $descriptor
    $creationLog = Join-Path $fixtureRoot 'creation.log'
    'fixture creator result; not GSC execution' | Set-Content -LiteralPath $creationLog
    $receiptPath = Join-Path $fixtureRoot 'official-mod.json'
    New-Item -ItemType Directory -Path (Join-Path $sdkProjectDir 'Config/Custom/ModCookNewContent') -Force | Out-Null
    '[ModEditorInstalledDerivedDataBackendGraph]' | Set-Content -LiteralPath (Join-Path $sdkProjectDir 'Config/DefaultEngine.ini')
    'fixture SDK custom config' | Set-Content -LiteralPath (Join-Path $sdkProjectDir 'Config/Custom/ModCookNewContent/DefaultGame.ini')
    $receipt = [ordered]@{schema=1;state='official_mod_created';creator='GSCCreatePlainMod';absent_before=$true;exit_code=0;
        mod_name='ZoneFPVThermal';project=$project;path=$modRoot;descriptor=$descriptor;
        descriptor_sha256=(Get-FileHash -LiteralPath $descriptor).Hash.ToLowerInvariant();creation_log=$creationLog;
        creation_log_sha256=(Get-FileHash -LiteralPath $creationLog).Hash.ToLowerInvariant()}
    $receipt | ConvertTo-Json | Set-Content -LiteralPath $receiptPath
    $params.EditorExecutable=$exe
    $params.PackageRoot='/ZoneFPVThermal/Thermal'
    $params.OfficialModReceipt=$receiptPath
    $env:ZONEFPV_THERMAL_FIXTURE='ok'
    $nullRhiCookRejected=$false
    try { & $builder @params -AuthorNullRHI | Out-Null } catch { $nullRhiCookRejected=$_.Exception.Message -match 'limited to AuthorOnly' }
    if (-not $nullRhiCookRejected) { throw 'NullRHI was accepted for a shader cook.' }
    & $builder @params -AuthorOnly -AuthorNullRHI | Out-Null
    $status = Get-Content -LiteralPath (Join-Path $toolRoot 'Saved/thermal-build.json') -Raw | ConvertFrom-Json
    if ('-NullRHI' -notin $status.author_command) { throw 'Explicit author-only NullRHI flag missing.' }
    if ($status.state -ne 'editor_asset_authored' -or $status.ue_cook_succeeded -or $status.ue_material_compile_verified -or
        $status.source_material -ine (Join-Path $modRoot 'Content/Thermal/M_PP_ThermalStencilComposite.uasset') -or
        (Test-Path -LiteralPath (Join-Path $sdkProjectDir 'Plugins/ZoneFPVThermal'))) { throw 'Official Mods path/AuthorOnly boundary failed.' }
    if ($env:ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT -cne $priorModReceipt) { throw 'Official receipt environment leaked.' }
    $params.IncludeEncoder=$true
    & $builder @params -AuthorOnly | Out-Null
    $status=Get-Content -LiteralPath (Join-Path $toolRoot 'Saved/thermal-build.json') -Raw | ConvertFrom-Json
    if (-not $status.encoder -or $status.ue_material_compile_verified -or $status.ue_cook_succeeded -or $env:ZONEFPV_THERMAL_INCLUDE_ENCODER -cne $priorIncludeEncoder) {throw 'Bundle fixture claimed compile or leaked environment.'}
    $env:ZONEFPV_THERMAL_FIXTURE='encoderhash'
    $badEncoderRejected=$false
    try { & $builder @params -AuthorOnly | Out-Null } catch { $badEncoderRejected=$_.Exception.Message -match 'encoder asset/script/hash/readback' }
    if (-not $badEncoderRejected) { throw 'Unbound encoder source was accepted.' }
    $env:ZONEFPV_THERMAL_FIXTURE='ok'
    $calledHash=(Get-FileHash -LiteralPath (Join-Path $sdkProjectDir 'fixture-called.txt')).Hash
    $receipt.descriptor_sha256='0'*64
    $receipt | ConvertTo-Json | Set-Content -LiteralPath $receiptPath
    $badReceiptRejected=$false
    try { & $builder @params -AuthorOnly | Out-Null } catch { $badReceiptRejected=$true }
    if (-not $badReceiptRejected -or (Get-FileHash -LiteralPath (Join-Path $sdkProjectDir 'fixture-called.txt')).Hash -ne $calledHash) { throw 'Changed descriptor receipt was dispatched.' }
    Write-Output 'PASS build fixture: path escapes/spaces, read-only validation, current package + sidecars, stale/error/token/path/map guards, stock-on-SDK guard, official Mods receipt/path/AuthorOnly/environment and pre-dispatch tamper rejection; no SDK/editor/game executed.'
}
finally {
    if (Test-Path variable:priorFixture) { $env:ZONEFPV_THERMAL_FIXTURE = $priorFixture }
    # This is our exact GUID temporary directory; never remove a computed SDK path.
    if ($resolvedFixtureRoot -eq [IO.Path]::GetFullPath($fixtureRoot) -and $resolvedFixtureRoot.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()), [StringComparison]::OrdinalIgnoreCase)) {
        Remove-Item -LiteralPath $resolvedFixtureRoot -Recurse -Force
    }
}
