"""Las series del Hoy a tu manera (rediseño de Tom, docs/rediseno.md): cada dato, día a día, para que la web y Tom
pinten el widget que elijas (cifra, línea, barras, anillo, calor o lista) y lo agrupen por semana, mes o año.

    GET /api/series/catalogo → [{id, n, sec, u, agg, tipo, ruta, graficas}]   lo que se puede elegir al crear un widget
    GET /api/series?datos=salud.pasos,habito.ab12 → {desde, hasta, datos: {id: {v: [366 valores o null], ahora, meta,
        partes}}}   (v del más viejo al más nuevo, un valor por día de `desde` a `hasta`)

`agg` dice cómo se junta al agrupar: suma (pasos no, km sí), media o último. `tipo` es «serie» (un valor por día) o
«reparto» (partes de un todo ahora mismo: gasto por categoría, próximos eventos). Un dato nuevo: su línea en `fijos()` y
su cálculo en `calcula()`. Lo que viene de otra app (gastos, cartera, vault, agenda) llega como función y va en su propio
try en main.py: si falla, ese dato sale vacío y el resto sigue.
"""
from datetime import date, timedelta

DIAS = 366
TODAS = ["cifra", "linea", "barras", "anillo", "calor", "lista"]
SERIE = ["cifra", "linea", "barras", "anillo", "calor"]


def fijos():
    """Los datos que no dependen de tus hábitos: (id, nombre, sección, unidad, agg, tipo, ruta, gráficas)."""
    return [
        ("habitos.hechos", "Hábitos hechos", "Hábitos", "hábitos", "suma", "serie", "/habitos.html", SERIE),
        ("habitos.dia", "Día completado", "Hábitos", "%", "media", "serie", "/habitos.html", SERIE),
        ("salud.pasos", "Pasos", "Salud", "pasos", "media", "serie", "/salud.html", SERIE),
        ("salud.sueno", "Sueño", "Salud", "min", "media", "serie", "/salud.html", SERIE),
        ("salud.peso", "Peso", "Salud", "kg", "ultimo", "serie", "/salud.html", ["cifra", "linea", "barras"]),
        ("entreno.sesiones", "Sesiones de entreno", "Entreno", "sesiones", "suma", "serie", "/entreno.html", SERIE),
        ("carrera.km", "Kilómetros", "Entreno", "km", "suma", "serie", "/carrera.html", SERIE),
        ("gastos.dia", "Gasto", "Gastos", "€", "suma", "serie", "/gastos.html", SERIE),
        ("gastos.categorias", "Gasto por categoría", "Gastos", "€", "suma", "reparto", "/gastos.html", ["lista", "barras", "anillo"]),
        ("cartera.valor", "Valor de la cartera", "Inversiones", "€", "ultimo", "serie", "/inversiones.html", ["cifra", "linea", "barras"]),
        ("pendientes.hechas", "Tareas hechas", "Pendientes", "tareas", "suma", "serie", "/pendientes.html", SERIE),
        ("pendientes.abiertas", "Tareas abiertas", "Pendientes", "tareas", "ultimo", "reparto", "/pendientes.html", ["cifra", "lista"]),
        ("calendario.proximos", "Próximos eventos", "Calendario", "", "ultimo", "reparto", "/calendario.html", ["lista"]),
    ]


def catalogo(s):
    """Todo lo que se puede elegir: los datos fijos y uno por hábito (sus días hechos; ahora = su racha)."""
    filas = [dict(zip(("id", "n", "sec", "u", "agg", "tipo", "ruta", "graficas"), f)) for f in fijos()]
    for h in s["habits"]:
        filas.append({"id": f"habito.{h['id']}", "n": h["n"], "sec": "Hábitos", "u": "días", "agg": "suma", "tipo": "serie",
                      "ruta": "/habitos.html", "graficas": ["cifra", "calor", "barras", "anillo"]})
    return filas


def dias(hasta, n=DIAS):
    """Los n días que acaban en `hasta` (iso), del más viejo al más nuevo."""
    h = date.fromisoformat(hasta)
    return [(h - timedelta(days=i)).isoformat() for i in range(n - 1, -1, -1)]


