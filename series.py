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


def calcula(s, ids, hoy, otras=None, racha=None):
    """{id: {v, ahora, meta?, partes?}} de lo pedido. `otras` trae lo de fuera, perezoso y opcional:
    {"gastos": () -> estado de gastos, "resumen": () -> resumen del ciclo, "cartera": () -> [(dia, valor)],
     "hechas": (desde, hasta) -> tareas hechas, "abiertas": () -> tareas abiertas, "proximos": () -> eventos}.
    `racha(id)` da la racha de un hábito. Un id desconocido no sale."""
    otras = otras or {}
    ds = dias(hoy)
    out = {}
    for i in ids:
        try:
            r = uno(s, i, ds, hoy, otras, racha)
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
