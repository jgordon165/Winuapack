import struct, os, pathlib, shutil, subprocess, time, tempfile
CL=bytes.fromhex("0114020000000000C000000000000046")
def text(s): return struct.pack("<H",len(s))+s.encode("utf-16-le")
def idlist(path):
    parts=path.split("\\")
    items=[b"\x1f\x50"+bytes.fromhex("e04fd020ea3a6910a2d808002b30309d"), b"\x2f"+(parts[0]+"\\").encode()+bytes(19)]
    for i,p in enumerate(parts[1:]):
        last=i==len(parts)-2
        b=(b"\x32\0" if last else b"\x31\0")+struct.pack("<IIH",0,0,0x20 if last else 0x10)+p.encode()+b"\0"
        if len(b)%2: b+=b"\0"
        items.append(b)
    d=b"".join(struct.pack("<H",len(x)+2)+x for x in items)+b"\0\0"
    return struct.pack("<H",len(d))+d
def linkinfo(path):
    vol=struct.pack("<IIII",17,3,0,16)+b"\0"
    p=path.encode()+b"\0"; h=28
    size=h+len(vol)+len(p)+1
    return struct.pack("<7I",size,h,1,h,h+len(vol),0,h+len(vol)+len(p))+vol+p+b"\0"
def env(t):
    return struct.pack("<II",0x314,0xA0000001)+t.encode().ljust(260,b"\0")+t.encode("utf-16-le").ljust(520,b"\0")
def lnk(rel=None,ids=None,li=None,args=None,ev=None,extra=0,wd=None,show=1):
    f=0x80|extra; b=b""
    if ids: f|=1; b+=idlist(ids)
    if li: f|=2; b+=linkinfo(li)
    if rel: f|=8; b+=text(rel)
    if wd: f|=0x10; b+=text(wd)
    if args: f|=0x20; b+=text(args)
    if ev: f|=0x200; b+=env(ev)
    return struct.pack("<I16sII",0x4C,CL,f,0x20)+bytes(24)+struct.pack("<IiIHHII",0,0,show,0,0,0,0)+b+bytes(4)
bog=r"C:\Winuapack\T T\T T.exe"; R=".\\T T.exe"
V={"ids+rel":lnk(R,ids=bog),"li+rel":lnk(R,li=bog),"ids+li+rel":lnk(R,ids=bog,li=bog),
"env rel":lnk(R,ev=R),"env rel nopath":lnk("T T.exe",ev="T T.exe"),"ids+li+rel forced nolinkinfo":lnk(R,ids=bog,li=bog,extra=0x100),
"cmd start":lnk(ids=r"C:\Windows\System32\cmd.exe",args='/c start "" "T T.exe"',ev=r"%windir%\System32\cmd.exe",show=7),
"explorer":lnk(ids=r"C:\Windows\explorer.exe",args='"T T.exe"',ev=r"%windir%\explorer.exe"),
"ids rel same name dir":lnk("..\\T T\\T T.exe",ids=bog,li=bog)}
def procs():
    o=subprocess.run(["powershell","-NoProfile","-Command",'Get-Process | ? Path | % { "$($_.Id)|$($_.Path)" }'],capture_output=True,text=True).stdout
    return dict(l.split("|",1) for l in o.splitlines() if "|" in l)
base=pathlib.Path(tempfile.mkdtemp()).resolve()
for how in ("startfile","explorer","invoke"):
  for k,b in V.items():
    d=base/how/k.replace("+","_")/"some folder"/"T T"; d.mkdir(parents=True); shutil.copy(r"C:\Windows\System32\cmd.exe",d/"T T.exe"); l=d/"T T.lnk"; l.write_bytes(b)
    e=""
    try:
        if how=="startfile": os.startfile(l)
        elif how=="explorer": subprocess.Popen(["explorer.exe",str(l)])
        else: subprocess.run(["powershell","-NoProfile","-Command","(New-Object -ComObject Shell.Application).Namespace($env:D).ParseName('T T.lnk').InvokeVerb('open')"],env={**os.environ,"D":str(d)},timeout=20)
    except Exception as x: e=str(x)[:60]
    ok=False
    for _ in range(5):
        time.sleep(.5)
        for i,p in procs().items():
            if p.lower()==str(d/"T T.exe").lower(): ok=True; subprocess.run(["taskkill","/F","/PID",i],capture_output=True)
        if ok: break
    ps=subprocess.run(["powershell","-NoProfile","-Command","(New-Object -ComObject WScript.Shell).CreateShortcut($env:L).TargetPath"],env={**os.environ,"L":str(l)},capture_output=True,text=True).stdout.strip()
    print("RESULT",how,"|",k,"|","WORKS" if ok else "no",e,"| target",ps,"| rewritten",l.read_bytes()!=b,flush=True)
