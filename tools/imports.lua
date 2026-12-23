local ne=require("recomp.ne")
local api=require("win16.api")
require("recomp.cpu").THUNK_SEL=8
require("win16.signatures")
local sigonly={}
for m,t in pairs(api.byOrd) do for o,d in pairs(t) do sigonly[d]=true end end
for _,f in ipairs{"dosfs","kernel","gdi","gdidraw","user","shell","keyboard","mmsystem"} do local ok,e=pcall(require,"win16."..f) if not ok then host.log(f..": "..tostring(e)) end end
local dir=OPTS.dir
for _,e in ipairs(host.list(dir)) do
  if e.name:upper():match("%.EXE$") or e.name:upper():match("UTIL%.DLL$") or e.name:upper():match("^CARDS") or e.name:upper():match("^ABOUT") then
    local m,err=ne.parse(host.read(dir.."/"..e.name,true),e.name)
    if not m then host.log(e.name.." "..tostring(err)) else
      local miss,stub={}, {}
      for i in ipairs(m.segments) do for _,r in ipairs(m:relocations(i)) do
        if r.kind==1 or r.kind==2 then local mod=m.modules[r.a]:upper(); local d,ord,name
          if r.kind==1 then ord=r.b d=api.byOrd[mod] and api.byOrd[mod][ord] else name=m:importName(r.b) d=api.byName[mod.."."..name:upper()] end
          local k=mod.."."..tostring(ord or name)
          if not d then miss[k]=true elseif sigonly[d] then stub[k..":"..d.name]=true end
        elseif r.kind==3 then miss["OSFIXUP"]=true end
      end end
      local function ks(t) local o={} for k in pairs(t) do o[#o+1]=k end table.sort(o) return #o.." "..table.concat(o," ") end
      host.log(e.name.."\n   MISSING "..ks(miss).."\n   STUB "..ks(stub))
    end end end