def por_dia(ds, valores):
    """De {dia: valor} a la lista de `ds` (None donde no hay)."""
    return [valores.get(d) for d in ds]


def entreno_ids(s):
    """Los hábitos que son entreno: los que marca alguna rutina al completarse."""
    return {r["hab"] for r in s["rutinas"] if r.get("hab")}


def calcula(s, ids, hoy, otras=None, racha=None, libres=None):
    """{id: {v, ahora, meta?, partes?}} de lo pedido. `otras` trae lo de fuera, perezoso y opcional:
    {"gastos": () -> estado de gastos, "resumen": () -> resumen del ciclo, "cartera": () -> [(dia, valor)],
     "hechas": (desde, hasta) -> tareas hechas, "abiertas": () -> tareas abiertas, "proximos": () -> eventos}.
    `racha(id)` da la racha de un hábito y `libres` {id: días que no le tocaban} (rachas(con_libres) de main.py): un
    hábito los trae en `libre`, 1 o 0 por día, al lado de `v`. Un id desconocido no sale."""
    libres = libres or {}
    otras = otras or {}
    ds = dias(hoy)
    out = {}
    for i in ids:
        try:
            r = uno(s, i, ds, hoy, otras, racha)
            if r is not None and i.startswith("habito.") and i.split(".", 1)[1] in libres:
                fuera = libres[i.split(".", 1)[1]]
                r["libre"] = [0 if x else int(d in fuera) for d, x in zip(ds, r["v"])]
        except Exception:   # un dato que falla (otra app caída, un formato raro) sale vacío; el resto sigue
            r = {"v": [None] * len(ds), "ahora": None, "error": True}
        if r is not None:
            out[i] = r
    return {"desde": ds[0], "hasta": ds[-1], "datos": out}


def uno(s, i, ds, hoy, otras, racha):
    if i == "habitos.hechos":
        v = [len(s["log"].get(d, [])) or None for d in ds]
        return {"v": v, "ahora": len(s["log"].get(hoy, []))}
    if i == "habitos.dia":
        def pct(d):
            plan = set(s["plan"].get(d, [])) | set(s["log"].get(d, []))
            return round(100 * len(set(s["log"].get(d, [])) & plan) / len(plan)) if plan else None
        v = [pct(d) for d in ds]
        return {"v": v, "ahora": v[-1], "meta": 100}
    if i.startswith("habito."):
        h = i.split(".", 1)[1]
        if not any(x["id"] == h for x in s["habits"]):
            return None
        v = [1 if h in s["log"].get(d, []) else 0 for d in ds]
        return {"v": v, "ahora": racha(h) if racha else sum(v[-7:])}
    if i in ("salud.pasos", "salud.sueno"):
        k = i.split(".")[1]
        v = por_dia(ds, {d: x.get(k) for d, x in s["salud"].items() if x.get(k)})
        ultimo = next((x for x in reversed(v) if x is not None), None)
        return {"v": v, "ahora": ultimo, **({"meta": 10000} if k == "pasos" else {"meta": 480})}
    if i == "salud.peso":
        v = por_dia(ds, s["peso"])
        return {"v": v, "ahora": next((x for x in reversed(v) if x is not None), None)}
    if i == "entreno.sesiones":
        ent = entreno_ids(s)
        v = [len(ent & set(s["log"].get(d, []))) or None for d in ds]
        return {"v": v, "ahora": sum(x or 0 for x in v[-7:])}
    if i == "carrera.km":
        km = {d: round(sum(a.get("km") or 0 for a in xs), 2) for d, xs in s["actividad"].items()}
        v = [km.get(d) or None for d in ds]
        return {"v": v, "ahora": round(sum(x or 0 for x in v[-7:]), 1)}
    if i == "gastos.dia":
        g = otras["gastos"]()
        suma = {}
        for x in g["gastos"]:
            if not x.get("viaje"):
                suma[x["dia"]] = round(suma.get(x["dia"], 0) + (x.get("importe") or 0), 2)
        r = otras["resumen"]() if "resumen" in otras else {}
        return {"v": por_dia(ds, suma), "ahora": r.get("total"), "meta": r.get("presu")}
    if i == "gastos.categorias":
        g, r = otras["gastos"](), otras["resumen"]()
        nombre = {c["id"]: c.get("n") or c["id"] for c in g.get("cats", [])}
        cats = {}
        for x in g["gastos"]:
            if not x.get("viaje") and r.get("inicio", "") <= x["dia"] <= r.get("fin", "9999"):
                cats[x.get("cat") or ""] = cats.get(x.get("cat") or "", 0) + (x.get("importe") or 0)
        partes = sorted(({"n": nombre.get(k, k or "Sin categoría"), "v": round(v, 2)} for k, v in cats.items() if v > 0), key=lambda p: -p["v"])
        return {"v": [], "ahora": r.get("total"), "meta": r.get("presu"), "partes": partes}
    if i == "cartera.valor":
        v = por_dia(ds, dict(otras["cartera"]()))
        return {"v": v, "ahora": next((x for x in reversed(v) if x is not None), None)}
    if i == "pendientes.hechas":
        cuenta = {}
        for t in otras["hechas"](date.fromisoformat(ds[0]), date.fromisoformat(hoy)):
            cuenta[t["hecha_el"]] = cuenta.get(t["hecha_el"], 0) + 1
        v = por_dia(ds, cuenta)
        return {"v": v, "ahora": cuenta.get(hoy, 0)}
    if i == "pendientes.abiertas":
        ts = otras["abiertas"]()
        atrasadas = [t for t in ts if t.get("due") and t["due"] < hoy]
        primero = sorted(ts, key=lambda t: (t.get("due") or "9999"))[:8]
        return {"v": [], "ahora": len(ts), "atrasadas": len(atrasadas),
                "partes": [{"n": t["t"], "d": t.get("due") or ""} for t in primero]}
    if i == "calendario.proximos":
        evs = otras["proximos"]()[:8]
        return {"v": [], "ahora": len(evs), "partes": [{"n": e["t"], "d": e["dia"], "h": e.get("inicio") or ""} for e in evs]}
    return None


