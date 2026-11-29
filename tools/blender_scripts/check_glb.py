import glob, json, os, struct, sys
bad=0
for p in sorted(glob.glob("assets/models/*/*.glb")):
    d=open(p,"rb").read(); err=[]
    m,v,tot=struct.unpack_from("<4sII",d,0)
    if m!=b"glTF" or v!=2: err.append("header")
    if tot!=len(d): err.append(f"length {tot}!={len(d)}")
    off=12; chunks=[]
    while off<len(d):
        l,t=struct.unpack_from("<II",d,off); chunks.append((t,off+8,l))
        if l%4: err.append("chunk not 4-aligned")
        off+=8+l
    if off!=len(d): err.append("chunk overrun")
    if chunks[0][0]!=0x4E4F534A: err.append("chunk0 not JSON")
    doc=json.loads(d[chunks[0][1]:chunks[0][1]+chunks[0][2]])
    binlen=chunks[1][2]
    if doc["buffers"][0]["byteLength"]>binlen: err.append("buffer > BIN")
    for i,bv in enumerate(doc["bufferViews"]):
        if bv.get("byteOffset",0)+bv["byteLength"]>doc["buffers"][0]["byteLength"]: err.append(f"view {i} out of range")
    for i,a in enumerate(doc["accessors"]):
        if a["bufferView"]>=len(doc["bufferViews"]): err.append(f"accessor {i} view range")
        if a.get("byteOffset",0)%4: err.append(f"accessor {i} offset")
    for im in doc.get("images",[]):
        if "bufferView" in im: err.append("image keeps bufferView")
        if "uri" not in im: err.append("image no uri")
    pos=doc["accessors"][doc["meshes"][0]["primitives"][0]["attributes"]["POSITION"]]["count"]
    print(("OK  " if not err else "FAIL"),os.path.relpath(p,"assets/models"),len(d),"bytes, vertices:",pos,"," ,len(doc["images"]),"image uris,","doubleSided=",[m.get("doubleSided") for m in doc["materials"]],err or "")
    bad+=bool(err)
sys.exit(bad)
