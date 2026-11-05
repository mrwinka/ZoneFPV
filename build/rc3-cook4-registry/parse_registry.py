"""Bounded data-only parser for this registry's explicit v18/char64 layout.

General field order/name/tag semantics come from pinned CUE4Parse sources in
primary_sources. Exact SDK static deserialization independently confirms the
target's char-count widths differ from that implementation; callers must
explicitly select this profile. No automatic magic scan,
package load, third-party code execution, engine or registry mutation occurs.
"""
from pathlib import Path
import argparse
import hashlib
import json
import struct

GUID = bytes.fromhex('e79e7f713a49b0e93291b3880781381b')
LAYOUT = 'stalker2-cook-v18-char64'
MAX_BYTES = 1024 * 1024


class InvalidRegistry(ValueError):
    pass


def verify_cook4_records(result):
    """Compare parsed record fields, never presence of loose names or strings."""
    prefix = '/ZoneFPVThermal/Thermal/'
    expected = {
        prefix + 'BP_ThermalRetentionHolder.BP_ThermalRetentionHolder': '/Script/Engine.Blueprint',
        prefix + 'BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C': '/Script/Engine.BlueprintGeneratedClass',
        prefix + 'M_PP_ThermalComposite.M_PP_ThermalComposite': '/Script/Engine.Material',
        prefix + 'M_ThermalEncoder.M_ThermalEncoder': '/Script/Engine.Material',
        '/ZoneFPVThermal/ZoneFPVThermal.ZoneFPVThermal': '/Script/GameFeatures.GameFeatureData',
    }
    actual = {a['object_path']: a['class_path'] for a in result['assets']}
    if result['asset_count'] != 5 or result['package_count'] != 4 or actual != expected:
        raise InvalidRegistry('cook4 exact object/class record set differs')
    gfd = next(a for a in result['assets'] if a['class_path'] == '/Script/GameFeatures.GameFeatureData')
    if gfd['tags'].get('PrimaryAssetName') != 'ZoneFPVThermal' or gfd['tags'].get('PrimaryAssetType') != 'GameFeatureData':
        raise InvalidRegistry('cook4 primary asset tags differ')
    return True


class Reader:
    def __init__(self, data):
        if not isinstance(data, bytes) or not 24 <= len(data) <= MAX_BYTES:
            raise InvalidRegistry('file size/type')
        self.data, self.pos = data, 0

    def take(self, size):
        if not 0 <= size <= len(self.data) - self.pos:
            raise InvalidRegistry(f'truncated read at {self.pos:#x}, size {size}')
        value = self.data[self.pos:self.pos + size]
        self.pos += size
        return value

    def scalar(self, fmt):
        return struct.unpack('<' + fmt, self.take(struct.calcsize('<' + fmt)))[0]

    def count(self, maximum, fmt='i'):
        value = self.scalar(fmt)
        if not 0 <= value <= maximum:
            raise InvalidRegistry(f'count {value} at {self.pos:#x}')
        return value


