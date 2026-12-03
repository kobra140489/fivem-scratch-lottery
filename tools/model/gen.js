// Generates the dispenser models as CodeWalker XML (.ydr.xml + .ytyp.xml).
// Usage: node gen.js <output folder>
// Coordinates: metres, Z up, origin at the bottom centre, FRONT faces +Y.
const fs = require('fs');
const path = require('path');
const out = process.argv[2];
if (!out) { console.error('usage: node gen.js <output folder>'); process.exit(1); }

const TEX = 'scratch_lottery_atlas';
const S = 1024;
// texture regions in pixels: [x, y, w, h]  (must match atlas.html)
const R = {
  standFront: [0, 0, 400, 1000],
  counterPanel: [416, 0, 600, 546],
  counterHeader: [416, 560, 600, 150],
  standHeader: [416, 720, 600, 220],
  body: [440, 976, 16, 16],
  red: [520, 976, 16, 16],
  metal: [600, 976, 16, 16],
  black: [680, 976, 16, 16],
};

const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const norm = (a) => { const l = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };

class Mesh {
  constructor() { this.v = []; this.i = []; this.faces = []; }
  // Corners as seen from OUTSIDE: top-left, bottom-left, bottom-right, top-right.
  // "outward" is a rough outward direction, used to double-check the winding.
  quad(tl, bl, br, tr, region, outward) {
    const [rx, ry, rw, rh] = R[region];
    const u0 = rx / S, v0 = ry / S, u1 = (rx + rw) / S, v1 = (ry + rh) / S;
    let pts = [[tl, u0, v0], [bl, u0, v1], [br, u1, v1], [tr, u1, v0]];
    let n = norm(cross(sub(bl, tl), sub(br, tl)));
    const flipped = dot(n, outward) < 0;
    if (flipped) { pts = [pts[0], pts[3], pts[2], pts[1]]; n = [-n[0], -n[1], -n[2]]; }
    if (flipped && rw > 16) console.warn('WARNING: textured face ' + region + ' is mirrored');
    this.faces.push({ q: flipped ? [tl, tr, br, bl] : [tl, bl, br, tr], region });
    const b = this.v.length;
    for (const [p, u, v] of pts) this.v.push({ p, n, u, v });
    this.i.push(b, b + 1, b + 2, b, b + 2, b + 3);
  }
  // Axis-aligned box. faces: optional map of side -> region; default region for the rest.
  box(min, max, def, faces = {}) {
    const [x0, y0, z0] = min, [x1, y1, z1] = max;
    const f = (k) => faces[k] || def;
    // front (+Y): viewer at +Y, sees +X on the left
    this.quad([x1, y1, z1], [x1, y1, z0], [x0, y1, z0], [x0, y1, z1], f('front'), [0, 1, 0]);
    this.quad([x0, y0, z1], [x0, y0, z0], [x1, y0, z0], [x1, y0, z1], f('back'), [0, -1, 0]);
    this.quad([x1, y0, z1], [x1, y0, z0], [x1, y1, z0], [x1, y1, z1], f('right'), [1, 0, 0]);
    this.quad([x0, y1, z1], [x0, y1, z0], [x0, y0, z0], [x0, y0, z1], f('left'), [-1, 0, 0]);
    this.quad([x1, y0, z1], [x1, y1, z1], [x0, y1, z1], [x0, y0, z1], f('top'), [0, 0, 1]);
    this.quad([x1, y1, z0], [x1, y0, z0], [x0, y0, z0], [x0, y1, z0], f('bottom'), [0, 0, -1]);
  }
  bounds() {
    const mn = [1e9, 1e9, 1e9], mx = [-1e9, -1e9, -1e9];
    for (const { p } of this.v) for (let k = 0; k < 3; k++) { mn[k] = Math.min(mn[k], p[k]); mx[k] = Math.max(mx[k], p[k]); }
    const c = [(mn[0] + mx[0]) / 2, (mn[1] + mx[1]) / 2, (mn[2] + mx[2]) / 2];
    let r = 0;
    for (const { p } of this.v) r = Math.max(r, Math.hypot(p[0] - c[0], p[1] - c[1], p[2] - c[2]));
    return { mn, mx, c, r };
  }
}