# ---------- el mundo con tus datos: lo que necesita cada isla del archipiélago (GET /api/mundo) ----------
# Las islas se diseñaron con medidas que no existían tal cual; aquí salen de los datos de verdad. Las cuentas son
# sencillas a propósito (docs/rediseno.md, «Fase 4»): si alguna no convence, se cambia aquí sin tocar las islas.

def _dias_seguidos(hechos, hoy):
    """Días seguidos hasta hoy (o hasta ayer, si hoy aún no) en los que `hechos(dia)` es cierto."""
    d = date.fromisoformat(hoy)
    if not hechos(d.isoformat()):
        d -= timedelta(days=1)
    n = 0
    while hechos(d.isoformat()) and n < 3650:
        n += 1
        d -= timedelta(days=1)
    return n


def _semanas_seguidas(cumple, hoy, maximo=520):
    """Semanas (de lunes a domingo) seguidas, hacia atrás desde la pasada, en las que `cumple(dias)` es cierto; la de
    esta semana suma si ya cumple."""
    h = date.fromisoformat(hoy)
    lunes = h - timedelta(days=h.weekday())
    semana = lambda l: [(l + timedelta(days=i)).isoformat() for i in range(7)]
    n = 1 if cumple([d for d in semana(lunes) if d <= hoy]) else 0
    l = lunes - timedelta(days=7)
    while n < maximo and cumple(semana(l)):
        n += 1
        l -= timedelta(days=7)
    return n


def _dias_desde(dias, hoy):
    """Días desde el último de `dias` (iso) hasta hoy; 999 si no hay ninguno."""
    pasados = [d for d in dias if d <= hoy]
    return (date.fromisoformat(hoy) - date.fromisoformat(max(pasados))).days if pasados else 999


