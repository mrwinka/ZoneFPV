"""CPU contract model and source palette reader, not an HLSL/UE interpreter.

Palettes come from the authored HLSL; tests supply independent endpoint,
quantization, ordering and visibility oracles. This cannot prove UE sampling,
shader execution, output transfer, temporal alignment or game compatibility.
"""
from bisect import bisect_left
import math
from pathlib import Path
import re
import struct

SOURCE = Path(__file__).with_name('thermal_composite.hlsl')
MODES = (3, 4, 5, 6, 7, 8, 9, 11, 13, 14, 15)
TIERS = (.24, .37, .56, .82)
STENCIL_HEAT = {241: .82, 242: .56, 243: .37, 244: .24}
STENCIL_FOR_HEAT = {v: k for k, v in STENCIL_HEAT.items()}


def f32(value):
    try:
        return struct.unpack('<f', struct.pack('<f', value))[0]
    except OverflowError:
        return math.copysign(float('inf'), value)


def next_f32(value, upward=True):
    """Adjacent positive float32 for numeric boundary tests."""
    value = f32(value)
    if value < 0 or not math.isfinite(value):
        raise ValueError('positive finite float32 required')
    bits = struct.unpack('<I', struct.pack('<f', value))[0]
    return struct.unpack('<f', struct.pack('<I', bits + (1 if upward else -1)))[0]


def read_palettes():
    text = SOURCE.read_text(encoding='utf-8')
    body = text[text.index('float3 Palette'):text.index('\n};')]
    result = {}
    for mode in MODES:
        if mode in (3, 4):
            continue
        if mode == 15:
            fragment = body[body.index('// Mode 15'):]
        else:
            start = body.index(f'if (mode == {mode})')
            fragment = body[start:]
            fragment = fragment[:fragment.index(');') + 2]
        stops = [tuple(float(v.strip()) for v in args.split(','))
                 for args in re.findall(r'float4\(([^()]*)\)', fragment)]
        if len(stops) != 8 or any(len(stop) != 4 for stop in stops):
            raise ValueError(f'Cannot read eight source palette stops for mode {mode}')
        result[mode] = tuple(stops)
    return result


PALETTES = read_palettes()


def palette(heat, mode):
    if mode == 3:
        return (heat,) * 3
    if mode == 4:
        return (1 - heat,) * 3
    stops = PALETTES[mode]
    index = max(1, min(len(stops) - 1, bisect_left([p[0] for p in stops], heat)))
    left, right = stops[index - 1], stops[index]
    fraction = max(0, min(1, (heat - left[0]) / max(right[0] - left[0], .00001)))
    return tuple(left[k] + fraction * (right[k] - left[k]) for k in (1, 2, 3))


def classify_stencil(value):
    value = f32(value)
    if not math.isfinite(value) or not 240.5 <= value < 244.5:
        return None
    tag = math.floor(value + .5)
    return STENCIL_HEAT.get(tag) if abs(value - tag) < .25 else None


def visible(scene_depth, custom_depth):
    a, b = f32(scene_depth), f32(custom_depth)
    return (math.isfinite(a) and math.isfinite(b) and min(a, b) > 0
            and f32(abs(a - b)) <= f32(.25 + f32(max(a, b) * f32(.00001))))


def visible_hair_shell(scene_depth, custom_depth, tag, model):
    """Bounded visible Hair model exception; not front-producer identity."""
    a, b, model = map(f32, (scene_depth, custom_depth, model))
    return (all(math.isfinite(value) for value in (a, b, model))
            and model == 7 and tag == 241 and a > 0 and b > a
            and f32(b - a) <= f32(30))


def normal_shape(normal, view):
    n, v = tuple(map(f32, normal)), tuple(map(f32, view))
    squared = [f32(sum(f32(c * c) for c in vector)) for vector in (n, v)]
    if not all(math.isfinite(c) for c in n + v + tuple(squared)) or min(squared) <= f32(.00001):
        return .5
    # An independent normalized-vector formulation, evaluated on the CPU.
    n = tuple(c / math.sqrt(squared[0]) for c in n)
    v = tuple(c / math.sqrt(squared[1]) for c in v)
    return .85 * max(0, min(1, sum(a * b for a, b in zip(n, v)))) + .15 * max(0, min(1, n[2] * .5 + .5))


