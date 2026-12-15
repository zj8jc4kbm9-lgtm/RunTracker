from pathlib import Path
import shutil
root = Path("Upstream")
out = Path("Game")
if out.exists(): shutil.rmtree(out)
out.mkdir()
for name in ["assets","js"]:
    shutil.copytree(root/name, out/name)
for name in ["index.html","LICENSE","README.md"]:
    shutil.copy2(root/name,out/name)
html=(out/"index.html").read_text()
html=html.replace("initial-scale=1, viewport-fit=cover","initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover")
html=html.replace("</style>", """
html,body { box-sizing:border-box; padding: 0 env(safe-area-inset-right) 0 env(safe-area-inset-left); }
canvas { border:0; box-shadow:none; -webkit-user-select:none; user-select:none; }
</style>""")
(out/"index.html").write_text(html)
assert len(list((out/"assets").rglob("*.png"))) > 10
print("Bundled assets:",len(list((out/"assets").rglob("*.png"))))
