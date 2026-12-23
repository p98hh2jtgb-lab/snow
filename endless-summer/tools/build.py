"""Packs mod/ into EndlessSummer.zip, the file that goes into the game's mods folder."""
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parent.parent
MOD, OUT = ROOT / 'mod', ROOT / 'EndlessSummer.zip'
with zipfile.ZipFile(OUT, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for path in sorted(p for p in MOD.rglob('*') if p.is_file()):
        z.write(path, path.relative_to(MOD).as_posix())
print(OUT, round(OUT.stat().st_size / 1e6, 1), 'MB')