def apparent_heat(tag, normal, view, volume, base_color, roughness, metallic, ao, model):
    """Independent CPU material-response oracle; never substitutes for GPU QA."""
    model = f32(model)
    model = math.floor(model+.5) if math.isfinite(model) and -.5 <= model < 12.5 else -1
    skin = tag == 241
    if model == 8:
        skin = False
    heat = .82 if skin else {243:.37,244:.24}.get(tag,.56)
    span = .13 if skin else {243:.18,244:.12}.get(tag,.24)
    color = tuple(map(f32,base_color))
    if not all(math.isfinite(v) for v in color):
        color = (.25,)*3
    color = tuple(max(0,min(1,v)) for v in color)
    def unit(v, fallback):
        v=f32(v)
        return max(0,min(1,v)) if math.isfinite(v) else fallback
    roughness,metallic,ao = unit(roughness,.65),unit(metallic,0),unit(ao,1)
    if model == 9:
        heat,span=.32,.12
    luma=sum(v*w for v,w in zip(color,(.2126,.7152,.0722)))
    detail=.6*(math.sqrt(luma)-.5)+.15*(roughness-.65)-.04*metallic+.5*(ao-1)
    detail+=2.4*(max(0,min(.25,volume))/.25)*(normal_shape(normal,view)-.5)
    return max(.04,min(.985,heat+span*detail/(1+abs(detail))))


def composite(scene=(.2, .4, .6), normal=(0, 0, 1),
              view=(0, 0, 1), scene_depth=1000, custom_depth=1000, custom_stencil=241,
              mode=3, stencil_id=241, volume=.18, world_floor=.10, world_ceiling=.46,
              base_color=(.25,.25,.25), roughness=.65, metallic=0, ao=1, model=1):
    scene = tuple(map(f32, scene))
    mode, stencil_id, volume, world_floor, world_ceiling = map(
        f32, (mode, stencil_id, volume, world_floor, world_ceiling))
    if not all(math.isfinite(c) for c in (mode, stencil_id, volume, world_floor, world_ceiling)):
        return scene, 'bypass'
    if not 2.5 <= mode < 15.5:
        return scene, 'bypass'
    mode = math.floor(mode + .5)
    if mode not in MODES:
        return scene, 'bypass'
    luma = sum(max(0, min(1, c)) * weight for c, weight in zip(scene, (.2126, .7152, .0722)))
    floor = max(.02, min(.25, world_floor))
    ceiling = max(.3, min(.65, world_ceiling))
    grey = floor + (ceiling - floor) * luma ** 1.05
    bright=max(0,min(1,(luma-.65)/(.98-.65)))
    radiance=bright*bright*(3-2*bright)
    world = scene if mode == 9 else tuple((1-grey if mode==4 else grey)*(1-.85*radiance)+c*.85*radiance for c in palette(.94,mode))
    tier = classify_stencil(custom_stencil)
    wanted = math.floor(stencil_id + .5) if .5 <= stencil_id < 255.5 else 0
    if mode == 15:
        if not all(math.isfinite(f32(v)) for v in (scene_depth,custom_depth,custom_stencil)):
            return (1,0,1), 'world'
        if tier is None or wanted != 241:
            return (0,.65,.85), 'world'
        a,b=f32(scene_depth),f32(custom_depth)
        if min(a,b)<=0:return (1,0,1),'world'
        if not visible(a,b):
            return ((1,.8,0) if b>a else (.1,.2,1)), 'world'
        return (.1,.9,.15), 'target'
    tag = math.floor(f32(custom_stencil)+.5) if tier is not None else 0
    if tier is None or wanted != 241 or not (visible(scene_depth, custom_depth)
                                           or visible_hair_shell(scene_depth, custom_depth, tag, model)):
        return world, 'world'
    heat = apparent_heat(tag,normal,view,volume,base_color,roughness,metallic,ao,model)
    if mode == 8:
        heat = .74 + (.98 - .74) * heat
    elif mode == 11:
        heat = .76 + (.98 - .76) * heat
    return tuple(max(0,min(1,c)) for c in palette(heat,mode)), 'target'
