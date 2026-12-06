"""Scratch (M10.5-T02): rewrite one asset's texture .import sidecars to Godot 4.8's streamed-texture importer."""
import re, sys, pathlib
importer = sys.argv[2]
for p in sorted(pathlib.Path(sys.argv[1]).glob("*.png.import")):
    t = p.read_text()
    uid = re.search(r'^uid="([^"]+)"', t, re.M)
    params = dict(re.findall(r'^(compress/(?:normal_map|channel_pack|hdr_compression|high_quality))=(.*)$', t, re.M))
    out = ['[remap]', '', f'importer="{importer}"']
    if uid:
        out.append(f'uid="{uid.group(1)}"')
    out += ['', '[params]', '']
    out += [f'{k}={v}' for k, v in params.items()]
    out += ['roughness/mode=0', 'roughness/src_normal=""', 'streaming/max_lod_override=0', 'streaming/min_lod_override=0', '']
    p.write_text("\n".join(out))
    print(p.name, params)