// ---------------------------------------------------------------- counter-top display
function counter() {
  const m = new Mesh();
  const X = 0.28;
  // side profile [y, z]
  const P = { bb: [-0.17, 0], fb: [0.17, 0], lip: [0.17, 0.05], st: [-0.03, 0.52], ht: [-0.03, 0.66], tb: [-0.17, 0.66] };
  const L = (p) => [X, p[0], p[1]];    // +X end
  const Rr = (p) => [-X, p[0], p[1]];  // -X end
  m.quad(L(P.lip), L(P.fb), Rr(P.fb), Rr(P.lip), 'red', [0, 1, 0]);                 // front lip
  m.quad(L(P.st), L(P.lip), Rr(P.lip), Rr(P.st), 'counterPanel', [0, 1, 0.4]);      // sloped ticket panel
  m.quad(L(P.ht), L(P.st), Rr(P.st), Rr(P.ht), 'counterHeader', [0, 1, 0]);         // header sign
  m.quad(L(P.tb), L(P.ht), Rr(P.ht), Rr(P.tb), 'body', [0, 0, 1]);                  // top
  m.quad(Rr(P.tb), Rr(P.bb), L(P.bb), L(P.tb), 'body', [0, -1, 0]);                 // back
  m.quad(L(P.fb), L(P.bb), Rr(P.bb), Rr(P.fb), 'black', [0, 0, -1]);                // bottom
  for (const [E, o] of [[L, [1, 0, 0]], [Rr, [-1, 0, 0]]]) {                          // sides
    m.quad(E(P.st), E(P.bb), E(P.fb), E(P.lip), 'body', o);
    m.quad(E(P.tb), E(P.bb), E(P.st), E(P.ht), 'body', o);
  }
  // red trim rails along both edges of the sloped panel
  return m;
}

// ---------------------------------------------------------------- floor machine
function stand() {
  const m = new Mesh();
  m.box([-0.30, -0.22, 0.00], [0.30, 0.22, 1.50], 'body', { front: 'standFront', bottom: 'black' });
  m.box([-0.31, -0.23, 1.50], [0.31, 0.25, 1.72], 'red', { front: 'standHeader', back: 'body', top: 'body' });
  m.box([-0.21, 0.22, 0.155], [0.21, 0.275, 0.19], 'metal');   // ticket tray shelf
  m.box([-0.31, -0.23, 0.00], [0.31, 0.23, 0.035], 'black');   // plinth
  return m;
}

// ---------------------------------------------------------------- XML writers
const f = (n) => (Math.abs(n) < 1e-7 ? 0 : n).toFixed(6).replace(/\.?0+$/, '') || '0';
const v3 = (tag, a) => `<${tag} x="${f(a[0])}" y="${f(a[1])}" z="${f(a[2])}" />`;
const v4 = (tag, a) => `<${tag} x="${f(a[0])}" y="${f(a[1])}" z="${f(a[2])}" w="0" />`;

function boundsXml(b) {
  const size = sub(b.mx, b.mn);
  const vol = size[0] * size[1] * size[2];
  const common = (unk) => `
   <BoxMin x="${f(b.mn[0])}" y="${f(b.mn[1])}" z="${f(b.mn[2])}" />
   <BoxMax x="${f(b.mx[0])}" y="${f(b.mx[1])}" z="${f(b.mx[2])}" />
   <BoxCenter x="${f(b.c[0])}" y="${f(b.c[1])}" z="${f(b.c[2])}" />
   <SphereCenter x="${f(b.c[0])}" y="${f(b.c[1])}" z="${f(b.c[2])}" />
   <SphereRadius value="${f(Math.hypot(size[0], size[1], size[2]) / 2)}" />
   <Margin value="0.04" />
   <Volume value="${f(vol)}" />
   <Inertia x="${f((size[1] ** 2 + size[2] ** 2) / 12)}" y="${f((size[0] ** 2 + size[2] ** 2) / 12)}" z="${f((size[0] ** 2 + size[1] ** 2) / 12)}" />
   <MaterialIndex value="0" />
   <MaterialColourIndex value="0" />
   <ProceduralID value="0" />
   <RoomID value="0" />
   <PedDensity value="0" />
   <UnkFlags value="0" />
   <PolyFlags value="0" />
   <UnkType value="${unk}" />`;
  return ` <Bounds type="Composite">${common(2)}
   <Children>
    <Item type="Box">${common(1)}
     <CompositeTransform>
      1 0 0 0
      0 1 0 0
      0 0 1 0
      0 0 0 1
     </CompositeTransform>
     <CompositeFlags1>MAP_WEAPON, MAP_DYNAMIC, MAP_ANIMAL, MAP_COVER, MAP_VEHICLE</CompositeFlags1>
     <CompositeFlags2>VEHICLE_NOT_BVH, VEHICLE_BVH, PED, RAGDOLL, ANIMAL, ANIMAL_RAGDOLL, OBJECT, PLANT, PROJECTILE, EXPLOSION, FORKLIFT_FORKS, TEST_WEAPON, TEST_CAMERA, TEST_AI, TEST_SCRIPT, TEST_VEHICLE_WHEEL</CompositeFlags2>
    </Item>
   </Children>
 </Bounds>`;
}