def parse(data, *, layout):
    if layout != LAYOUT:
        raise InvalidRegistry('explicit supported layout required')
    r = Reader(data)
    if r.take(16) != GUID or r.scalar('i') != 18 or r.scalar('I') != 1:
        raise InvalidRegistry('unsupported GUID/version/filter header')
    n = r.count(512)
    if not n:
        raise InvalidRegistry('empty name batch')
    string_bytes = r.count(MAX_BYTES, 'I')
    hash_version = r.scalar('Q')
    hashes_offset = r.pos
    r.take(n * 8)  # Serialized lookup hashes; content is not class authority.
    headers = [r.take(2) for _ in range(n)]
    names, name_offsets = [], []
    names_begin = r.pos
    for h in headers:
        length = ((h[0] & 127) << 8) + h[1]
        if not 1 <= length <= 4096:
            raise InvalidRegistry('name length')
        wide = bool(h[0] & 128)
        name_offsets.append(r.pos)
        try:
            value = r.take(length * (2 if wide else 1)).decode('utf-16-le' if wide else 'utf-8', 'strict')
        except UnicodeError as exc:
            raise InvalidRegistry('name encoding') from exc
        if '\0' in value:
            raise InvalidRegistry('embedded name NUL')
        names.append(value)
    if r.pos - names_begin != string_bytes:
        raise InvalidRegistry('name batch string byte count')

    def name_index(index):
        if not 0 <= index < len(names):
            raise InvalidRegistry('name index')
        return names[index]

    fname_refs = []

    def fname():
        wire_offset = r.pos
        index = r.scalar('I')
        number = r.scalar('I') if index & 0x80000000 else 0
        index &= 0x7fffffff
        if number > 0x7fffffff:
            raise InvalidRegistry('FName number')
        name = name_index(index)
        fname_refs.append({'wire_offset':wire_offset,'name_index':index,'number':number,
                           'name_string_offset':name_offsets[index]})
        return name if not number else name + '_' + str(number - 1)

    store_start = r.pos
    if r.scalar('I') != 0x12345679:
        raise InvalidRegistry('fixed tag begin magic')
    # SDK0x13bf440 reads7x4,2x8,2x4 bytes: BOTH char counts are64-bit.
    # This width choice is explicit; it is not implied by upstream enum version18.
    counts = [r.count(4096) for _ in range(7)]
    ansi_chars, wide_chars = r.count(MAX_BYTES, 'q'), r.count(MAX_BYTES // 2, 'q')
    numberless_pair_count, pair_count = r.count(4096), r.count(4096)
    text_bytes = r.count(MAX_BYTES, 'I')
    nl_names, numbered_names, nl_paths, paths, texts, ansi_count, wide_count = counts
    if numbered_names or paths or texts or wide_count or wide_chars or pair_count or text_bytes:
        raise InvalidRegistry('unsupported nonempty store section')
    numberless_names = [name_index(r.scalar('I')) for _ in range(nl_names)]
    export_paths = []
    for _ in range(nl_paths):
        class_package, class_name, object_name, package = [name_index(r.scalar('I')) for _ in range(4)]
        export_paths.append(f"{class_package}.{class_name}'{package}.{object_name}'")
    ansi_offsets = [r.scalar('I') for _ in range(ansi_count)]
    ansi_begin = r.pos
    ansi = r.take(ansi_chars)
    strings = []
    for offset in ansi_offsets:
        if offset >= len(ansi) or (offset and ansi[offset - 1] != 0):
            raise InvalidRegistry('ANSI offset/string boundary')
        end = ansi.find(b'\0', offset)
        if end < 0:
            raise InvalidRegistry('unterminated ANSI string')
        try:
            strings.append(ansi[offset:end].decode('utf-8', 'strict'))
        except UnicodeError as exc:
            raise InvalidRegistry('ANSI/UTF8 encoding') from exc
    pairs = []
    pairs_begin = r.pos
    for _ in range(numberless_pair_count):
        key, value = name_index(r.scalar('I')), r.scalar('I')
        kind, index = value & 7, value >> 3
        table = {0: strings, 2: numberless_names, 4: export_paths}.get(kind)
        if table is None or index >= len(table):
            raise InvalidRegistry('tag value type/index')
        pairs.append((key, table[index]))
    if r.scalar('I') != 0x87654321:
        raise InvalidRegistry('fixed tag end magic')
    asset_count_offset = r.pos
    asset_count = r.count(64)
    assets = []
    for _ in range(asset_count):
        record_begin = r.pos
        name_ref_begin = len(fname_refs)
        package_path = fname()
        class_package, class_name = fname(), fname()
        package, asset = fname(), fname()
        handle_offset = r.pos
        handle = r.scalar('Q')
        has_numberless = bool(handle >> 63)
        count, begin = (handle >> 32) & 0xffff, handle & 0xffffffff
        if handle & 0x7fff000000000000 or not has_numberless or begin > len(pairs) or count > len(pairs) - begin:
            raise InvalidRegistry('tag map range/flags')
        tags = pairs[begin:begin + count]
        if len({k for k, _ in tags}) != count:
            raise InvalidRegistry('duplicate tag key')
        # All five records use an empty bundle array; reject unsupported bodies.
        if r.count(64) != 0:
            raise InvalidRegistry('nonempty asset bundles unsupported')
        chunks = [r.scalar('i') for _ in range(r.count(64))]
        if any(x < 0 for x in chunks):
            raise InvalidRegistry('negative chunk ID')
        flags = r.scalar('I')
        if not package.startswith('/') or package_path != package.rsplit('/', 1)[0] or '/' in asset or '.' in asset:
            raise InvalidRegistry('noncanonical package/asset path')
        if not class_package.startswith('/Script/') or '/' in class_name or '.' in class_name:
            raise InvalidRegistry('noncanonical class path')
        assets.append({'offset':record_begin,'end_offset':r.pos,'package_path':package_path,
                       'package_name':package,'asset_name':asset,'object_path':package + '.' + asset,
                       'class_package':class_package,'class_name':class_name,'class_path':class_package + '.' + class_name,
                       'fname_refs':fname_refs[name_ref_begin:],
                       'tag_map_offset':handle_offset,'tag_pair_begin':begin,'tag_pair_count':count,
                       'tags':dict(tags),'chunks':chunks,'package_flags':f'0x{flags:08x}'})
    dependency_offset = r.pos
    size = r.scalar('q')
    if size != 4 or r.count(0) != 0:
        raise InvalidRegistry('unsupported dependency section')
    package_count_offset = r.pos
    if r.count(0) != 0 or r.pos != len(data):
        raise InvalidRegistry('nonempty package data or trailing bytes')
    if len({a['object_path'] for a in assets}) != len(assets):
        raise InvalidRegistry('duplicate object path')
    return {'schema':1,'layout':layout,'version':18,'filter_editor_only':True,
            'input_bytes':len(data),'sha256':hashlib.sha256(data).hexdigest(),
            'name_count':n,'name_hash_version':f'0x{hash_version:016x}',
            'offsets':{'name_hashes':hashes_offset,'names':names_begin,'store':store_start,'ansi_strings':ansi_begin,
                       'tag_pairs':pairs_begin,'asset_count':asset_count_offset,'dependencies':dependency_offset,
                       'package_data_count':package_count_offset,'eof':r.pos},
            'store':{'counts32_first7':counts,'ansi_chars64':ansi_chars,'wide_chars64':wide_chars,
                     'numberless_pairs':numberless_pair_count,'pairs':pair_count,'text_bytes':text_bytes},
            'asset_count':asset_count,'package_count':len({a['package_name'] for a in assets}),
            'assets':assets,'all_bytes_consumed':True,
            'limit':'Artifact records only. Target char64 profile is explicit and SDK-static corroborated; no engine execution/runtime mount/class-object proof.'}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('registry', type=Path)
    ap.add_argument('--layout', required=True, choices=[LAYOUT])
    ap.add_argument('--out', required=True, type=Path)
    args = ap.parse_args()
    if args.registry.stat().st_size > MAX_BYTES:
        raise InvalidRegistry('oversized file')
    result = parse(args.registry.read_bytes(), layout=args.layout)
    args.out.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(f"PASS bounded structural parse: {result['asset_count']} asset records/{result['package_count']} packages; EOF {result['input_bytes']}")


if __name__ == '__main__':
    main()
