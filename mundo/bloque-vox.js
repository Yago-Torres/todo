  // ---------- colores (solarpunk cálido; se ajustarán al tema general) ----------
  const PAL = {
    cesped: 0x7a9a4a, cesped2: 0x8fb055, tierra: 0xb07a52, tierra2: 0x8e5d3d, piedra: 0xcbbda5, piedra2: 0xab9b82,
    hoja: 0x6f9a3e, hoja2: 0x88b04b, tronco: 0x7a5a3e, madera: 0xb08458, madera2: 0x8f6643, terracota: 0xc8734a, terracota2: 0xa85a38,
    cristal: 0xd5ebe5, agua: 0x5fa8c0, agua2: 0x8cc8d8, lona: 0xf1e7d3, lona2: 0xd8c4a0, panel: 0x34566a, metal: 0xece6da, metal2: 0xc9c3b6,
    fruto: 0xe8794a, flor: 0xf2c14e, flor2: 0xe88a6a, nieve: 0xf8f8f5, ocre: 0xd39a3a, rojizo: 0xb9562f, amarillo: 0xe2c25a,
    rosa: 0xf1b6c3, hojaInv: 0x66714d, hojaInv2: 0x58633f, cuerda: 0x8a7356, nube: 0xffffff, pajaro: 0x33332f,
    arena: 0xe6cf9f, coral: 0xef8a7a, coral2: 0xf2b14e, coral3: 0xb07cc6, alga: 0x4f8a5a, alga2: 0x6aa56a, blanqueado: 0xf2ede4,
    perla: 0xf6f3ec, concha: 0xd9a99c, vidrio: 0xdff1ee, aguaT: 0x7cc4d8, cal: 0xf2ece0, puerta: 0x3f6f9a, rocaOs: 0x6d5f55, cuarzo: 0xe9e2ec,
    cristal_v: 0x7fc28a, cristal_a: 0xf0b54a, cristal_c: 0xef7f6a, cristal_b: 0x6fb4d9, opaco: 0xa19e98, seco: 0xb39255, seco2: 0x8f7040, pez: 0xf2a14e,
  };
  const COL = {}; Object.entries(PAL).forEach(([k, h]) => { COL[k] = new THREE.Color(h).convertSRGBToLinear(); });
  const TRANS = new Set(["vidrio", "aguaT"]);
  const mats = {};
  const mat = k => mats[k] || (mats[k] = new THREE.MeshStandardMaterial({color: COL[k], roughness: 1, metalness: 0}));

  function pieza(f) {
    if (!f) return new THREE.BoxGeometry(1, 1, 1);
    const g = new THREE.BoxGeometry(1, 1, 1, 6, 6, 6), p = g.attributes.position, n = g.attributes.normal;
    const nodos = [0, .5 - f, .5 - f / 2, .5], lim = .5 - f;
    for (let a = 0; a < p.count; a++) {
      const q = [p.getX(a), p.getY(a), p.getZ(a)].map(u => Math.sign(u) * nodos[Math.round(Math.abs(u) * 6)]);
      const c = q.map(u => Math.max(-lim, Math.min(lim, u))), o = q.map((u, i) => u - c[i]);
      const L = Math.hypot(...o) || 1, nn = o.map(u => u / L);
      p.setXYZ(a, c[0] + nn[0] * f, c[1] + nn[1] * f, c[2] + nn[2] * f); n.setXYZ(a, ...nn);
    }
    return g;
  }
  const GEO_DURO = pieza(0), GEO_SUAVE = pieza(.16);
  // un puñado de cubos en una sola malla (para lo que se mueve: la noria y sus cabinas)
  function mallaVox(lista, blando) {
    const im = new THREE.InstancedMesh(blando ? GEO_SUAVE : GEO_DURO, new THREE.MeshStandardMaterial({color: 0xffffff, roughness: 1}), Math.max(1, lista.length));
    const o = new THREE.Object3D();
    lista.forEach(([x, y, z, c], i) => { o.position.set(x, y, z); o.updateMatrix(); im.setMatrixAt(i, o.matrix); im.setColorAt(i, COL[c]); });
    im.count = lista.length; im.castShadow = im.receiveShadow = true; return im;
  }

  // ---------- el constructor ----------
  const K = (x, y, z) => ((x + 128) * 256 + (y + 128)) * 256 + (z + 128);
  // la paleta final del mundo («Tierra rica»): cálida y terrosa. Ocres y tejas más fuertes, verdes hacia el oliva y más
  // oscuros, blancos de cal tostada y los negros de la app. Se aplica una sola vez, en el primer Constructor, con todos los
  // colores de la página ya puestos.
  let afinada = false;
  function afina() {
    afinada = true;
    const hsl = {}, c = new THREE.Color(), OLIVA = 72 / 360, TIERRA = 28 / 360, VERDES = /^(cesped|hoja|alga)/, BLANCOS = /^(cal|nieve|hormigon|marmol|lona|crema|vidrio)$/;
    for (const k in COL) {
      c.copy(COL[k]).convertLinearToSRGB(); c.getHSL(hsl); let {h, s, l} = hsl;
      if (/^(oscuro|grafito)$/.test(k)) { l = Math.min(l, .08); s *= .15; }
      else if (VERDES.test(k)) { h += (OLIVA - h) * .7; s = Math.min(.7, s * 1.1); l *= .78; }
      else if (BLANCOS.test(k)) { h = 38 / 360; s = .35; l = Math.min(l, .9); }
      else { h += (TIERRA - h) * .18; s = Math.min(1, s * 1.25); l *= .9; }
      COL[k].setHSL(h, s, l).convertSRGBToLinear();
    }
    for (const k in mats) mats[k].color.copy(COL[k]);
  }
  function Constructor() {
    if (!afinada) afina();
    const m = new Map(), extras = [];
    const col = (c, x, y, z) => typeof c === "function" ? c(x, y, z) : c;
    const P = {
      m, extras, mod: null,
      put(x, y, z, c, ent = false) { x = Math.round(x); y = Math.round(y); z = Math.round(z); const k = col(c, x, y, z); if (k) m.set(K(x, y, z), {x, y, z, c: k, ent, mod: P.mod}); },
      extra(e) { extras.push({...e, mod: P.mod}); },
      vacio: (x, y, z) => !m.has(K(Math.round(x), Math.round(y), Math.round(z))),
      caja(x0, y0, z0, x1, y1, z1, c, ent) { for (let x = x0; x <= x1; x++) for (let y = y0; y <= y1; y++) for (let z = z0; z <= z1; z++) P.put(x, y, z, c, ent); },
      bola(cx, cy, cz, rx, ry, rz, c, ent, ruido = .14) {
        for (let x = Math.floor(cx - rx); x <= Math.ceil(cx + rx); x++) for (let y = Math.floor(cy - ry); y <= Math.ceil(cy + ry); y++) for (let z = Math.floor(cz - rz); z <= Math.ceil(cz + rz); z++) {
          const d = ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 + ((z - cz) / rz) ** 2;
          if (d < 1 + ruido * (hash(x, y, z, 5) - .5)) P.put(x, y, z, c, ent);
        }
      },
      cil(cx, cz, y0, y1, r, c, ent) {
        for (let x = Math.floor(cx - r); x <= Math.ceil(cx + r); x++) for (let z = Math.floor(cz - r); z <= Math.ceil(cz + r); z++)
          if (Math.hypot(x - cx, z - cz) <= r) for (let y = y0; y <= y1; y++) P.put(x, y, z, c, ent);
      },
      cuelga(x, y, z, n, c = "hoja") { for (let i = 0; i < n; i++) { if (!P.vacio(x, y - i, z)) break; P.put(x, y - i, z, i === n - 1 && n > 3 && hash(x, z, 8) < .5 ? "flor2" : c); } },
      linea(a, b, c, ent) { const n = Math.ceil(Math.max(...a.map((v, i) => Math.abs(b[i] - v)))) || 1; for (let i = 0; i <= n; i++) P.put(...a.map((v, j) => v + (b[j] - v) * i / n), c, ent); },
    };
    return P;
  }
  const hojaFn = s => (x, y, z) => hash(x, y, z, 4 + s) < .4 ? "hoja2" : "hoja";
  const piedraFn = (x, y, z) => hash(x, y, z, 9) < .35 ? "piedra2" : "piedra";
  function roca(P, rx, rz, hondo, g, s = 0) {
    const borde = [];
    for (let x = -rx - 2; x <= rx + 2; x++) for (let z = -rz - 2; z <= rz + 2; z++) {
      const t = Math.atan2(z / rz, x / rx), d = Math.hypot(x / rx, z / rz);
      const R = 1 + .08 * Math.sin(3 * t + s) + .05 * Math.sin(5 * t + 2 + s);
      if (d > R) continue;
      const fondo = -Math.round(1 + hondo * Math.pow(Math.max(0, 1 - d / R), .7) + hash(x, z, s) * 1.6);
      const verde = hash(x, z, 7 + s) < .2 + .8 * g;
      for (let y = fondo; y <= 0; y++)
        P.put(x, y, z, y === 0 ? (verde ? (hash(x, z, 3) < .5 ? "cesped" : "cesped2") : "tierra") : y >= -2 ? "tierra" : piedraFn(x, y, z));
      if (d > R - 1.3 / Math.min(rx, rz)) borde.push([x, z]);
    }
    return borde;
  }
  function enredaderas(P, borde, g, largo = 7, s = 0) {
    borde.forEach(([x, z]) => {
      if (hash(x, z, 20 + s) > .4) return;
      const L = Math.hypot(x, z) || 1, ox = Math.round(x / L), oz = Math.round(z / L);
      P.cuelga(x + ox, 0, z + oz, Math.round(hash(x, z, 21 + s) * largo * g + (g > .2 ? 1 : 0)));
    });
  }
  function cascada(P, x, y, z, largo, c = "agua") {
    for (let i = 0; i < largo; i++) if (P.vacio(x, y - i, z)) P.put(x, y - i, z, c === "agua" ? (i % 3 ? "agua" : "agua2") : c);
    P.extra({tipo: "gotas", x, y, z, largo: largo + 2, c: c === "agua" ? "agua2" : c});
  }
  function flores(P, n, rmin, rmax, y = 1, s = 0) {
    for (let i = 0; i < n; i++) {
      const a = hash(i, 1, s) * 6.283, d = rmin + hash(i, 2, s) * (rmax - rmin), x = Math.round(Math.cos(a) * d), z = Math.round(Math.sin(a) * d);
      if (P.vacio(x, y, z) && !P.vacio(x, y - 1, z)) P.put(x, y, z, i % 2 ? "flor" : "flor2");
    }
  }
  function casita(P, x, y, z, ent = true, pared = "terracota") {
    P.caja(x - 1, y, z - 1, x + 1, y + 2, z + 1, pared, ent);
    P.caja(x - 2, y + 3, z - 1, x + 2, y + 3, z + 1, "terracota2", ent); P.caja(x - 1, y + 4, z - 1, x + 1, y + 4, z + 1, "terracota2", ent); P.caja(x, y + 5, z - 1, x, y + 5, z + 1, "terracota2", ent);
    P.put(x, y, z + 1, pared === "cal" ? "puerta" : "madera2", ent); P.put(x, y + 1, z + 1, pared === "cal" ? "puerta" : "madera2", ent);
  }

  // ---------- generadores: G = crecimiento por sección (0..1), G.m = media; V = vitalidad (1 = sano) ----------
  const GEN = {
    reloj(P, G) {
      P.caja(-5, 0, -5, 5, 0, 5, "madera");
      for (let i = -5; i <= 5; i++) { P.put(i, 19, -5, "madera"); P.put(i, 19, 5, "madera"); P.put(-5, 19, i, "madera"); P.put(5, 19, i, "madera"); }   // arriba solo el marco: se ve la arena
      for (const [x, z] of [[-5, -5], [5, -5], [-5, 5], [5, 5]]) P.caja(x, 1, z, x, 18, z, "madera2");
      const rr = y => 1.1 + 3.4 * Math.sin(Math.PI * Math.min(9.5, y <= 9 ? y : 19 - y) / 9.5);
      const arenaTop = 10 + Math.round(7 * (1 - G.m));
      for (let y = 1; y <= 18; y++) for (let x = -5; x <= 5; x++) for (let z = -5; z <= 5; z++) {
        const d = Math.hypot(x, z), r = rr(y);
        if (Math.abs(d - r) < .55) P.put(x, y, z, "vidrio");
        else if (d < r - .5) {
          if (y <= 2) P.put(x, y, z, y === 2 ? (hash(x, z, 1) < .3 + .7 * G.m ? "cesped" : "tierra") : "tierra");
          if (y >= 10 && y <= arenaTop) P.put(x, y, z, "arena");
        }
      }
      if (G.m < .98) P.extra({tipo: "gotas", x: 0, y: 9.5, z: 0, largo: 7, c: "arena"});
      P.mod = "sal"; const th = 3 + Math.round(3 * G.sal); P.caja(1, 3, 0, 1, th, 0, "tronco");
      const rc = .8 + 1.6 * G.sal; P.bola(1, th + rc * .4, 0, rc, rc * .7, rc, hojaFn(0));
      P.mod = "din"; const pr = .6 + 1.3 * G.din;
      for (let x = -4; x <= 0; x++) for (let z = -1; z <= 4; z++) if (Math.hypot(x + 1.8, z - 1.6) <= pr && !P.vacio(x, 2, z)) P.put(x, 2, z, "agua");
      P.mod = "hab"; flores(P, Math.round(14 * G.hab), 1.5, 3.4, 3, 3);
      for (const [x, z] of [[-5, -5], [5, -5], [-5, 5], [5, 5]]) { const L = Math.round(2 + 14 * G.hab * (.5 + hash(x, z, 2) * .5)); for (let y = 1; y <= L; y++) P.put(x + Math.sign(x), y, z + (y % 3 === 0 ? 0 : Math.sign(z) * (hash(x, y, z) < .5 ? 1 : 0)), y === L && L > 5 ? "flor" : hojaFn(1)); }
      P.mod = "ent"; const pasos = Math.round(44 * G.ent);
      for (let i = 0; i < pasos; i++) { const a = i * .42, y = 1 + i * .4; P.put(Math.cos(a) * 7.2, y, Math.sin(a) * 7.2, "madera", true); }
    },
    arrecife(P, G) {
      const R = 8;
      for (let x = -9; x <= 9; x++) for (let y = -9; y <= 9; y++) for (let z = -9; z <= 9; z++) {
        const d = Math.hypot(x, y, z);
        if (d > R - .6 && d <= R + .4) P.put(x, y, z, "aguaT");
        else if (d <= R - .6 && y < -4 + Math.round(Math.sin(x * .7) * Math.cos(z * .6) * 1.2)) P.put(x, y, z, "arena");
      }
      const suelo = (x, z) => { for (let y = 2; y > -9; y--) { const o = P.m.get(K(x, y, z)); if (o && o.c === "arena") return y; } return -5; };
      P.mod = "hab";
      const nc = Math.round(2 + 9 * G.hab), cc = ["coral", "coral2", "coral3"];
      for (let i = 0; i < nc; i++) {
        const a = hash(i, 1, 9) * 6.28, d = 1.5 + hash(i, 2, 9) * 4, x = Math.round(Math.cos(a) * d), z = Math.round(Math.sin(a) * d), y0 = suelo(x, z) + 1, c = cc[i % 3];
        const h = 1 + Math.round(4 * G.hab * (.4 + hash(i, 3, 9) * .6));
        for (let y = 0; y < h; y++) { P.put(x, y0 + y, z, c); if (y > 0 && hash(i, y, 10) < .5) { const s = hash(i, y, 11) < .5 ? 1 : -1; P.put(x + s, y0 + y, z, c); P.put(x + s, y0 + y + 1, z, c); } }
      }
      P.mod = "sal";
      for (let i = 0; i < 7; i++) {
        const a = hash(i, 4, 9) * 6.28 + 1, d = 2 + hash(i, 5, 9) * 4, x = Math.round(Math.cos(a) * d), z = Math.round(Math.sin(a) * d), y0 = suelo(x, z) + 1;
        const h = Math.round((2 + 8 * G.sal) * (.5 + hash(i, 6, 9) * .5));
        for (let y = 0; y < h; y++) if (Math.hypot(x, y0 + y, z) < R - 1.2) P.put(x + (y % 4 === 3 ? 1 : 0), y0 + y, z, y % 2 ? "alga" : "alga2");
      }
      P.mod = "din";
      [[-3, 3], [3, 2], [0, -4]].forEach(([x, z], i) => {
        if (G.din < i * .3) return;
        const y0 = suelo(x, z) + 1; P.caja(x - 1, y0, z, x + 1, y0, z + 1, "concha"); P.caja(x - 1, y0 + 1, z + 1, x + 1, y0 + 1, z + 1, "concha");
        if (G.din > i * .3 + .15) P.put(x, y0 + 1, z, "perla");
      });
      P.mod = "ent"; P.extra({tipo: "peces", n: Math.round(1 + 7 * G.ent), r: 4.5});
      P.mod = null; P.extra({tipo: "burbujas", x: 2, y: -3, z: -1, largo: 9});
    },
    estacion(P, G) {
      P.cil(0, 0, -4, 4, 2, "metal"); P.cil(0, 0, -4, -4, 2.4, "metal2"); P.cil(0, 0, 4, 4, 2.4, "metal2");
      const seg = 4 + Math.round(12 * G.m);
      for (let s = 0; s < seg; s++) for (let a = s * Math.PI / 8; a < (s + 1) * Math.PI / 8; a += .04) for (let rr = 8; rr <= 10; rr++) for (let y = -1; y <= 0; y++)
        P.put(Math.cos(a) * rr, y, Math.sin(a) * rr, (s + y) % 2 ? "metal" : "metal2");
      for (let k = 0; k < 4; k++) { const a = k * Math.PI / 2 + Math.PI / 16; P.linea([Math.cos(a) * 2, 0, Math.sin(a) * 2], [Math.cos(a) * 8, 0, Math.sin(a) * 8], "metal2"); }
      P.mod = "hab";
      const pods = Math.min(Math.floor(seg / 2), Math.round(8 * G.hab));
      for (let i = 0; i < pods; i++) {
        const a = (i * 2 + .5) * Math.PI / 8, cx = Math.round(Math.cos(a) * 9), cz = Math.round(Math.sin(a) * 9);
        P.caja(cx - 1, 1, cz - 1, cx + 1, 1, cz + 1, "terracota", true);
        for (let x = -1; x <= 1; x++) for (let z = -1; z <= 1; z++) { P.put(cx + x, 3, cz + z, "vidrio"); if (x || z) P.put(cx + x, 2, cz + z, "vidrio"); }
        P.put(cx, 2, cz, hojaFn(i));
      }
      P.mod = "din";
      const L = Math.round(2 + 9 * G.din);
      for (const s of [-1, 1]) for (let i = 3; i <= 3 + L; i++) { P.put(s * i, -3, 0, "metal"); if (i > 3) for (const z of [-2, -1, 1, 2]) P.put(s * i, -3, z, "panel", true); }
      P.mod = "sal";
      for (let x = -3; x <= 3; x++) for (let y = 0; y <= 3; y++) for (let z = -3; z <= 3; z++) { const d = Math.hypot(x, y, z); if (d > 2.4 && d <= 3.4) P.put(x, y + 5, z, "vidrio"); }
      const th = 5 + Math.round(1.5 * G.sal); P.caja(0, 5, 0, 0, th, 0, "tronco"); const rc = .6 + 1.4 * G.sal; P.bola(0, th + rc * .3, 0, rc, rc * .7, rc, hojaFn(2));
      P.mod = "ent"; P.caja(0, -5 - Math.round(1 + 4 * G.ent), 0, 0, -5, 0, "metal2", true);
      if (G.ent > .1) P.extra({tipo: "nave", r: 12, y: 2, n: G.ent > .6 ? 2 : 1});
    },
    pueblo(P, G) {
      const rad = y => (y < 0 ? 2.6 + (y + 13) / 13 * 2.6 : 5.2 - y * .06);
      for (let y = -13; y <= 10; y++) { const r = rad(y); for (let x = -7; x <= 7; x++) for (let z = -7; z <= 7; z++) { const t = Math.atan2(z, x); if (Math.hypot(x, z) <= r + .5 * Math.sin(t * 3 + y * .4)) P.put(x, y, z, y === 10 ? (hash(x, z, 2) < .3 + .7 * G.m ? "cesped" : "tierra") : piedraFn(x, y, z)); } }
      const sitio = (a, y, extra = 1.6) => { const r = rad(y) + extra; return [Math.round(Math.cos(a) * r), y, Math.round(Math.sin(a) * r)]; };
      P.mod = "hab";
      const casas = [[.5, 6], [2.1, 3], [3.8, 5], [5.2, 1], [1.2, -2], [2.9, -4], [4.6, -1], [.2, 1]];
      casas.slice(0, 1 + Math.round(7 * G.hab)).forEach(([a, y]) => { const [x, , z] = sitio(a, y, 2); P.caja(x - 2, y - 1, z - 2, x + 2, y - 1, z + 2, "piedra2"); casita(P, x, y, z, true, "cal"); });
      P.mod = "din";
      [[1.5, 8], [4.3, 3.5], [3.3, -1.5]].forEach(([a, y0], i) => {
        if (G.din < i * .3) return;
        const y = Math.round(y0), [x, , z] = sitio(a, y, 1.2); P.caja(x - 1, y - 1, z - 1, x + 1, y - 1, z + 1, "piedra2"); P.caja(x - 1, y, z - 1, x + 1, y, z + 1, "tierra");
        for (let dx = -1; dx <= 1; dx++) for (let dz = -1; dz <= 1; dz++) if (hash(x + dx, z + dz, i) < .3 + .6 * G.din) P.put(x + dx, y + 1, z + dz, hash(dx, dz, i + 4) < .2 && G.din > .5 ? "fruto" : "hoja2");
      });
      if (G.din > .5) { P.cil(-2, -2, 11, 12, 1.2, "piedra2"); P.put(-2, 12, -2, "agua"); const [x, , z] = sitio(3.6, 10, .6); cascada(P, x, 10, z, 6 + Math.round(10 * G.din)); }
      P.mod = "ent";
      const pasos = Math.round(70 * G.ent);
      for (let i = 0; i < pasos; i++) { const a = -i * .32, y = Math.round(-9 + i * .28); const [x, yy, z] = sitio(a, y, .9); if (P.vacio(x, yy, z)) P.put(x, yy, z, "madera", true); }
      P.mod = "sal";
      [[2, 3], [-3, 1], [1, -3]].forEach(([x, z], i) => { if (G.sal < i * .25) return; const h = 11 + Math.round(2 + 3 * G.sal); P.caja(x, 11, z, x, h, z, "tronco"); const r = 1 + 1.8 * G.sal; P.bola(x, h + r * .4, z, r, r * .75, r, hojaFn(i)); });
      for (const v of [...P.m.values()]) if (v.c === "piedra2" && v.mod && P.vacio(v.x, v.y - 1, v.z) && hash(v.x, v.y, v.z, 40) < .45) P.cuelga(v.x, v.y - 1, v.z, Math.round(hash(v.x, v.z, 41) * 6 * G.sal));
    },
    noria(P, G, V) {
      roca(P, 6, 4, 5, G.m, 8);
      for (const z of [-2, 2]) { P.linea([-5, 1, z], [0, 10, z], "madera2"); P.linea([5, 1, z], [0, 10, z], "madera2"); }
      P.caja(0, 10, -2, 0, 10, 2, "metal");
      P.mod = "din";
      const ht = 3 + Math.round(9 * G.din);
      P.cil(-5, 3, 1, ht, 1.2, "madera", true); P.put(-5, ht, 3, "agua", true);
      if (G.din > .2) { P.linea([-5, ht + 1, 3], [-9, ht + 1, 0], "madera2"); cascada(P, -9, ht, 0, ht - 2); }
      P.mod = "ent";
      P.extra({tipo: "rueda", r: 8, cy: 10, n: 2 + Math.round(6 * G.hab), plantas: G.sal, seco: 1 - V.sal, vel: (.12 + .45 * G.ent) * V.ent * (G.din > .2 && V.din > .5 ? 1 : .4)});
      P.mod = "hab"; flores(P, Math.round(16 * G.hab), 2, 6, 1, 8);
    },
    geoda(P, G) {
      const R = 8;
      for (let x = -9; x <= 9; x++) for (let y = -9; y <= 4; y++) for (let z = -9; z <= 9; z++) {
        const d = Math.hypot(x, y, z), tope = 2 + Math.round(Math.sin(Math.atan2(z, x) * 3) * 1.2 + hash(x, z, 1));
        if (d > R || d < 5.6 || y > tope) continue;
        P.put(x, y, z, d > 6.8 ? (y === tope && hash(x, z, 2) < .25 + .6 * G.m ? "cesped" : "rocaOs") : "cuarzo");
      }
      [["hab", .4, "cristal_v"], ["din", 2.0, "cristal_a"], ["ent", 3.6, "cristal_c"], ["sal", 5.2, "cristal_b"]].forEach(([k, a0, c]) => {
        P.mod = k; const g = G[k], n = 1 + Math.round(4 * g);
        for (let i = 0; i < n; i++) {
          const a = a0 + (hash(i, 1, a0) - .5) * 1.1, b = [Math.cos(a) * 3.6, -3.5 + hash(i, 2, a0) * 2, Math.sin(a) * 3.6];
          const dir = [-Math.cos(a) * .35 + (hash(i, 3, a0) - .5) * .4, 1, -Math.sin(a) * .35 + (hash(i, 4, a0) - .5) * .4], L = 1.5 + (2 + 6 * g) * (.5 + hash(i, 5, a0) * .5);
          const nd = Math.hypot(...dir);
          for (let s = 0; s <= L; s += .5) { const p = b.map((v, j) => v + dir[j] / nd * s), w = s < L - 1.2 ? .75 : 0; P.put(p[0], p[1], p[2], c); if (w) { P.put(p[0] + w, p[1], p[2], c); P.put(p[0], p[1], p[2] + w, c); } }
        }
      });
    },
    isla(P, G) {
      const borde = roca(P, 10, 10, 9, G.m);
      P.mod = "sal"; const th = 2 + Math.round(8 * G.sal), tx = 3, tz = -2, rc = 1.4 + 4 * G.sal;
      P.cil(tx, tz, 1, th, G.sal > .5 ? 1.1 : .5, "tronco");
      P.bola(tx, th + rc * .45, tz, rc, rc * .8, rc, hojaFn(0));
      if (G.sal > .45) P.bola(tx - rc * .8, th - .5, tz + rc * .5, rc * .6, rc * .5, rc * .6, hojaFn(1));
      P.mod = "hab";
      const filas = 1 + Math.round(3 * G.hab);
      for (let f = 0; f < filas; f++) for (let i = 0; i < 5; i++) {
        const x = -7 + i, z = 1 + f * 2; P.put(x, 0, z, "tierra2");
        const h = 1 + Math.round(2 * G.hab * hash(x, z, 9) + G.hab);
        for (let y = 1; y <= h; y++) P.put(x, y, z, "hoja2");
        if (G.hab > .5 && hash(x, z, 10) < .5) P.put(x, h + 1, z, "fruto");
      }
      flores(P, Math.round(30 * G.hab), 2, 8);
      P.mod = "din"; const pr = 1.2 + 2 * G.din, px = -2, pz = -6;
      for (let x = Math.floor(px - pr); x <= px + pr; x++) for (let z = Math.floor(pz - pr); z <= pz + pr; z++) if (Math.hypot(x - px, z - pz) <= pr && !P.vacio(x, 0, z)) P.put(x, 0, z, "agua");
      if (G.din > .3) { let z = pz; while (!P.vacio(px, 0, z - 1)) { z--; P.put(px, 0, z, "agua"); } cascada(P, px, 0, z - 1, 4 + Math.round(10 * G.din)); }
      P.mod = "ent";
      if (G.ent > .05) { const h = 3 + Math.round(5 * G.ent); P.caja(6, 1, 5, 7, h, 6, "terracota", true); P.caja(6, h + 1, 5, 7, h + 1, 6, "terracota2", true); P.extra({tipo: "aspas", x: 6.5, y: h, z: 7.2, r: 2 + 2.2 * G.ent, n: 4, c: "lona"}); }
      P.mod = null; enredaderas(P, borde, G.m);
    },
    torre(P, G) {
      const borde = roca(P, 6, 6, 7, G.m, 2);
      const pisos = 1 + Math.min(4, Math.floor(G.m * 5)), H = 5;
      for (let p = 0; p < pisos; p++) {
        const y0 = 1 + p * H; P.mod = null;
        P.caja(-3, y0, -3, 3, y0, 3, "terracota2");
        for (const [cx, cz] of [[-3, -3], [3, -3], [-3, 3], [3, 3]]) P.caja(cx, y0 + 1, cz, cx, y0 + H - 1, cz, "terracota");
        for (let i = -2; i <= 2; i++) for (let y = y0 + 1; y <= y0 + H - 2; y++) { P.put(-3, y, i, "cristal"); P.put(i, y, -3, "cristal"); }
        P.caja(-2, y0 + 1, -2, 2, y0 + 1, 2, "tierra");
        P.mod = "hab";
        for (let x = -2; x <= 2; x++) for (let z = -2; z <= 2; z++) {
          if (hash(x, z, p) > .25 + .6 * G.hab) continue;
          const h = 1 + Math.round(hash(x, z, p + 3) * 2 * G.hab);
          for (let y = 1; y <= h; y++) P.put(x, y0 + 1 + y, z, hojaFn(p));
          if (G.hab > .55 && hash(x, z, p + 6) < .3) P.put(x, y0 + 2 + h, z, "fruto");
        }
        P.mod = "sal";
        for (let i = -3; i <= 3; i++) {
          if (hash(i, p, 5) < .5) P.cuelga(4, y0, i, Math.round(hash(i, p, 6) * 5 * G.sal) + 1);
          if (hash(i, p, 7) < .5) P.cuelga(i, y0, 4, Math.round(hash(i, p, 8) * 5 * G.sal) + 1);
        }
      }
      P.mod = null; const top = 1 + pisos * H;
      P.caja(-3, top, -3, 3, top, 3, "terracota2"); P.caja(-2, top + 1, -2, 2, top + 1, 2, "terracota"); P.caja(-1, top + 2, -1, 1, top + 2, 1, "terracota");
      P.mod = "ent";
      if (G.ent > .1) { P.caja(0, top + 3, 0, 0, top + 6, 0, "metal", true); P.extra({tipo: "aspas", x: 0, y: top + 6, z: 1.1, r: 2.4 + G.ent, n: 3, c: "metal", vel: 1.6}); }
      P.mod = "din"; const yt = pisos > 1 ? 7 : 2;
      if (G.din > .05) {
        P.cil(5, 0, yt, yt + 2, 1.2, "madera", true); P.cil(5, 0, yt + 3, yt + 3, 1.2, "madera2", true);
        if (G.din > .25) { P.put(5, yt + 2, 0, "agua", true); cascada(P, 6, yt + 1, 1, yt + 1); }
      }
      P.mod = "sal";
      if (G.sal > .6) { const dy = top - 1; P.bola(10, dy, -4, 4, 1.7, 1.7, (x, y, z) => x % 3 === 0 ? "lona2" : "lona", true, 0); P.caja(9, dy - 3, -4, 11, dy - 3, -4, "madera", true); P.linea([8, dy - 1, -4], [3, dy - 2, -3], "cuerda"); }
      P.mod = null; enredaderas(P, borde, G.m, 5, 2);
    },
    ruina(P, G) {
      const borde = roca(P, 12, 6, 6, G.m * .8, 4);
      for (const px of [-9, -4, 1, 6]) P.caja(px, 1, -1, px + 2, 8, 1, piedraFn);
      P.caja(-10, 9, -1, 11, 10, 1, piedraFn);
      P.caja(-10, 11, -1, 13, 11, -1, piedraFn); P.caja(-10, 11, 1, 13, 11, 1, piedraFn); P.caja(12, 10, -1, 13, 10, 1, piedraFn); P.put(-10, 11, 0, "piedra2");
      for (const v of [...P.m.values()]) if (v.y >= 9 && hash(v.x, v.y, v.z, 30) < .06) P.m.delete(K(v.x, v.y, v.z));
      P.mod = "din"; if (G.din > .3) { for (let x = -9; x <= 13; x++) P.put(x, 11, 0, "agua"); cascada(P, 14, 11, 0, 6 + Math.round(13 * G.din)); }
      P.mod = "ent"; if (G.ent > .3) P.extra({tipo: "aspas", x: 14, y: 2, z: 1.6, r: 1.6 + 1.2 * G.ent, n: 8, ancho: .55, c: "madera", vel: G.din > .3 ? .8 : 0});
      P.mod = "hab";
      for (const v of P.m.values()) {
        if (!/piedra/.test(v.c)) continue;
        const arriba = P.vacio(v.x, v.y + 1, v.z);
        if ((arriba && hash(v.x, v.y, v.z, 31) < G.hab * .95) || hash(v.x, v.y, v.z, 32) < G.hab * .28) { v.c = hash(v.x, v.y, v.z, 33) < .5 ? "cesped" : "cesped2"; v.mod = "hab"; }
      }
      for (let x = -10; x <= 11; x++) for (const z of [-1, 0, 1]) if (hash(x, z, 34) < .45) P.cuelga(x, 8, z, Math.round(hash(x, z, 35) * 7 * G.hab));
      flores(P, Math.round(28 * G.hab), 3, 10, 1, 2);
      P.mod = "sal";
      [[-6, 4], [4, -4], [9, 4]].forEach(([x, z], i) => { if (G.sal < .2 + i * .2) return; const k = Math.min(1, (G.sal - .2 - i * .2) / .4); const h = 2 + Math.round(4 * k); P.cil(x, z, 1, h, .4, "tronco"); const r = 1.2 + 1.6 * k; P.bola(x, h + r * .5, z, r, r * .8, r, hojaFn(i)); });
      P.mod = null; enredaderas(P, borde, G.m, 5, 4);
    },
    dirigible(P, G) {
      P.bola(0, 13, 0, 10, 4.2, 4.2, (x, y, z) => Math.abs(x) % 4 === 0 ? "lona2" : "lona", true, 0);
      P.caja(-11, 13, -3, -9, 13, 3, "lona2", true); P.caja(-11, 10, 0, -9, 16, 0, "lona2", true);
      for (let y = 0; y <= 3; y++) for (let x = -7; x <= 7; x++) { const w = Math.round((1 + y * .9) * Math.sqrt(Math.max(0, 1 - (x / 8) ** 2))); for (let z = -w; z <= w; z++) P.put(x, y, z, y === 3 ? "madera" : "madera2"); }
      for (const [x, z] of [[-5, -2], [5, -2], [-5, 2], [5, 2]]) P.caja(x, 4, z, x, 9, z, "cuerda");
      P.mod = "hab"; P.caja(-5, 4, -1, -1, 4, 1, "tierra");
      for (let x = -5; x <= -1; x++) for (let z = -1; z <= 1; z++) { const h = Math.round(hash(x, z, 40) * 2 * G.hab + G.hab * 1.5); for (let y = 1; y <= h; y++) P.put(x, 4 + y, z, hojaFn(2)); if (G.hab > .5 && h && hash(x, z, 41) < .4) P.put(x, 5 + h, z, "fruto"); }
      P.mod = "sal"; if (G.sal > .1) { P.caja(2, 4, -1, 4, 5, 1, "terracota", true); const h = 6 + Math.round(2 * G.sal), r = 1 + 1.8 * G.sal; P.caja(3, 6, 0, 3, h, 0, "tronco"); P.bola(3, h + r * .4, 0, r, r * .75, r, hojaFn(3)); }
      P.mod = "din"; if (G.din > .2) for (const s of [-1, 1]) { P.caja(-2, 3, s * 5, 2, 3, s * 5, "madera2", true); P.caja(-2, 4, s * 6, Math.round(-2 + 5 * G.din), 6, s * 6, "panel", true); }
      P.mod = "ent"; P.caja(-9, 2, 0, -8, 2, 0, "metal", true); P.extra({tipo: "aspas", x: -9.8, y: 2, z: 0, r: 1.4 + 1.2 * G.ent, n: 2, c: "madera", eje: "x", vel: 1 + 7 * G.ent});
      P.mod = null; for (let x = -6; x <= 6; x++) for (const z of [-1, 0, 1]) if (hash(x, z, 42) < .4) P.cuelga(x, -1, z, Math.round(hash(x, z, 43) * 6 * G.m));
    },
    arbol(P, G) {
      const borde = roca(P, 5, 5, 6, G.m, 6);
      const alto = 6 + Math.round(14 * G.m), centro = y => [Math.sin(y * .25) * 1.5, Math.cos(y * .2) * 1];
      for (let y = 1; y <= alto; y++) { const [ox, oz] = centro(y); P.cil(ox, oz, y, y, 2.2 - y / alto * 1.2, "tronco"); }
      for (let a = 0; a < 5; a++) for (let i = 1; i < 5; i++) P.put(Math.cos(a * 1.3) * (1.5 + i), 1, Math.sin(a * 1.3) * (1.5 + i), "tronco");
      [[0.4, .4, "hab"], [2.5, .55, "din"], [4.4, .72, "ent"]].forEach(([ang, yf, k]) => {
        P.mod = k; const g = G[k]; if (g < .08) return;
        const y = Math.round(alto * yf), [cx, cz] = centro(y), largo = 3 + 4 * Math.min(1, g / .5);
        const fin = [cx + Math.cos(ang) * largo, y + 2, cz + Math.sin(ang) * largo];
        P.linea([cx, y, cz], fin, "tronco");
        const [fx, fy, fz] = fin.map(Math.round);
        P.cil(fx, fz, fy, fy, 2.2, "madera", true);
        if (k === "hab") casita(P, fx, fy + 1, fz);
        if (k === "din") { P.cil(fx, fz, fy + 1, fy + 3, 1.2, "madera2", true); P.put(fx, fy + 3, fz, "agua", true); if (g > .4) cascada(P, fx + 2, fy, fz + 1, 5 + Math.round(6 * g)); }
        if (k === "ent") { P.linea([fx - 1, fy + 1, fz], [fx - 1, fy + 4, fz], "madera2", true); P.linea([fx + 1, fy + 1, fz], [fx + 1, fy + 4, fz], "madera2", true); P.linea([fx - 1, fy + 4, fz], [fx + 1, fy + 4, fz], "madera2", true); P.caja(fx, fy + 2, fz, fx, fy + 3, fz, "cuerda"); }
      });
      P.mod = "sal"; const [tx, tz] = centro(alto), rc = 2 + 5 * G.sal;
      P.bola(tx, alto + rc * .4, tz, rc, rc * .7, rc, hojaFn(9));
      P.mod = null; enredaderas(P, borde, G.m, 9, 6);
    },
    planeta(P, G) {
      const R = 7.5, lago = [-.35, .75, -.55], cl = Math.cos(.15 + .55 * G.din), nl = Math.hypot(...lago);
      lago.forEach((v, i) => { lago[i] = v / nl; });
      for (let x = -9; x <= 9; x++) for (let y = -9; y <= 9; y++) for (let z = -9; z <= 9; z++) {
        const d = Math.hypot(x, y, z);
        if (d > R) continue;
        P.mod = null;
        if (d < R - 1.6) { P.put(x, y, z, "tierra2"); continue; }
        const n = [x / d, y / d, z / d], dot = n[0] * lago[0] + n[1] * lago[1] + n[2] * lago[2];
        const mar = Math.sin(x * .6 + 1) * Math.cos(z * .55) + Math.sin(y * .7) * .5 < -.75;
        if (dot > cl) P.mod = "din";
        P.put(x, y, z, dot > cl || mar ? "agua" : hash(x, y, z, 50) < .25 + .75 * G.m ? (hash(x, y, z, 51) < .5 ? "cesped" : "cesped2") : "tierra");
      }
      const sobre = (dir, k) => { const L = Math.hypot(...dir); return dir.map(v => v / L * (R + k)); };
      P.mod = "sal"; const da = [.35, .9, -.25], ta = 1 + Math.round(4 * G.sal);
      for (let k = 0; k <= ta; k++) P.put(...sobre(da, k), "tronco");
      const ca = sobre(da, ta + 1 + G.sal), ra = 1 + 2.2 * G.sal; P.bola(ca[0], ca[1], ca[2], ra, ra, ra, hojaFn(5));
      P.mod = "hab"; if (G.hab > .1) { const c = sobre([-.6, .75, .35], .5).map(Math.round); casita(P, c[0], c[1], c[2]); }
      for (const v of [...P.m.values()]) if (/cesped/.test(v.c) && hash(v.x, v.y, v.z, 52) < .12 * G.hab) { const o = sobre([v.x, v.y, v.z], 1).map(Math.round); if (P.vacio(...o)) P.put(...o, hash(v.x, v.z, 53) < .5 ? "flor" : "flor2"); }
      P.mod = "ent"; if (G.ent > .15) { const dm = [.75, .45, .5], hm = 2 + Math.round(3 * G.ent); for (let k = 0; k <= hm; k++) P.put(...sobre(dm, k), "terracota", true); const tip = sobre(dm, hm + .5); P.extra({tipo: "aspas", x: tip[0] + .3, y: tip[1], z: tip[2] + .9, r: 1.6 + 1.2 * G.ent, n: 4, c: "lona"}); }
      P.mod = null; if (G.m > .6) P.extra({tipo: "luna", r: 12.5});
    },
  };
  const AMBIENTE = {estacion: {nubes: false, pajaros: false}, arrecife: {nubes: true, pajaros: false}};

  // si fallas: lo de esa sección se seca, se blanquea o se enturbia; el agua deja de correr; lo que gira se para
  function marchita(P, V) {
    for (const [q, v] of P.m) {
      if (!v.mod) continue;
      const d = 1 - V[v.mod]; if (d <= .01) continue;
      const h = hash(v.x, v.y, v.z, 90);
      if (/hoja|cesped|alga/.test(v.c)) { if (h < d * 1.1) v.c = h < d * .5 ? "seco2" : "seco"; }
      else if (/^(flor|flor2|fruto|rosa|perla)$/.test(v.c)) { if (h < d * 1.2) P.m.delete(q); }
      else if (/^coral/.test(v.c)) { if (h < d * 1.25) v.c = "blanqueado"; }
      else if (/^cristal_/.test(v.c)) { if (h < d * 1.15) v.c = "opaco"; }
      else if (v.c === "agua" || v.c === "agua2") { if (d > .45 && h < (d - .45) * 2.4) v.c = "tierra2"; }
    }
    P.extras = P.extras.filter(e => !(e.mod && e.tipo === "gotas" && V[e.mod] < .5));
    P.extras.forEach(e => {
      if (!e.mod) return;
      const v = V[e.mod];
      if (e.tipo === "aspas") e.vel = (e.vel ?? 1.2) * Math.max(0, (v - .15) / .85);
      if (e.tipo === "peces") e.n = Math.round(e.n * v);
      if (e.tipo === "nave") e.quieta = v < .5;
    });
  }
  function estacion(P, s) {
    if (s === "verano") return;
    for (const v of P.m.values()) {
      if (TRANS.has(v.c)) continue;
      const arriba = P.vacio(v.x, v.y + 1, v.z), h = hash(v.x, v.y, v.z, 11);
      if (s === "invierno") {
        if (arriba && /cesped|hoja|tierra|piedra|terracota2|madera|flor|seco|rocaOs/.test(v.c) && h < .78) v.c = "nieve";
        else if (/hoja|flor/.test(v.c)) v.c = h < .5 ? "hojaInv" : "hojaInv2";
        else if (/cesped/.test(v.c)) v.c = h < .5 ? "hojaInv" : "cesped";
      } else if (s === "otono") {
        if (/hoja/.test(v.c)) v.c = h < .3 ? "ocre" : h < .55 ? "rojizo" : h < .7 ? "amarillo" : v.c;
        else if (/cesped/.test(v.c) && h < .25) v.c = "ocre";
      } else if (s === "primavera") {
        if (/hoja/.test(v.c) && h < .22) v.c = "rosa";
        else if (/cesped/.test(v.c) && arriba && h < .07) v.c = h < .035 ? "flor" : "rosa";
      }
    }
  }
  // ==== el zorro (generado por monta-zorro-mod.py: no editar aquí) ====
  const ZORRO = (() => {
    const hash = (a, b, c = 0) => { const s = Math.sin(a * 127.1 + b * 311.7 + c * 74.7) * 43758.5453; return s - Math.floor(s); };
    [["oscuro", 0x2f3336], ["oro", 0xe9b949], ["teja", 0xd9773e], ["teja2", 0xb85f2f], ["crema", 0xf6efe2], ["cuero", 0x8a5a36], ["rosa", 0xf2a3a3]].forEach(([k, h]) => { if (!COL[k]) COL[k] = new THREE.Color(h).convertSRGBToLinear(); });
    // ---------- el zorro: piezas de vóxel articuladas ----------
    function V() {
      const L = [], o = {L,
        put(x, y, z, c) { L.push([x, y, z, c]); return o; },
        caja(x0, y0, z0, x1, y1, z1, c) { for (let x = x0; x <= x1; x++) for (let y = y0; y <= y1; y++) for (let z = z0; z <= z1; z++) { const k = typeof c === "function" ? c(x, y, z) : c; if (k) L.push([x, y, z, k]); } return o; },
        bola(cx, cy, cz, rx, ry, rz, c) { for (let x = Math.floor(cx - rx); x <= Math.ceil(cx + rx); x++) for (let y = Math.floor(cy - ry); y <= Math.ceil(cy + ry); y++) for (let z = Math.floor(cz - rz); z <= Math.ceil(cz + rz); z++) if (((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 + ((z - cz) / rz) ** 2 <= 1.05) { const k = typeof c === "function" ? c(x, y, z) : c; if (k) L.push([x, y, z, k]); } return o; },
      };
      return o;
    }
    const malla = (v, padre, sombra = true) => { const m = mallaVox(v.L, false); m.castShadow = sombra; padre.add(m); return m; };
    const NEGRO = new THREE.MeshBasicMaterial({color: 0x15171a}), BLANCO = new THREE.MeshBasicMaterial({color: 0xffffff}), ROSA = new THREE.MeshBasicMaterial({color: 0xf2a3a3, transparent: true, opacity: .85});
    const caja = (sx, sy, sz, mat, x, y, z, padre, rz = 0) => { const m = new THREE.Mesh(new THREE.BoxGeometry(sx, sy, sz), mat); m.position.set(x, y, z); m.rotation.z = rz; padre.add(m); return m; };

    function haceZorro(etapa) {
      const legLen = [3, 4, 4][etapa], atras = [-2, -3, -4][etapa], colaK = [.72, .9, 1.08][etapa];
      const yP = legLen + .5, yC = legLen + 1, yT = legLen + 4;          // cadera, base y lomo del cuerpo
      const raiz = new THREE.Group();
      // el cuerpo gira (para sentarse) sobre la cadera trasera
      const cuerpo = new THREE.Group(); cuerpo.position.set(0, yP, atras); raiz.add(cuerpo);
      const rel = (x, y, z) => [x, y - yP, z - atras];
      const cu = V().caja(-2, yC, atras, 2, yT, 3, (x, y, z) => {
        if (Math.abs(x) === 2 && (y === yC || y === yT) && (z === atras || z === 3)) return null;
        if (Math.abs(x) === 2 && y === yT && (z === atras || z === 3)) return null;
        if (y === yC && Math.abs(x) <= 1 && z > atras) return "crema";
        if (z === 3 && Math.abs(x) <= 1 && y < yT) return "crema";
        return (x + y + z) % 5 === 0 ? "teja2" : "teja";
      });
      cu.caja(-1, yT, 2, 1, yT + 1, 3, (x, y, z) => z === 3 && Math.abs(x) <= 1 ? "crema" : "teja");    // cuello
      if (etapa === 2) {
        cu.caja(-2, yT, 1, 2, yT, 4, (x, y, z) => Math.abs(x) === 2 || z === 1 || z === 4 ? "hoja" : null).caja(2, yT - 2, 4, 2, yT - 1, 4, "hoja2");
        cu.caja(3, yC + 1, -1, 3, yC + 2, 1, "cuero").caja(-2, yT + 1, 0, 2, yT + 1, 0, (x) => Math.abs(x) <= 2 ? "cuero" : null).put(3, yC + 3, 0, "cuero").put(3, yT, 0, "cuero");
      }
      const cuMalla = mallaVox(cu.L.map(([x, y, z, c]) => [...rel(x, y, z), c]), false); cuMalla.castShadow = true; cuerpo.add(cuMalla);
      // las patas: pivote arriba, calcetines oscuros
      const patas = [[-1.5, 2], [1.5, 2], [-1.5, atras + 1], [1.5, atras + 1]].map(([x, z], i) => {
        const g = new THREE.Group(); g.position.set(...rel(x, yP, z)); cuerpo.add(g);
        const v = V(); for (const dx of [-.5, .5]) for (const dz of [-.5, .5]) for (let y = 1; y <= legLen; y++) v.put(dx, -y, dz, y >= legLen - 1 ? "oscuro" : "teja");
        malla(v, g); return {g, delante: i < 2, lado: x < 0 ? -1 : 1};
      });
      // la cabeza, grande y por delante del cuerpo
      const cabeza = new THREE.Group(); cabeza.position.set(...rel(0, yT + 1.5, 3)); cuerpo.add(cabeza);
      const ca = V().caja(-3, 0, -1, 3, 4, 4, (x, y, z) => {
        if (Math.abs(x) === 3 && (y === 0 || y === 4) && (z === -1 || z === 4)) return null;
        if (Math.abs(x) === 3 && y === 4) return null;
        if (y <= 1 && Math.abs(x) >= 2 && z >= 2) return "crema";
        return (x * 3 + y + z) % 7 === 0 ? "teja2" : "teja";
      });
      ca.caja(-1, 0, 5, 1, 1, 7, (x, y, z) => y === 1 && z === 5 ? "teja" : "crema").put(0, 1, 8, "oscuro").put(0, 0, 8, "crema");
      malla(ca, cabeza);
      // los ojos: abiertos con brillo, en arco, a media asta o cerrados
      const ojos = [-1.9, 1.9].map(x => {
        const g = new THREE.Group(); g.position.set(x, 2.7, 4.56); cabeza.add(g);
        const abierto = new THREE.Group(); g.add(abierto);
        caja(1.15, 1.55, .2, NEGRO, 0, 0, 0, abierto); caja(.42, .42, .22, BLANCO, x < 0 ? .22 : -.22, .38, .02, abierto);
        const arco = new THREE.Group(); g.add(arco);
        caja(.85, .3, .2, NEGRO, -.3, -.05, 0, arco, .62); caja(.85, .3, .2, NEGRO, .3, -.05, 0, arco, -.62);
        const medio = caja(1.15, .6, .2, NEGRO, 0, -.38, 0, g);
        const cerrado = caja(1.2, .24, .2, NEGRO, 0, -.25, 0, g);
        return {abierto, arco, medio, cerrado};
      });
      const mofletes = [-2.7, 2.7].map(x => caja(.9, .5, .1, ROSA, x, 1.3, 4.56, cabeza));
      // las orejas: pivote en la base, interior claro y punta oscura
      const orejas = [-1, 1].map(s => {
        const g = new THREE.Group(); g.position.set(s * 2, 4.5, 1.2); cabeza.add(g);
        const v = V();
        [[0, [-1, 0, 1]], [1, [-1, 0, 1]], [2, [-.5, .5]], [3, [0]]].forEach(([y, xs]) => xs.forEach(x => { for (const z of [-.5, .5]) v.put(x, y, z, y === 3 ? "oscuro" : z > 0 && y <= 1 && x === 0 ? "rosa" : "teja"); }));
        malla(v, g); return {g, s};
      });
      // la cola: tres tramos encadenados, el último con la punta blanca
      const cola1 = new THREE.Group(); cola1.position.set(...rel(0, yT - .5, atras - .5)); cuerpo.add(cola1);
      const t = [cola1];
      malla(V().bola(0, .2, -1.4, 1.1 * colaK, 1.1 * colaK, 1.6, "teja"), cola1);
      const cola2 = new THREE.Group(); cola2.position.set(0, .3, -2.8); cola1.add(cola2); t.push(cola2);
      malla(V().bola(0, .2, -1.8, 1.7 * colaK, 1.55 * colaK, 2.1, (x, y, z) => hash(x, y, z, 5) < .2 ? "teja2" : "teja"), cola2);
      const cola3 = new THREE.Group(); cola3.position.set(0, .2, -3.4); cola2.add(cola3); t.push(cola3);
      malla(V().bola(0, .1, -1.4, 1.35 * colaK, 1.25 * colaK, 1.7, (x, y, z) => z <= -1 ? "crema" : "teja"), cola3);
      return {raiz, cuerpo, patas, cabeza, ojos, mofletes, orejas, cola: t, yP, atras, legLen, alto: yT + 7, cabezaY: cabeza.position.y, cabezaZ: cabeza.position.z};
    }

    // ---------- los gestos ----------
    const ICONOS = {
      corazon: V().caja(-2, 1, 0, -1, 2, 0, "rojizo").caja(1, 1, 0, 2, 2, 0, "rojizo").caja(-2, 0, 0, 2, 0, 0, "rojizo").caja(-1, -1, 0, 1, -1, 0, "rojizo").put(0, -2, 0, "rojizo").put(0, 1, 0, "rojizo"),
      nota: V().caja(1, -1, 0, 1, 3, 0, "oscuro").caja(-1, -2, 0, 0, -1, 0, "oscuro").put(2, 3, 0, "oscuro").put(2, 2, 0, "oscuro"),
      gota: V().put(0, 2, 0, "agua2").caja(-1, 0, 0, 1, 1, 0, "agua2").put(0, -1, 0, "agua2"),
      zzz: V().caja(-2, 2, 0, 0, 2, 0, "cal").put(-1, 1, 0, "cal").caja(-2, 0, 0, 0, 0, 0, "cal").caja(1, 5, 0, 2, 5, 0, "cal").put(1, 4, 0, "cal").caja(1, 3, 0, 2, 3, 0, "cal"),
      exclama: V().caja(0, 0, 0, 0, 3, 0, "amarillo").put(0, -2, 0, "amarillo"),
    };
    const ANIMO = {
      contento: {amp: 1.3, vel: 1.5, caida: 0, gestos: ["corazon", "nota"], cada: 2.8},
      normal: {amp: 1, vel: 1, caida: 0, gestos: ["nota"], cada: 7},
      cansado: {amp: .5, vel: .6, caida: 1, gestos: ["gota"], cada: 4.5},
      dormido: {amp: .3, vel: .4, caida: 1, gestos: ["zzz"], cada: 2.6},
    };

    // ---------- el acompañante: el zorro vive en un trozo de suelo de la isla y hace lo suyo ----------
    // Elige el trozo de suelo pisable (césped, tierra, piedra, madera…) más cercano a «cerca» y se mueve por él sin
    // subirse a nada. Cada isla le da un modo: ronda, corre, siesta, bebe, sienta o husmea. Su ánimo sale del estado de la
    // isla (fallo de 0 a 1 y si hoy va bien); de noche duerme.
    const PISABLE = /^(cesped|tierra|piedra|madera|arena|cal$|ocre|seco|barro|marmol|hormigon)/;
    const PLANES = {
      ronda:  [["pasea", .5, 4, 7], ["husmea", .25, 2.5, 4], ["sentado", .25, 4, 7]],
      corre:  [["corre", .6, 4, 6], ["sentado", .25, 3, 5], ["husmea", .15, 2, 3]],
      siesta: [["duerme", .75, 10, 16], ["sentado", .25, 3, 5]],
      bebe:   [["bebe", .45, 4, 6], ["sentado", .3, 3, 6], ["pasea", .25, 3, 5]],
      sienta: [["sentado", .6, 7, 11], ["pasea", .4, 3, 5]],
      husmea: [["pasea", .5, 3, 5], ["husmea", .5, 2.5, 4]],
    };
    function acompanante(cfg) {
      const {padre, escala = .32, cerca = [0, 0, 0], modo = "ronda"} = cfg;
      const fallo = cfg.fallo || (() => 0), alegre = cfg.alegre || (() => false), deNoche = cfg.noche || (() => 0);
      const Z = haceZorro(cfg.etapa ?? 2); Z.raiz.scale.setScalar(escala); Z.raiz.visible = false; padre.add(Z.raiz);
      const st = {mapa: new Map(), celdas: [], agua: [], x: 0, z: 0, y: 0, rumbo: 0, obj: null, accion: "sentado", hasta: 0, S: 0, B: 0, H: 0, puesto: false, gesto: null, ultimoGesto: 0, n: 0,
        toque: -9, ojo: 0};
      const qTmp = new THREE.Quaternion(), eTmp = new THREE.Euler();
      const clave = (x, z) => Math.round(x) + "," + Math.round(z);
      function suelo(P) {
        const top = new Map();
        for (const v of P.m.values()) { const k = v.x + "," + v.z, a = top.get(k); if (!a || v.y > a.y) top.set(k, v); }
        const ok = new Map(); for (const [k, v] of top) if (PISABLE.test(v.c)) ok.set(k, v);
        const visto = new Set(); let mejor = null, dMejor = 1e9;
        for (const [k, v] of ok) {
          if (visto.has(k)) continue;
          const cola = [v], c = []; visto.add(k);
          while (cola.length) { const a = cola.pop(); c.push(a); for (const [dx, dz] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { const kk = (a.x + dx) + "," + (a.z + dz), b = ok.get(kk); if (b && !visto.has(kk) && Math.abs(b.y - a.y) <= 1) { visto.add(kk); cola.push(b); } } }
          if (c.length < 6) continue;
          const n = c.length, mx = c.reduce((s, q) => s + q.x, 0) / n, my = c.reduce((s, q) => s + q.y, 0) / n, mz = c.reduce((s, q) => s + q.z, 0) / n;
          const d = Math.hypot(mx - cerca[0], (my - cerca[1]) * 2, mz - cerca[2]) - Math.sqrt(n) * .3;
          if (d < dMejor) { dMejor = d; mejor = c; }
        }
        // si la isla le marca un radio, se queda cerca de su sitio (a la vista de la cámara)
        if (mejor && cfg.radio) { const dentro = mejor.filter(v => Math.hypot(v.x - cerca[0], v.z - cerca[2]) <= cfg.radio); if (dentro.length >= 6) mejor = dentro; }
        st.mapa = new Map(); st.celdas = mejor || []; st.agua = [];
        for (const v of st.celdas) st.mapa.set(v.x + "," + v.z, v.y);
        for (const v of st.celdas) for (const [dx, dz] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { const w = top.get((v.x + dx) + "," + (v.z + dz)); if (w && /^agua/.test(w.c)) { st.agua.push({x: v.x, z: v.z, rumbo: Math.atan2(dx, dz)}); break; } }
        Z.raiz.visible = st.celdas.length > 0;
        if (!st.celdas.length) return;
        if (!st.puesto || !st.mapa.has(clave(st.x, st.z))) {
          const c = st.celdas.reduce((a, b) => Math.hypot(b.x - cerca[0], b.z - cerca[2]) < Math.hypot(a.x - cerca[0], a.z - cerca[2]) ? b : a);
          st.x = c.x; st.z = c.z; st.y = c.y; st.puesto = true; st.obj = null;
        }
      }
      const alt = (x, z) => st.mapa.get(clave(x, z));
      function eligeDestino(lejos = 9) {
        const prox = st.celdas.filter(c => Math.hypot(c.x - st.x, c.z - st.z) < lejos && Math.hypot(c.x - st.x, c.z - st.z) > 2);
        const l = prox.length ? prox : st.celdas; const c = l[Math.floor(Math.random() * l.length)];
        st.obj = c ? {x: c.x, z: c.z} : null;
      }
      function nuevaAccion(tt) {
        const f = fallo(), plan = PLANES[modo] || PLANES.ronda;
        let r = Math.random(), elegida = plan[0];
        for (const p of plan) { r -= p[1]; if (r <= 0) { elegida = p; break; } }
        let [accion, , a, b] = elegida;
        if (f > .5 && (accion === "corre" || accion === "pasea") && Math.random() < .5) accion = "sentado";
        if (accion === "bebe" && st.agua.length) { const w = st.agua[Math.floor(Math.random() * st.agua.length)]; st.obj = {x: w.x, z: w.z, bebe: w}; accion = "pasea"; b = 30; }
        else if (accion === "pasea" || accion === "corre") eligeDestino(accion === "corre" ? 14 : 8);
        else st.obj = null;
        st.accion = accion; st.hasta = tt + a + Math.random() * (b - a);
      }
      function lanzaGesto(k, tt) { if (st.gesto) padre.remove(st.gesto.m); const m = mallaVox(ICONOS[k].L, false); padre.add(m); st.gesto = {m, t0: tt}; }
      function mueve(tt, dt) {
        if (!Z.raiz.visible) return;
        const quieto = matchMedia("(prefers-reduced-motion: reduce)").matches, t = quieto ? 0 : tt;
        if (st.toque === -1) st.toque = tt;   // el toque pendiente toma la hora de este fotograma
        const sr = tt - st.toque, reacciona = sr >= 0 && sr < 1.2;
        const f = fallo(), noche = deNoche(), animo = noche > .6 ? "dormido" : f > .5 ? "cansado" : alegre() ? "contento" : "normal", A = ANIMO[animo];
        if (noche > .6) { st.accion = "duerme"; st.obj = null; st.hasta = tt + 5; }
        else if (tt > st.hasta || (st.accion === "duerme" && modo !== "siesta" && noche < .6)) nuevaAccion(tt);
        // andar hacia el destino sin salirse del suelo ni trepar
        let anda = false;
        if (st.obj && !quieto) {
          const dx = st.obj.x - st.x, dz = st.obj.z - st.z, d = Math.hypot(dx, dz);
          if (d < .3) {
            if (st.obj.bebe) { st.rumbo = st.obj.bebe.rumbo; st.accion = "bebe"; st.hasta = tt + 4 + Math.random() * 3; }
            st.obj = null;
          } else {
            const vel = (st.accion === "corre" ? 4.2 : 1.5) * A.vel * (1 - f * .4), paso = Math.min(d, vel * dt);
            const nx = st.x + dx / d * paso, nz = st.z + dz / d * paso, h = alt(nx, nz), h0 = alt(st.x, st.z) ?? st.y;
            if (h == null || Math.abs(h - h0) > 1) { st.obj = null; st.hasta = Math.min(st.hasta, tt + .5); }
            else { st.x = nx; st.z = nz; anda = true; let dr = Math.atan2(dx, dz) - st.rumbo; dr = Math.atan2(Math.sin(dr), Math.cos(dr)); st.rumbo += dr * Math.min(1, dt * 6); }
          }
        }
        const h = alt(st.x, st.z); if (h != null) st.y += (h - st.y) * Math.min(1, dt * 10);
        const corre = anda && st.accion === "corre";
        // mezclas de postura
        const k = quieto ? 1 : Math.min(1, dt * 3);
        st.S += ((!anda && st.accion === "sentado" ? 1 : 0) - st.S) * k;
        st.B += ((!anda && st.accion === "duerme" ? 1 : 0) - st.B) * k;
        st.H += ((!anda && (st.accion === "husmea" || st.accion === "bebe") ? 1 : 0) - st.H) * k;
        const S = st.S, B = st.B, H = st.H, a = A.amp, v = A.vel;
        const INCL = .6, bajaS = (2 - Z.atras) * Math.sin(INCL), bajaB = Z.legLen - .5, E = escala;
        const hop = (animo === "contento" && !anda && S < .1 && B < .1 && H < .1 ? Math.max(0, Math.sin(t * 2.4)) ** 4 * 1.1 : 0)
          + (reacciona && B < .5 ? Math.sin(Math.min(1, sr / .6) * Math.PI) * 2.4 : 0);   // tocado: un salto
        const zancada = anda ? Math.abs(Math.sin(t * (corre ? 11 : 7) * v)) * (corre ? .7 : .35) : 0;
        Z.raiz.position.set(st.x, st.y + .5 + (hop + zancada) * E - (S * bajaS + B * bajaB) * E, st.z);
        Z.raiz.rotation.y = st.rumbo;
        Z.cuerpo.rotation.x = -S * INCL + (corre ? Math.sin(t * 11 * v) * .06 : 0) + H * .12;
        Z.cuerpo.scale.y = 1 + Math.sin(t * 2.4 * v) * .03 * a + B * Math.sin(t * 1.4) * .03;
        Z.patas.forEach((p, i) => {
          let rx = 0;
          if (anda) rx = Math.sin(t * (corre ? 11 : 7) * v + ((i === 0 || i === 3) ? 0 : Math.PI)) * (corre ? 1 : .7);
          rx += p.delante ? S * INCL - B * Math.PI / 2 - H * .12 : -S * (Math.PI / 2 - INCL) - B * Math.PI / 2 - H * .12;
          p.g.rotation.x = rx;
        });
        // la cabeza: al husmear o beber baja al suelo y cabecea
        Z.cabeza.rotation.x = S * (INCL - .08) + A.caida * .22 * (1 - B) + B * .1 + H * (.75 + Math.sin(t * 6) * .08) + Math.sin(t * 1.1 * v) * .04 * (1 - B);
        // quieto y despierto, te mira (hacia la cámara, que mira de frente al mundo); si no, mira alrededor
        let mira = 0;
        if (!anda && B < .5 && H < .5) {
          padre.getWorldQuaternion(qTmp); eTmp.setFromQuaternion(qTmp, "YXZ");
          let d = -eTmp.y - st.rumbo; d = Math.atan2(Math.sin(d), Math.cos(d));
          mira = Math.max(-.75, Math.min(.75, d)) * (1 - S * .3);
        }
        Z.cabeza.rotation.y = B * .35 + (B < .5 && H < .5 ? mira + Math.sin(t * .6) * .12 * a : Math.sin(t * 1.7) * .15 * H);
        Z.cabeza.rotation.z = animo === "normal" ? Math.sin(t * .45) * .12 * (1 - H) : 0;
        Z.cabeza.position.y = Z.cabezaY - B * (Z.legLen - .3) - H * 2.2 + B * Math.sin(t * 1.4) * .08;
        Z.cabeza.position.z = Z.cabezaZ + B * 1.6 + H * 1.2;
        Z.orejas.forEach((o, i) => {
          const tic = (t + i * .7) % 3.4 < .25 ? Math.sin(t * 40) * .25 : 0;
          o.g.rotation.x = corre ? -.5 : -(A.caida * .8 * (1 - B) + B * .75);
          o.g.rotation.z = o.s * A.caida * .35 + tic;
        });
        const wag = animo === "contento" ? 8 : 2.6 * v, amp = (animo === "contento" ? .55 : .3) * a, quieta = Math.max(S, B), meneo = 1 - quieta * .75;
        Z.cola[0].rotation.x = (-.35 + A.caida * .65 + (corre ? .35 : 0)) * (1 - quieta) + S * (INCL + .45) + B * .35;
        Z.cola[0].rotation.y = Math.sin(t * wag) * amp * meneo + S * .9 + B * 1.25;
        Z.cola[1].rotation.x = (.15 + A.caida * .2) * (1 - quieta) + quieta * .05; Z.cola[1].rotation.y = Math.sin(t * wag - .6) * amp * .8 * meneo + S * .8 + B * 1.05;
        Z.cola[2].rotation.x = .1 * (1 - quieta); Z.cola[2].rotation.y = Math.sin(t * wag - 1.2) * amp * .7 * meneo + S * .6 + B * .95;
        const parpadea = (t % 3.9) < .13;
        Z.ojos.forEach((o, i) => {
          let m = "abierto";
          if (st.accion === "duerme" && B > .5) m = reacciona && i === 1 ? "abierto" : "cerrado";   // tocado dormido: abre un ojo
          else if (reacciona) m = "arco";
          else if (parpadea) m = "cerrado";
          else if (animo === "cansado") m = "medio";
          else if (animo === "contento" && (t % 5) < 2.2) m = "arco";
          o.abierto.visible = m === "abierto"; o.arco.visible = m === "arco"; o.medio.visible = m === "medio"; o.cerrado.visible = m === "cerrado";
        });
        Z.mofletes.forEach(m => { m.visible = animo === "contento" || reacciona; });
        // un gesto de vez en cuando: corazón si está contento, gota si cansado, zetas si duerme
        if (st.toque === tt) lanzaGesto(B > .5 ? "exclama" : "corazon", tt);   // al tocarlo, en el acto
        const gk = B > .5 ? "zzz" : animo === "cansado" ? "gota" : animo === "contento" ? "corazon" : null;
        if (gk && !quieto && tt - st.ultimoGesto > (gk === "zzz" ? 3 : 6)) { st.ultimoGesto = tt; lanzaGesto(gk, tt); }
        if (st.gesto) {
          const q = Math.max(0, (tt - st.gesto.t0) / 2.2);
          if (q > 1) { padre.remove(st.gesto.m); st.gesto = null; }
          else { st.gesto.m.position.set(st.x, Z.raiz.position.y + Z.alto * E + .6 + q * 2.5, st.z); st.gesto.m.scale.setScalar(E * .55 * Math.min(1, q * 6) * (q > .75 ? (1 - q) / .25 : 1)); st.gesto.m.rotation.y = -padre.rotation.y; }
        }
      }
      /// Tocado: salta y le sale un corazón; dormido, abre un ojo y le sale una exclamación.
      function toca() { st.toque = -1; }
      /// Dónde está, en el mundo (para saber si un toque le ha dado).
      function donde(v) { return Z.raiz.getWorldPosition(v); }
      return {Z, suelo, mueve, toca, donde};
    }
    return {haceZorro, acompanante};
  })();
  // ==== fin del zorro ====