function ydrXml(name, m) {
  const b = m.bounds();
  const rows = m.v.map(({ p, n, u, v }) =>
    `       ${f(p[0])} ${f(p[1])} ${f(p[2])}   ${f(n[0])} ${f(n[1])} ${f(n[2])}   255 255 255 255   ${f(u)} ${f(v)}`).join('\n');
  const idx = [];
  for (let k = 0; k < m.i.length; k += 15) idx.push('       ' + m.i.slice(k, k + 15).join(' '));
  return `<?xml version="1.0" encoding="UTF-8"?>
<Drawable>
 <Name>${name}</Name>
 ${v3('BoundingSphereCenter', b.c)}
 <BoundingSphereRadius value="${f(b.r)}" />
 ${v3('BoundingBoxMin', b.mn)}
 ${v3('BoundingBoxMax', b.mx)}
 <LodDistHigh value="9998" />
 <LodDistMed value="9998" />
 <LodDistLow value="9998" />
 <LodDistVlow value="9998" />
 <FlagsHigh value="1" />
 <FlagsMed value="0" />
 <FlagsLow value="0" />
 <FlagsVlow value="0" />
 <ShaderGroup>
  <TextureDictionary>
   <Item>
    <Name>${TEX}</Name>
    <Unk32 value="0" />
    <Usage>DIFFUSE</Usage>
    <UsageFlags>NOT_HALF</UsageFlags>
    <ExtraFlags value="0" />
    <Width value="1024" />
    <Height value="1024" />
    <MipLevels value="11" />
    <Format>D3DFMT_DXT1</Format>
    <FileName>${TEX}.dds</FileName>
   </Item>
  </TextureDictionary>
  <Shaders>
   <Item>
    <Name>default</Name>
    <FileName>default.sps</FileName>
    <RenderBucket value="0" />
    <Parameters>
     <Item name="DiffuseSampler" type="Texture">
      <Name>${TEX}</Name>
      <Unk32 value="128" />
     </Item>
     <Item name="matMaterialColorScale" type="Vector" x="1" y="0" z="0" w="1" />
     <Item name="HardAlphaBlend" type="Vector" x="1" y="0" z="0" w="0" />
     <Item name="useTessellation" type="Vector" x="0" y="0" z="0" w="0" />
     <Item name="wetnessMultiplier" type="Vector" x="1" y="0" z="0" w="0" />
     <Item name="globalAnimUV1" type="Vector" x="0" y="1" z="0" w="0" />
     <Item name="globalAnimUV0" type="Vector" x="1" y="0" z="0" w="0" />
    </Parameters>
   </Item>
  </Shaders>
 </ShaderGroup>
 <DrawableModelsHigh>
  <Item>
   <RenderMask value="255" />
   <Flags value="1" />
   <HasSkin value="0" />
   <BoneIndex value="0" />
   <Unknown1 value="0" />
   <Geometries>
    <Item>
     <ShaderIndex value="0" />
     ${v4('BoundingBoxMin', b.mn)}
     ${v4('BoundingBoxMax', b.mx)}
     <VertexBuffer>
      <Flags value="0" />
      <Layout type="GTAV1">
       <Position />
       <Normal />
       <Colour0 />
       <TexCoord0 />
      </Layout>
      <Data>
${rows}
      </Data>
     </VertexBuffer>
     <IndexBuffer>
      <Data>
${idx.join('\n')}
      </Data>
     </IndexBuffer>
    </Item>
   </Geometries>
  </Item>
 </DrawableModelsHigh>
${boundsXml(b)}
</Drawable>
`;
}

function ytypXml(models) {
  const items = models.map(({ name, m }) => {
    const b = m.bounds();
    return `  <Item type="CBaseArchetypeDef">
   <lodDist value="100" />
   <flags value="32" />
   <specialAttribute value="0" />
   ${v3('bbMin', b.mn)}
   ${v3('bbMax', b.mx)}
   ${v3('bsCentre', b.c)}
   <bsRadius value="${f(b.r)}" />
   <hdTextureDist value="100" />
   <name>${name}</name>
   <textureDictionary />
   <clipDictionary />
   <drawableDictionary />
   <physicsDictionary>${name}</physicsDictionary>
   <assetType>ASSET_TYPE_DRAWABLE</assetType>
   <assetName>${name}</assetName>
   <extensions />
  </Item>`;
  }).join('\n');
  return `<?xml version="1.0" encoding="UTF-8"?>
<CMapTypes>
 <extensions />
 <archetypes>
${items}
 </archetypes>
 <name>scratch_lottery</name>
 <dependencies />
 <compositeEntityTypes />
</CMapTypes>
`;
}

