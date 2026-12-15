"""Generate untextured neighbourhood facades. Run at the repository root."""
import json
import struct
from pathlib import Path

def generate(name, floors, wall, trim, office=False):
    colors = [wall, trim, 'f4dfba', '213643', '527787', '9f6748', 'e3a845', '345d58', '766254', 'bbd2c5']
    faces = [[] for _ in colors]

    def quad(points, color):
        faces[color].append(points)

    def box(x,y,z,w,h,d,c):
        a,b=x-w/2,x+w/2
        k,l=z-d/2,z+d/2
        t=y+h
        for u,v,r,s in [(a,l,b,l),(b,l,b,k),(b,k,a,k),(a,k,a,l)]:
            quad([(u,y,v),(r,y,s),(r,t,s),(u,t,v)],c)
        quad([(a,t,l),(b,t,l),(b,t,k),(a,t,k)],c)
        quad([(a,y,k),(b,y,k),(b,y,l),(a,y,l)],c)

    # Adjacent panels share an edge rather than overlaying glazing on a wall.
    for (dx,dz),columns in [((0,1),3),((1,0),2),((0,-1),3),((-1,0),2)]:
        width = 9 if dz else 6
        depth = 3 if dz else 4.5
        def panel(left,bottom,right,top,c):
            def pt(u,v):
                return (dx*depth+dz*u,v,dz*depth-dx*u)
            quad([pt(left,bottom),pt(right,bottom),pt(right,top),pt(left,top)],c)

        for floor in range(floors):
            h=floor*3
            for i in range(columns):
                x=3*i+1.5-width/2
                entrance=dz==1 and floor==0
                w=1.15 if entrance else .76
                bottom=h if entrance else h+.83
                panel(x-1.5,h,x-w,h+2.8,0)
                panel(x+w,h,x+1.5,h+2.8,0)
                panel(x-w,h+2.33,x+w,h+2.8,0)
                if not entrance:
                    panel(x-w,h,x+w,bottom,0)
                if entrance and i==1:
                    panel(x-w,h,x+w,h+2.33,3)
                    box(x,.03,3.15,2.5,.13,.34,8)
                else:
                    panel(x-w,bottom,x+w,bottom+.14,2)
                    panel(x-w,bottom+.14,x-.05,h+2.33,4 if (i+floor)%2 else 3)
                    panel(x-.05,bottom+.14,x+.05,h+2.33,1)
                    panel(x+.05,bottom+.14,x+w,h+2.33,3)
                if dz==1 and floor and i==1:
                    box(x,h,3.3,2.84,.16,.7,2)
                    box(x,h+.17,3.61,2.8,.62,.12,1)
                    box(x,h+.79,3.61,2.88,.08,.15,2)
                    for side in [-1,1]:
                        box(x+side*1.34,h+.16,3.32,.12,.67,.6,1)
            panel(-width/2,h+2.8,width/2,h+3,2)
    top=floors*3
    box(0,top,0,9.22,.25,6.22,1)
    box(0,top+.25,0,8.98,.13,5.98,2)
    if not office:
        box(-2,top+.38,-1.2,3,.96,2.8,0)
        box(-2,top+1.34,-1.2,3.1,.12,2.9,2)
    box(0,2.35,3.38,8.98,.15,.84,1)
    for i in range(15):
        box((i-7)*.59,2.18,3.78,.59,.26,.11,1 if i%2==0 else (6 if office else 2))
    if office:
        for x in [-4.32,-1.5,1.5,4.32]:
            box(x,0,3.08,.23,2.35,.22,1)

    buf=bytearray()
    views,accessors,primitives,materials=[],[],[],[]
    def put(data,fmt,kind):
        start=len(buf)
        for row in data:
            buf.extend(struct.pack('<'+fmt,*row))
        views.append(dict(buffer=0,byteOffset=start,byteLength=len(buf)-start))
        accessor=dict(bufferView=len(views)-1,componentType=5126 if fmt=='fff' else 5123,
                      count=len(data),type=kind)
        if kind=='VEC3':
            accessor.update(min=list(map(min,zip(*data))),max=list(map(max,zip(*data))))
        accessors.append(accessor)
        return len(accessors)-1
    for c,quads in enumerate(faces):
        if not quads: continue
        pts,normals,indices=[],[],[]
        for q in quads:
            u=[b-a for a,b in zip(q[0],q[1])]
            v=[b-a for a,b in zip(q[0],q[3])]
            n=[u[i-2]*v[i-1]-u[i-1]*v[i-2] for i in range(3)]
            normals.extend([[a/max(map(abs,n)) for a in n]]*4)
            indices.extend([(len(pts)+i,) for i in (0,1,2,0,2,3)])
            pts.extend(q)
        rgb=[(b/255)**1.35 for b in bytes.fromhex(colors[c])]
        materials.append(dict(pbrMetallicRoughness=dict(baseColorFactor=rgb+[1],metallicFactor=0,roughnessFactor=.86)))
        primitives.append(dict(attributes=dict(POSITION=put(pts,'fff','VEC3'),NORMAL=put(normals,'fff','VEC3')),
                               indices=put(indices,'H','SCALAR'),material=len(materials)-1))
    doc=dict(asset=dict(version='2.0'),scene=0,scenes=[dict(nodes=[0])],nodes=[dict(mesh=0)],
             meshes=[dict(name=name,primitives=primitives)],buffers=[dict(byteLength=len(buf))],
             bufferViews=views,accessors=accessors,materials=materials)
    payload=json.dumps(doc,separators=(',',':')).encode()
    payload+=b' '*(-len(payload)%4)
    data=struct.pack('<4sIII4s',b'glTF',2,28+len(payload)+len(buf),len(payload),b'JSON')+payload
    Path('assets/models/'+name+'.glb').write_bytes(data+struct.pack('<I4s',len(buf),b'BIN\0')+buf)

if __name__=='__main__':
    generate('TalMarket',1,'eecc97','a45135')
    generate('TalOffice',2,'e9be89','206462',True)
    generate('TalTerrace',3,'d99a73','775349')
    generate('TalApartments',4,'e3d4ad','477b78')
