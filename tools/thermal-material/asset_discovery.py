"""Read-only discovery before writing one owned, mounted editor package.

Asset registry absence does not mean a source file is absent. A synchronous
private scan must establish exact on-disk Material metadata before loading it.
Never load assets through AssetData here and never create/adopt a package.
"""
from pathlib import Path


def discover_owned_asset(unreal, assets, asset_path, package, source_asset, owned, trace=None):
    source_asset = Path(source_asset)
    if (asset_path.rsplit("/", 1)[0] != package or source_asset.suffix != ".uasset"
            or source_asset.stem != asset_path.rsplit("/", 1)[-1]):
        raise RuntimeError("Source file and virtual asset package do not match")
    if not source_asset.is_absolute() or source_asset.resolve() != source_asset:
        raise RuntimeError("Refusing a redirected generated material package")
    on_disk = source_asset.exists()
    registry = None
    if on_disk:
        if not source_asset.is_file() or not owned:
            raise RuntimeError(f"Refusing an existing unmanaged asset: {asset_path}")
        if trace:
            trace("scan_owned_source_path")
        helpers = getattr(unreal, "AssetRegistryHelpers", None)
        get_registry = getattr(helpers, "get_asset_registry", None)
        registry = get_registry() if callable(get_registry) else None
        scan = getattr(registry, "scan_paths_synchronous", None)
        if not callable(scan):
            raise RuntimeError("Owned package exists but synchronous asset discovery is unavailable")
        scan([package], force_rescan=True)
    if trace:
        trace("query_asset_registry")
    exists = assets.does_asset_exist(asset_path)
    if type(exists) is not bool:
        raise RuntimeError("Invalid asset registry existence result")
    if exists and not owned:
        raise RuntimeError(f"Refusing to overwrite an existing unmanaged asset: {asset_path}")
    if on_disk and not exists:
        raise RuntimeError("Owned package exists on disk but is absent from the asset registry; refusing duplicate creation")
    if exists and not on_disk:
        raise RuntimeError("Asset registry entry has no owned source file; refusing stale package load")
    if on_disk:
        query = getattr(registry, "get_assets_by_package_name", None)
        if not callable(query):
            raise RuntimeError("Exact on-disk asset metadata query is unavailable")
        rows = query(unreal.Name(asset_path), include_only_on_disk_assets=True)
        # Bound the query before indexing; do not dereference/load an asset.
        if len(rows) != 1:
            raise RuntimeError("Expected exactly one owned on-disk Material asset")
        row = rows[0]
        klass = row.asset_class_path
        if (row.is_valid() is not True or str(row.package_name) != asset_path
                or str(row.asset_name) != asset_path.rsplit("/", 1)[-1]
                or str(klass.package_name) != "/Script/Engine" or str(klass.asset_name) != "Material"):
            raise RuntimeError("Owned on-disk asset metadata does not match the exact Material package")
        if source_asset.resolve() != source_asset or not source_asset.is_file():
            raise RuntimeError("Owned source package changed during discovery")
    return exists