def islas(s, hoy, otras=None, rachas=None):
    """{pueblo, ruina, arbol, embalse, inversion, pendientes}: el estado de cada isla. Cada una en su try: si falla,
    no sale y el archipiélago la deja con lo que traiga. `rachas` = {id: {racha, hecho}} de rachas() de main.py."""
    otras, rachas = otras or {}, rachas or {}
    out = {}

    def pon(nombre, f):
        try:
            out[nombre] = f()
        except Exception:
            pass

    def pueblo():
        hs = []
        for h in s["habits"][:12]:
            r = rachas.get(h["id"], {})
            sin = _dias_desde([d for d, ids in s["log"].items() if h["id"] in ids], hoy)
            racha = r.get("racha", 0)
            # la casa se apaga si no lo haces: nada mientras haya racha; luego, poco a poco en una semana
            fallo = 0 if racha > 0 or r.get("hecho") else round(min(1, max(0, (sin - 1) / 6)), 2)
            hs.append({"n": h["n"], "racha": racha, "hoy": bool(r.get("hecho")), "f": fallo})
        return {"habitos": hs}

    def ruina():
        ent = entreno_ids(s)
        nombre = {h["id"]: h["n"].lower() for h in s["habits"]}
        tipo = {r["hab"]: r["tipo"] for r in s["rutinas"] if r.get("hab")}
        cuenta = lambda pred: sum(1 for ids in s["log"].values() for i in ids if pred(i))
        km = sum(a.get("km") or 0 for xs in s["actividad"].values() for a in xs)
        con_entreno = lambda d: bool(ent & set(s["log"].get(d, [])))
        dias_ent = [d for d, ids in s["log"].items() if ent & set(ids)]
        sin = _dias_desde(dias_ent, hoy)
        return {
            "fuerza": cuenta(lambda i: tipo.get(i) == "pesas"),
            "carrera": round(km),
            "escalada": cuenta(lambda i: "escal" in nombre.get(i, "")),
            "manana": _dias_seguidos(lambda d: bool(s["log"].get(d)), hoy),
            "constancia": _semanas_seguidas(lambda ds: any(con_entreno(d) for d in ds), hoy),
            "hoy": con_entreno(hoy),
            "f": 0 if sin >= 999 else round(min(1, max(0, (sin - 7) / 14)), 2),   # sin ningún entreno apuntado, neutra
        }

    def arbol():
        sal, peso = s["salud"], s["peso"]
        media = lambda k, ds: (lambda xs: sum(xs) / len(xs) if xs else 0)([sal[d][k] for d in ds if sal.get(d, {}).get(k)])
        con_datos = [d for d, x in sal.items() if x.get("pasos") or x.get("sueno")]
        primero = min(con_datos) if con_datos else hoy
        sin = _dias_desde(con_datos + list(peso), hoy)
        return {
            "semanas": (date.fromisoformat(hoy) - date.fromisoformat(primero)).days // 7,
            "sueno": _semanas_seguidas(lambda ds: media("sueno", ds) >= 420, hoy),
            "pasos": _semanas_seguidas(lambda ds: media("pasos", ds) >= 8000, hoy),
            "peso": _semanas_seguidas(lambda ds: any(d in peso for d in ds), hoy),
            "movil": 0,
            "f": 0 if sin >= 999 else round(min(1, max(0, (sin - 3) / 11)), 2),   # sin ningún dato de Salud, neutra
        }

    def embalse():
        resumen = otras["resumen_de"]
        ahora = resumen("")
        queda = max(0, round(100 * (ahora["presu"] - ahora["total"]) / ahora["presu"])) if ahora.get("presu") else 50
        # los ciclos ya cerrados, del más reciente hacia atrás (hasta 2 años): dentro del presupuesto o pasado
        ciclos, dia = [], ahora["inicio"]
        for _ in range(24):
            r = resumen((date.fromisoformat(dia) - timedelta(days=1)).isoformat())
            if not r.get("presu") or not r.get("total") or r.get("inicio") == dia:   # sin gastos apuntados: aún no se usaba
                break
            ciclos.append(r["total"] <= r["presu"])
            dia = r["inicio"]
        # la presa crece con todos los meses sin pasarte; lo que la vacía son los pasados seguidos de ahora
        meses = sum(ciclos)
        pasados = next((i for i, ok in enumerate(ciclos) if ok), len(ciclos))
        return {"meses": meses, "queda": queda, "f": round(min(1, pasados / 4), 2), "pasados": pasados}   # la isla pierde piezas con round(f * 4)

    def inversion():
        inf = otras["inversiones"]()
        total = inf["total"]["valor"] or 1
        pos = sorted(inf["posiciones"], key=lambda p: -(p.get("valor") or 0))[:6]
        compras = sorted({o["fecha"][:7] for o in inf["operaciones"] if o.get("tipo") == "compra" and o.get("fecha")})
        mes = hoy[:7]
        meses, m = 0, mes if mes in compras else _mes_antes(mes)
        while m in compras and meses < 240:
            meses += 1
            m = _mes_antes(m)
        sin = 0 if mes in compras else (0 if compras and compras[-1] == _mes_antes(mes) else (_meses_entre(compras[-1], mes) - 1 if compras else 0))
        return {"meses": meses, "R": round(inf["total"].get("rent") or 0, 1), "div": round(inf["total"].get("dividendos") or 0),
                "hoy": round(inf["total"].get("dia") or 0, 2), "f": round(min(1, sin / 6), 2), "sinMeses": sin,
                "pos": [{"n": p.get("nombre") or p.get("simbolo") or "?", "p": round((p.get("valor") or 0) / total, 3), "r": round(p.get("rent") or 0)} for p in pos]}

    def pendientes():
        todas = otras["todas"]()
        desde, hasta = otras["ciclo"]()
        abiertas = [t for t in todas if not t["hecha"] and t["t"]]
        hechas = [t for t in todas if t["hecha"] and t["t"]]
        sin = _dias_desde([t["hecha_el"] for t in hechas if t.get("hecha_el")], hoy)
        return {
            "hechas": len(hechas),
            "por": sum(1 for t in abiertas if t.get("estado") == "nueva"),
            "curso": sum(1 for t in abiertas if t.get("estado") == "activa"),
            "atr": sum(1 for t in abiertas if t.get("due") and t["due"] < hoy),
            "bloq": sum(1 for t in abiertas if t.get("estado") == "bloqueada"),
            "ciclo": sum(1 for t in hechas if desde.isoformat() <= (t.get("hecha_el") or "") <= hasta.isoformat()),
            "f": 0 if sin >= 999 else round(min(1, max(0, (sin - 1) / 4)), 2),   # sin ninguna tarea hecha, neutra
        }

    for nombre, f in (("pueblo", pueblo), ("ruina", ruina), ("arbol", arbol), ("embalse", embalse), ("inversion", inversion), ("pendientes", pendientes)):
        pon(nombre, f)
    return out