const models = [
  { name: 'scratch_lottery_counter', m: counter() },
  { name: 'scratch_lottery_stand', m: stand() },
];
fs.mkdirSync(out, { recursive: true });
for (const { name, m } of models) {
  fs.writeFileSync(path.join(out, name + '.ydr.xml'), ydrXml(name, m));
  const b = m.bounds();
  console.log(`${name}: ${m.v.length} verts, ${m.i.length / 3} tris, size ${sub(b.mx, b.mn).map(f).join(' x ')}`);
}
fs.writeFileSync(path.join(out, 'scratch_lottery.ytyp.xml'), ytypXml(models));

// ---------------------------------------------------------------- browser preview (CSS 3D, no game needed)
const COL = { body: '#1d1f24', red: '#a3162e', metal: '#8c9096', black: '#08090a' };
const K = 420; // pixels per metre
const css = (p) => [-p[0] * K, -p[2] * K, p[1] * K]; // GTA is right-handed, CSS is left-handed
function previewHtml() {
  const blocks = models.map(({ name, m }) => {
    const divs = m.faces.map(({ q, region }) => {
      const [tl, bl, br, tr] = q.map(css);
      const [rx, ry, rw, rh] = R[region];
      const tex = rw > 16;
      const w = tex ? rw : 100, h = tex ? rh : 100, s = tex ? 1 : 2;
      const ex = sub(tr, tl).map((c) => c * s / w), ey = sub(bl, tl).map((c) => c * s / h);
      const ez = norm(cross(ex, ey));
      const lit = 0.55 + 0.45 * Math.max(0, dot(ez, norm([0.35, -0.45, 0.82])));
      const mat = [ex[0], ex[1], ex[2], 0, ey[0], ey[1], ey[2], 0, ez[0], ez[1], ez[2], 0, tl[0], tl[1], tl[2], 1].map((c) => +c.toFixed(5)).join(',');
      let style = `width:${w}px;height:${h}px;transform:matrix3d(${mat});filter:brightness(${(tex ? 0.75 + lit * 0.3 : lit * 1.6).toFixed(2)});`;
      if (tex) style += `background:url(atlas.png) -${rx}px -${ry}px;`;
      else {
        // general quad: br = tl + a*(tr-tl) + b*(bl-tl), solved in the face plane
        const e1 = sub(tr, tl), e2 = sub(bl, tl), d = sub(br, tl);
        const g11 = dot(e1, e1), g12 = dot(e1, e2), g22 = dot(e2, e2), det = g11 * g22 - g12 * g12;
        const a = (dot(d, e1) * g22 - dot(d, e2) * g12) / det, b = (dot(d, e2) * g11 - dot(d, e1) * g12) / det;
        style += `background:${COL[region]};clip-path:polygon(0 0,50% 0,${(a * 50).toFixed(2)}% ${(b * 50).toFixed(2)}%,0 50%);`;
      }
      return `<div class="f" style="${style}"></div>`;
    }).join('\n');
    const b = m.bounds();
    return `<div class="stage"><div class="lbl">${name}</div><div class="obj" style="top:${Math.round(b.mx[2] * K + 60)}px">${divs}</div></div>`;
  }).join('\n');
  return `<!DOCTYPE html><html><head><meta charset="utf-8"><title>Dispenser model preview</title><style>
html,body{margin:0;height:100%;background:#6f7682;overflow:hidden;font-family:Arial,sans-serif;user-select:none}
#row{display:flex;justify-content:center;gap:40px;height:100%}
.stage{position:relative;width:520px;height:100%;perspective:1800px;perspective-origin:50% 35%}
.obj{position:absolute;left:50%;transform-style:preserve-3d}
.f{position:absolute;left:0;top:0;transform-origin:0 0;backface-visibility:hidden}
.lbl{position:absolute;left:0;right:0;top:12px;text-align:center;color:#fff;font-size:15px}
#hint{position:absolute;left:0;right:0;bottom:10px;text-align:center;color:#e6e6e6;font-size:13px}
</style></head><body><div id="row">
${blocks}
</div><div id="hint">Drag to rotate</div><script>
var q=new URLSearchParams(location.search),ry=+(q.get('ry')||-28),rx=+(q.get('rx')||-12),d=null;
function ap(){document.querySelectorAll('.obj').forEach(function(o){o.style.transform='rotateX('+rx+'deg) rotateY('+ry+'deg)'})}
ap();
addEventListener('mousedown',function(e){d=[e.clientX,e.clientY]});
addEventListener('mouseup',function(){d=null});
addEventListener('mousemove',function(e){if(!d)return;ry+=(e.clientX-d[0])*0.5;rx=Math.max(-80,Math.min(80,rx-(e.clientY-d[1])*0.5));d=[e.clientX,e.clientY];ap()});
</script></body></html>
`;
}
fs.writeFileSync(path.join(out, 'preview.html'), previewHtml());