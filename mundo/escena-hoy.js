  // ---------- el escenario de Hoy: la peña con el faro, el árbol y el zorro ----------
  // Lo que la app o la web le cuentan (window.mundo.estado o postMessage): el ánimo del zorro, cuánto se está fallando,
  // si va bien el día, una hora forzada (para probar) y si está fuera de pantalla (pausa). Lo que devuelve: «listo» al
  // pintar la primera vez y «toque» al tocar el escenario (en la fase 3 abrirá el archipiélago).
  const estado = {fallo: 0, alegre: false, hora: null, pausa: false};
  const avisa = msg => {
    try { window.webkit?.messageHandlers?.mundo?.postMessage(msg); } catch (e) {}
    if (window.parent !== window) window.parent.postMessage({mundo: msg}, location.origin === "null" ? "*" : location.origin);
  };
  window.mundo = {estado(e) { Object.assign(estado, e || {}); }};
  addEventListener("message", e => { if ((e.origin === location.origin || location.origin === "null") && e.data && e.data.mundoEstado) window.mundo.estado(e.data.mundoEstado); });

  const quieto = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const el = document.getElementById("escena");
  const lienzo = document.createElement("canvas"); el.append(lienzo);
  const r = new THREE.WebGLRenderer({canvas: lienzo, antialias: true, alpha: true});
  r.setPixelRatio(Math.min(devicePixelRatio || 1, 2)); r.outputEncoding = THREE.sRGBEncoding; r.toneMapping = THREE.ACESFilmicToneMapping;
  r.shadowMap.enabled = true; r.shadowMap.type = THREE.PCFSoftShadowMap;
  const escena = new THREE.Scene();
  const hemi = new THREE.HemisphereLight(0xfff6ea, 0x5a3e26, .5); escena.add(hemi);
  const sol = new THREE.DirectionalLight(0xffe9cc, 1.4); sol.castShadow = true; sol.shadow.mapSize.set(1024, 1024); sol.shadow.bias = -.0005;
  Object.assign(sol.shadow.camera, {left: -5, right: 5, top: 5, bottom: -5, near: 1, far: 100}); escena.add(sol); escena.add(sol.target);
  const cam = new THREE.OrthographicCamera(-1, 1, 1, -1, .1, 300);
  const mundo = new THREE.Group(); mundo.scale.setScalar(.125); escena.add(mundo);

  const moteado = (a, b, p = .35) => (x, y, z) => hash(x, y, z, 31) < p ? b : a;
  const P = Constructor();
  roca(P, 15, 15, 12, 1, 3); flores(P, 34, 6, 14, 1, 2);
  for (let y = 1; y <= 16; y++) P.cil(-8, -7, y, y, 2.2 - y * .04, Math.floor(y / 3) % 2 ? "terracota" : "cal", true);
  P.cil(-8, -7, 17, 17, 3, "metal2", true); P.cil(-8, -7, 18, 19, 1.5, "vidrio"); P.cil(-8, -7, 20, 20, 1.8, "terracota2", true);
  P.bola(9, 9, -7, 4, 3.4, 4, moteado("hoja", "hoja2")); P.caja(9, 1, -7, 9, 6, -7, "tronco");
  const lista = [];
  for (const [q, v] of P.m) if (!(P.m.has(q + 65536) && P.m.has(q - 65536) && P.m.has(q + 256) && P.m.has(q - 256) && P.m.has(q + 1) && P.m.has(q - 1))) lista.push([v.x, v.y, v.z, v.c]);
  const pena = mallaVox(lista, false); pena.castShadow = pena.receiveShadow = true; mundo.add(pena);
  const lampara = new THREE.Mesh(GEO_SUAVE, new THREE.MeshBasicMaterial({color: 0xffd27a})); lampara.position.set(-8, 18.5, -7); lampara.scale.setScalar(3.4); mundo.add(lampara);

  let noche = 0;
  const zorro = ZORRO.acompanante({padre: mundo, escala: .62, cerca: [2, 0, 3], modo: "ronda",
    fallo: () => estado.fallo, alegre: () => estado.alegre, noche: () => noche});
  zorro.suelo(P);

  // ---------- la luz y el cielo según la hora real ----------
  const KF = [
    [0, "#2a3456", .36, "#9fb3e0", .26, 1], [6.0, "#2c3656", .36, "#a9bce6", .26, 1], [7.6, "#c9a9b8", .5, "#ff9a66", .6, .45],
    [9.2, "#fff1e2", .42, "#ffd2a0", 1.27, 0], [13, "#fff6ea", .5, "#ffe9cc", 1.4, 0], [16.6, "#ffeedd", .44, "#ffc58e", 1.33, 0],
    [18.1, "#b58a9a", .5, "#ff7f5a", .58, .45], [19.6, "#2c3656", .36, "#a9bce6", .26, 1], [24, "#2a3456", .36, "#9fb3e0", .26, 1],
  ];
  const ESTRELLAS = "radial-gradient(1px 1px at 12% 18%, #fff 60%, transparent), radial-gradient(1.5px 1.5px at 33% 9%, #fffc 60%, transparent), radial-gradient(1px 1px at 58% 22%, #fff9 60%, transparent), radial-gradient(2px 2px at 81% 12%, #fff 60%, transparent), radial-gradient(1px 1px at 92% 34%, #fffa 60%, transparent), radial-gradient(1px 1px at 7% 41%, #fff8 60%, transparent), radial-gradient(1.5px 1.5px at 46% 37%, #fffb 60%, transparent), radial-gradient(1px 1px at 70% 46%, #fff8 60%, transparent)";
  const ca = new THREE.Color(), cb = new THREE.Color(), mezcla = (a, b, t) => { ca.set(a); cb.set(b); return ca.lerp(cb, t); };
  const suave = t => t <= 0 ? 0 : t >= 1 ? 1 : t < .5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
  let fondo = "";
  function luz() {
    const d = new Date(), h = estado.hora ?? d.getHours() + d.getMinutes() / 60;
    let i = 0; while (h > KF[i + 1][0]) i++;
    const A = KF[i], B = KF[i + 1], t = suave((h - A[0]) / (B[0] - A[0]));
    hemi.color.copy(mezcla(A[1], B[1], t)); hemi.intensity = A[2] + (B[2] - A[2]) * t;
    sol.color.copy(mezcla(A[3], B[3], t)); sol.intensity = A[4] + (B[4] - A[4]) * t;
    noche = A[5] + (B[5] - A[5]) * t;
    hemi.groundColor.copy(mezcla("#5a3e26", "#10121a", noche));
    const elev = Math.max(.15, Math.sin(Math.PI * (h - 7) / 12));
    sol.position.set(Math.cos(Math.PI * (h - 7) / 12) * 30, 10 + elev * 25, 18);
    lampara.visible = noche > .3;
    const nuevo = noche > .6 ? `${ESTRELLAS}, linear-gradient(180deg, #0b1020, #1b2236)` : noche > .2 ? "linear-gradient(180deg, #3d3660, #ee9478)" : "linear-gradient(180deg, #e3cfa9 0%, #f5ecdb 100%)";
    if (nuevo !== fondo) { fondo = nuevo; el.style.background = nuevo; }
  }

  function ajusta() {
    const w = el.clientWidth, h = el.clientHeight; if (!w || !h) return;
    r.setSize(w, h, false);
    const H = Math.max(2.2, 2.9 / (w / h));
    Object.assign(cam, {left: -H * w / h, right: H * w / h, top: H, bottom: -H}); cam.updateProjectionMatrix();
  }
  addEventListener("resize", ajusta);
  el.addEventListener("click", () => avisa({toque: "escenario"}));

  let antes = performance.now(), primera = true, ultimaLuz = -1e9;
  ajusta(); luz();
  function bucle(ahora) {
    requestAnimationFrame(bucle);
    const dt = Math.max(0, Math.min(.05, (ahora - antes) / 1000)); antes = ahora;
    if (document.hidden || (estado.pausa && !primera)) return;
    const tt = ahora / 1000;
    if (ahora - ultimaLuz > 2000) { ultimaLuz = ahora; luz(); }
    mundo.rotation.y = Math.PI / 4 + (quieto ? 0 : Math.sin(tt * .15) * .25);
    zorro.mueve(tt, dt);
    cam.position.set(0, .7 + Math.sin(.5) * 100, Math.cos(.5) * 100); cam.lookAt(0, .7, 0);
    r.render(escena, cam);
    if (primera) { primera = false; avisa({listo: true}); }
  }
  requestAnimationFrame(bucle);