def _mes_antes(m):
    a, b = int(m[:4]), int(m[5:7])
    return f"{a - 1}-12" if b == 1 else f"{a}-{b - 1:02d}"


def _meses_entre(a, b):
    return (int(b[:4]) - int(a[:4])) * 12 + int(b[5:7]) - int(a[5:7])


def cielo(codigo):
    """Código WMO de Open-Meteo → lo que sabe pintar el archipiélago: sol, nubes, lluvia o nieve (None sin dato)."""
    if codigo is None:
        return None
    if codigo in (71, 73, 75, 77, 85, 86):
        return "nieve"
    if codigo >= 51:
        return "lluvia"
    if codigo >= 3:
        return "nubes"
    return "sol"


def te_necesita(islas, habitos):
    """{id, motivo} de la isla a la que apunta el faro hoy, o None. Por orden: una racha en juego sin hacer, el
    presupuesto casi agotado, tareas atrasadas, una semana sin entrenar."""
    en_juego = [h for h in habitos if h.get("juego") and not h.get("hecho") and not h.get("cubierto") and h.get("racha", 0) > 0]
    if en_juego and "pueblo" in islas:
        h = max(en_juego, key=lambda h: h["racha"])
        return {"id": "pueblo", "motivo": f"{h['n']}: racha de {h['racha']} en juego"}
    e = islas.get("embalse")
    if e and e.get("queda", 100) <= 10:
        return {"id": "embalse", "motivo": "el presupuesto está casi agotado" if e["queda"] > 0 else "te has pasado del presupuesto"}
    p = islas.get("pendientes")
    if p and p.get("atr"):
        return {"id": "pendientes", "motivo": f"{p['atr']} tarea{'s' if p['atr'] != 1 else ''} atrasada{'s' if p['atr'] != 1 else ''}"}
    r = islas.get("ruina")
    if r and r.get("f", 0) > .3:
        return {"id": "ruina", "motivo": "llevas días sin entrenar"}
    return None

