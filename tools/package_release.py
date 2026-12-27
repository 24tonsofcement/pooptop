"""Build the complete source-game ZIP and a checksum manifest from tracked source."""
import hashlib, json, pathlib, re, zipfile
base=pathlib.Path(__file__).resolve().parents[1]
project=base/"Tabletop Poopbox"
version=re.search(r'^config/version="(\d+\.\d+\.\d+)"$',(project/"project.godot").read_text(),re.M)
if not version: raise SystemExit("Set config/version to three numeric components")
out=base/"dist"
out.mkdir(exist_ok=True)
asset=out/"Tabletop-Poopbox-project.zip"
with zipfile.ZipFile(asset,"w",zipfile.ZIP_DEFLATED,compresslevel=9) as archive:
    for path in sorted(project.rglob("*")):
        name=path.relative_to(base)
        if path.is_file() and not any(p in {".godot",".git","__pycache__","builds"} for p in name.parts) and path.suffix not in {".import",".tmp",".pyc"}:
            archive.write(path,name.as_posix())
with zipfile.ZipFile(asset) as archive:
    assert archive.testzip() is None
    assert "Tabletop Poopbox/project.godot" in archive.namelist()
data={"version":version.group(1),"asset":asset.name,"bytes":asset.stat().st_size,"sha256":hashlib.sha256(asset.read_bytes()).hexdigest()}
(out/"release.json").write_text(json.dumps(data,indent=2)+"\n")
print(data)
