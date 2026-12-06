"""Rewrite every VRAM-compressed PNG sidecar under a directory to Godot 4.8's streamed texture importer (T19 experiment).
Keeps the uid and the compression keys the streamed importer has; lossless maps (the livery digits) are left alone."""
import re, sys
from pathlib import Path

KEEP = ("compress/high_quality", "compress/hdr_compression", "compress/normal_map", "compress/channel_pack",
        "roughness/mode", "roughness/src_normal")
root = Path(sys.argv[1])
done = skipped = 0
for f in sorted(root.rglob("*.png.import")):
    text = f.read_text()
    params = dict(re.findall(r"^([a-z_0-9/]+)=(.*)$", text.split("[params]", 1)[1], re.M))
    if params.get("compress/mode") != "2":
        skipped += 1
        print("skip (not VRAM compressed):", f.relative_to(root))
        continue
    uid = re.search(r'^uid="[^"]+"$', text, re.M)
    out = '[remap]\n\nimporter="streamed_texture_2d"\ntype="StreamedTexture2D"\n'
    if uid:
        out += uid.group(0) + "\n"
    out += "\n[params]\n\n" + "".join(f"{k}={params[k]}\n" for k in KEEP if k in params)
    out += "streaming/max_lod_override=0\nstreaming/min_lod_override=0\n"
    f.write_text(out)
    done += 1
print(f"streamed {done}, skipped {skipped}")
