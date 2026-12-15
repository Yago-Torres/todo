import hashlib
import hmac
import json
from struct import error as struct_error
import os
import re
import threading
import time
import urllib.parse
import unicodedata
import urllib.error
import urllib.request
from datetime import date, datetime, timedelta
from pathlib import Path

from fastapi import Body, Cookie, FastAPI, Header, HTTPException, Query, Request, Response
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import FileResponse, HTMLResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles

import carrera
import fit
import rutas
import guias
import inversiones
import mercado
import uso
import charla
import anio
import agenda
import vault
import diario
import series

HERE = Path(__file__).parent
DB = Path(os.getenv("TODO_DB", HERE / "data.json"))
# Las suscripciones van en su propio fichero: clean() reconstruye el estado entero
# y cualquier PUT del cliente, que no sabe de ellas, se las llevaría por delante.
SUBS = Path(os.getenv("TODO_SUBS", HERE / "subs.json"))


def guarda(p, texto):
    """Escritura atómica: temporal + fsync + renombrar. Si se corta a mitad (luz, reinicio),
    queda el fichero de antes; nunca uno vacío o a medias."""
    tmp = p.with_name(p.name + ".tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(texto)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, p)
    if p == DB:   # los entrenos planeados van al calendario (agenda.cuadra_entrenos, en su hilo)
        agenda.avisa_estado()
DAY = 10  # len("2026-09-28")
EMPTY = {
    "todos": [],
    "habits": [],
    "log": {},
    "plan": {},
    "rutinas": [],
    "sesion": {},
    "peso": {},
    "actividad": {},
    "salud": {},
    "gym": {},
    "guias": {},
    "descansos": {},
    "vacaciones": [],
    "comodines": {"al_mes": 2, "usados": []},
}

# ---------- puerta ----------
# Sin contraseña la app NO se abre sola: devuelve 503. Fallar cerrado, que esto
# está expuesto a internet y un .env que no carga no puede dejar la puerta abierta.
PASS = os.getenv("TODO_PASS") or ""
SECRET = (os.getenv("TODO_SECRET") or "").encode()
COOKIE = "todo_sesion"
VIDA = 90 * 24 * 3600  # 90 días: que no te eche de la pantalla de inicio del iPhone

import intentos
import metricas

app = FastAPI()
intentos.instala(app)   # 10 contraseñas malas en 15 min desde una IP: bloqueada 15 min (intentos.py)
metricas.instala(app, "todo-aitana" if "aitana" in str(DB) else "todo")   # peticiones, tiempos y fallos por minuto → observa.db (metricas.py)


@app.on_event("startup")
def arranca_agenda():
    """Al arrancar, el hilo del calendario cuadra los entrenos y reintenta lo que quedó sin copiar; y el que vigila
    Inversiones (aportes en el log y multas.json)."""
    if DB.exists():
        agenda.avisa_estado()
    if not os.getenv("AGENDA_SIN_HILO"):
        threading.Thread(target=vigila_inversiones, daemon=True).start()


def firma(exp):
    return hmac.new(SECRET, str(exp).encode(), hashlib.sha256).hexdigest()


def vale(galleta):
    """¿Es válida la cookie de sesión? Comparación en tiempo constante."""
    exp, _, sig = str(galleta or "").partition(".")
    if not exp.isdigit() or int(exp) < time.time():
        return False
    return hmac.compare_digest(sig, firma(exp))


def exige(galleta, cabecera):
    if not PASS or not SECRET:
        raise HTTPException(503, "Falta TODO_PASS/TODO_SECRET en el entorno")
    # las máquinas (el bot de Telegram) entran por cabecera, no por cookie
    if cabecera and hmac.compare_digest(cabecera.removeprefix("Bearer ").strip(), PASS):
        return
    if not vale(galleta):
        raise HTTPException(401, "No autenticado")


# ---------- limpieza del estado ----------
def day(v):
    return s if len(s := str(v or "")) == DAY else ""


def lst(v):
    return v if isinstance(v, list) else []


def dct(v):
    return v if isinstance(v, dict) else {}


def entero(v, lo, hi, por_defecto):
    try:
        return min(hi, max(lo, int(v)))
    except (TypeError, ValueError):
        return por_defecto


# Lo que trae de más una carrera subida del COROS (.fit): FC, cadencia, desnivel, parciales... La traza
# (los puntos) no va aquí sino en actividades/<id>.json, que si no data.json crecería 30 kB por carrera.
EXTRA_ACT = {"hora": (0, 0), "total": (0, 86400), "fc": (30, 230), "fc_max": (30, 240), "cad": (0, 260),
             "sube": (0, 9000), "baja": (0, 9000), "kcal": (0, 20000), "pot": (0, 2000),
             "efecto": (0, 5), "efecto_ana": (0, 5), "vel_max": (0, 15)}


def extra_actividad(a):
    out = {}
    for k, (lo, hi) in EXTRA_ACT.items():
        if k == "hora":
            if re.fullmatch(r"\d\d:\d\d", str(a.get(k) or "")):
                out[k] = a[k]
        elif (n := real(a.get(k), lo, hi)) is not None:
            out[k] = n if k in ("efecto", "efecto_ana", "vel_max") else round(n)
    if isinstance(a.get("parciales"), list):
        out["parciales"] = [
            {"km": entero(x.get("km"), 1, 500, 1), "seg": entero(x.get("seg"), 0, 7200, 0),
             "ritmo": str(x.get("ritmo") or "")[:12],
             **({"fc": round(n)} if (n := real(x.get("fc"), 30, 240)) is not None else {}),
             **({"dalt": round(n)} if (n := real(x.get("dalt"), -2000, 2000)) is not None else {})}
            for x in a["parciales"][:300] if isinstance(x, dict)]
    return out


def real(v, lo, hi):
    try:
        n = round(float(v), 2)
    except (TypeError, ValueError):
        return None
    return n if lo <= n <= hi else None


def dias(v, ids):
    """día -> hábitos. Se caen los hábitos borrados y los días que quedan vacíos."""
    return {
        k: marcados
        for k, lista in list(dct(v).items())[:4000]
        if len(str(k)) == DAY
        and isinstance(lista, list)
        and (marcados := sorted(ids & {str(x) for x in lista}))
    }


TIPOS = {"pesas", "carrera", "movilidad", "otro"}
MOTIVOS = ("vacaciones", "enfermedad", "descanso")


def periodos(v, ids):
    """Vacaciones o enfermedad: desde-hasta (como mucho un año) para todos los hábitos ([]) o para algunos.
    Si se borran todos los hábitos de un periodo, el periodo se cae: no puede pasar a valer para todos."""
    out = []
    for p in lst(v)[:60]:
        if not isinstance(p, dict) or not (de := day(p.get("desde"))) or not (a := day(p.get("hasta"))):
            continue
        try:
            if not 0 <= (date.fromisoformat(a) - date.fromisoformat(de)).days <= 366:
                continue
        except ValueError:
            continue
        pedidos = [str(x) for x in lst(p.get("habitos"))]
        habitos = sorted(ids & set(pedidos))
        if pedidos and not habitos:
            continue
        out.append({"id": str(p.get("id") or f"{de}-{a}")[:24], "desde": de, "hasta": a, "habitos": habitos,
                    "motivo": m if (m := str(p.get("motivo") or "")) in MOTIVOS else "vacaciones"})
    return sorted(out, key=lambda p: p["desde"])


def bloque(b):
    return {
        "ej": str(b.get("ej") or "").strip()[:80],
        "series": entero(b.get("series"), 1, 20, 1),
        "repes": str(b.get("repes") or "").strip()[:20],  # "8-10", "AMRAP", ""
        "kg": real(b.get("kg"), 0, 500) or 0,
        "seg": entero(b.get("seg"), 0, 3600, 0),  # pasos guiados, y tambien bloques largos de carrera
        "nota": str(b.get("nota") or "").strip()[:200],  # cómo ejecutarlo
    }


def sesion_gym(s):
    return {
        "id": str(s["id"])[:24],
        "rutina": str(s.get("rutina") or "")[:24],  # puede que ya no exista: el historial se queda igual
        "n": str(s.get("n") or "").strip()[:60],
        # empezó y última serie (ms): el reloj sobrevive a cerrar la app, y los minutos no cuentan el olvido de terminar
        "t0": entero(s.get("t0"), 0, 2**42, 0),
        "t1": entero(s.get("t1"), 0, 2**42, 0),
        "min": entero(s.get("min"), 0, 600, 0),
        "fin": bool(s.get("fin")),
        # ejercicios de la rutina que hoy no se hacen (gimnasio lleno); los añadidos van en "ej" sin más
        "quita": [q for x in lst(s.get("quita"))[:30] if (q := str(x or "").strip()[:80])],
        "ej": [
            {"ej": str(e.get("ej") or "").strip()[:80],
             # cada serie hecha: [kilos, repeticiones] (o segundos, en la plancha)
             "series": [[real(x[0], 0, 500) or 0, entero(x[1], 0, 600, 0)]
                        for x in lst(e.get("series"))[:20] if isinstance(x, list) and len(x) == 2]}
            for e in lst(s.get("ej"))[:30]
            if isinstance(e, dict) and str(e.get("ej") or "").strip()
        ],
    }


def clean(state):
    """Rebuild the state with a fixed shape: anything that reaches the DB goes through here."""
    habits = [
        {
            "id": str(h["id"])[:24],
            "n": str(h.get("n") or "").strip()[:60],
            "c": str(h.get("c") or "#111111")[:7],
            "goal": entero(h.get("goal"), 1, 7, 7),
            # cada cuántas semanas toca. 2 = quincenal (escalada), para que las
            # semanas de descanso no cuenten como meta fallida
            "cada": entero(h.get("cada"), 1, 8, 1),
        }
        for h in lst(state.get("habits"))
        if isinstance(h, dict) and h.get("id") and str(h.get("n") or "").strip()
    ][:20]
    ids = {h["id"] for h in habits}

    rutinas = [
        {
            "id": str(r["id"])[:24],
            "n": str(r.get("n") or "").strip()[:60],
            "tipo": t if (t := str(r.get("tipo") or "")[:12]) in TIPOS else "pesas",
            # qué hábito marca al completarse. "" = no marca nada
            "hab": h if (h := str(r.get("hab") or "")[:24]) in ids else "",
            "bloques": [b for x in lst(r.get("bloques"))[:30] if isinstance(x, dict) and (b := bloque(x))["ej"]],
            # segundos para colocarse entre paso y paso de una rutina guiada; solo si la hay, para que las demás
            # rutinas sigan siendo iguales a las que genera carrera.py (las compara para no reescribirlas)
            **({"pausa": p} if (p := entero(r.get("pausa"), 0, 60, 0)) else {}),
            # rutinas guiadas que se ajustan solas cada lunes según lo que hiciste (guias.py)
            **({"adapta": True} if r.get("adapta") is True else {}),
            **({"ajuste": {"semana": day(aj.get("semana")),
                           "pct": entero(aj.get("pct"), 0, 100, 0) if aj.get("pct") is not None else None,
                           "cambio": entero(aj.get("cambio"), -7200, 7200, 0), "texto": str(aj.get("texto") or "")[:240]}}
               if isinstance(aj := r.get("ajuste"), dict) and day(aj.get("semana")) else {}),
        }
        for r in lst(state.get("rutinas"))
        if isinstance(r, dict) and r.get("id") and str(r.get("n") or "").strip()
    ][:30]
    rids = {r["id"] for r in rutinas}

    return {
        "todos": [
            {
                "id": str(t["id"])[:24],
                "t": str(t.get("t") or "").strip()[:200],
                "done": bool(t.get("done")),
                "due": day(t.get("due")),  # para cuándo
                "on": day(t.get("on")),  # cuándo se hizo, así sale en el calendario
            }
            for t in lst(state.get("todos"))
            if isinstance(t, dict) and t.get("id") and str(t.get("t") or "").strip()
        ][:500],
        "habits": habits,
        "log": dias(state.get("log"), ids),  # lo hecho
        "plan": dias(state.get("plan"), ids),  # lo que toca hacer
        "rutinas": rutinas,
        # día -> {rutina guiada: {hecho, total (s), pasos, de}}: cuánto hiciste del core o la movilidad (guias.py)
        "guias": guias.limpia(state.get("guias")),
        # día -> {hábito: rutina}. Qué sesión concreta toca ese día.
        "sesion": {
            k: asignadas
            for k, v in list(dct(state.get("sesion")).items())[:4000]
            if len(str(k)) == DAY
            and (
                asignadas := {
                    str(h): str(r)
                    for h, r in dct(v).items()
                    if str(h) in ids and str(r) in rids
                }
            )
        },
        # día -> kilos. La media semanal es lo único que no miente.
        "peso": {
            k: n
            for k, v in list(dct(state.get("peso")).items())[:4000]
            if len(str(k)) == DAY and (n := real(v, 20, 400)) is not None
        },
        # día -> entrenos registrados (atajo de iOS, o Strava si algún día se paga).
        "actividad": {
            k: acts
            for k, v in list(dct(state.get("actividad")).items())[:2000]
            if len(str(k)) == DAY
            and (
                acts := [
                    {
                        "id": str(a.get("id"))[:20],
                        "t": str(a.get("t") or "")[:24],  # Run, WeightTraining, RockClimbing...
                        "n": str(a.get("n") or "").strip()[:60],
                        "km": real(a.get("km"), 0, 500) or 0,
                        "min": entero(a.get("min"), 0, 1440, 0),
                        # los minutos redondeados no valen para un 5k: el plan de carrera usa esto
                        "seg": entero(a.get("seg"), 0, 86400, 0),
                        "ritmo":str(a.get("ritmo") or "")[:12],  # "5:58 /km"
                        "src": str(a.get("src") or "")[:8],  # ios | coros
                        **extra_actividad(a),
                    }
                    for a in lst(v)[:10]
                    if isinstance(a, dict) and a.get("id")
                ]
            )
        },
        # día -> sesiones de pesas tal como se hicieron, serie a serie (la página de Entreno)
        "gym": {
            k: ses
            for k, v in list(dct(state.get("gym")).items())[:4000]
            if len(str(k)) == DAY
            and (ses := [sesion_gym(s) for s in lst(v)[:6] if isinstance(s, dict) and s.get("id")])
        },
        # día -> {sueno: minutos de la noche que acaba ese día, pasos, fases}. Lo manda el atajo de Salud.
        "salud": {
            k: d
            for k, v in list(dct(state.get("salud")).items())[:4000]
            if len(str(k)) == DAY and (d := dia_salud(v))
        },
        # descansos que no rompen rachas (ver «Rachas» en CLAUDE.md): día -> hábitos que descansan ("*" = todos)
        "descansos": dias(state.get("descansos"), ids | {"*"}),
        "vacaciones": periodos(state.get("vacaciones"), ids),
        # comodines al mes (se gastan solos al fallar un día) y los días en que se gastó uno a mano
        "comodines": {"al_mes": entero(dct(state.get("comodines")).get("al_mes"), 0, 10, 2),
                      "usados": sorted({d for x in lst(dct(state.get("comodines")).get("usados"))[:400] if (d := day(x))})[-200:]},
    }


ETAPAS = ("awake", "rem", "core", "deep")
INICIO = re.compile(r"(\d{4}-\d{2}-\d{2})[T ](\d{2}):(\d{2})")


COMPOSICION = (("grasa", 2, 70), ("magra", 20, 200), ("imc", 10, 60))


def numero(v):
    """El número de lo que manda Atajos: «70,4 kg», «22,5 %», «0,225»."""
    m = re.search(r"\d+(?:[.,]\d+)?", str(v if v is not None else ""))
    return float(m[0].replace(",", ".")) if m else None


def dia_salud(v):
    v = dct(v)
    d = {c: n for c, hi in (("sueno", 1440), ("pasos", 200000)) if (n := entero(v.get(c), 0, hi, 0))}
    # de la báscula, vía Salud: % de grasa, masa magra en kg e IMC
    d |= {c: n for c, lo, hi in COMPOSICION if (n := real(v.get(c), lo, hi)) is not None}
    # los tramos de la noche: [etapa, "AAAA-MM-DDTHH:MM", segundos], en orden
    fases = [[e, i, n] for f in lst(v.get("fases"))[:400]
             if isinstance(f, list) and len(f) == 3 and (e := str(f[0])) in ETAPAS
             and INICIO.fullmatch(i := str(f[1])[:16]) and (n := entero(f[2], 0, 86400, 0))]
    if fases:
        d["fases"] = sorted(fases, key=lambda f: f[1])
    return d


# ---------- rutas ----------
@app.post("/api/login")
def login(response: Response, request: Request, datos: dict = Body(...)):
    if not PASS or not SECRET:
        raise HTTPException(503, "Falta TODO_PASS/TODO_SECRET en el entorno")
    if not hmac.compare_digest(str(datos.get("pass") or ""), PASS):
        raise HTTPException(401, "Contraseña incorrecta")
    exp = int(time.time()) + VIDA
    # Secure sólo si de verdad vamos por https: por la LAN (http://192.168.1.70:8082)
    # el navegador tiraría la cookie y no habría forma de entrar
    https = request.headers.get("x-forwarded-proto", request.url.scheme) == "https"
    response.set_cookie(
        COOKIE, f"{exp}.{firma(exp)}",
        max_age=VIDA, httponly=True, samesite="lax", secure=https, path="/",
    )
    return {"ok": True}


@app.post("/api/logout")
def logout(response: Response):
    response.delete_cookie(COOKIE, path="/")
    return {"ok": True}


# ---------- ajustes de cada usuario (ajustes.json, junto a su data.json) ----------
# Fuera de data.json a propósito: las páginas guardan el estado entero y aquí no tienen nada que pisar.
AJUSTES = DB.with_name("ajustes.json")
MODULOS = ("habitos", "pendientes", "entreno", "salud", "gastos", "documentos", "inversiones")
# los que llegaron después: apagados hasta que cada uno los encienda (a Aitana no le sale Inversiones vacía)
APAGADOS = {"inversiones"}
# minutos al día por app (Ajustes los cambia): al abrirla dice cuánto queda y al pasarse avisa por Telegram
LIMITES = {"Instagram": 30, "YouTube": 45, "TikTok": 30, "Reddit": 20, "BrawlStars": 30}
MASCOTA = {"semilla": (1, 9999, 14), "grumos": (0, .5, .2), "pera": (0, 1, .35), "cola": (-24, 24, -12), "flecos": (2, 6, 4),
           "fleco": (2, 14, 10), "ancho": (20, 36, 26), "alto": (50, 90, 73), "ojoI": (2, 8, 4.5), "ojoD": (2, 8, 4.5),
           "sep": (8, 26, 14), "ojosY": (.15, .6, .38)}


def conectada(m):
    """Gastos es otra app: sin su clave en el .env, esta instancia no puede llegar a ella."""
    return m not in OTRAS or bool(os.getenv(OTRAS[m][2]))


def limpia_ajustes(v):
    v, mods, mas = dct(v), dct(dct(v).get("modulos")), dct(dct(v).get("mascota"))
    color = str(mas.get("color") or "")
    return {"nombre": " ".join(str(v.get("nombre") or "").split())[:30],
            "modulos": {m: {c: conectada(m) and (dct(mods.get(m)).get(c) is True if m in APAGADOS else dct(mods.get(m)).get(c) is not False)
                         for c in ("activo", "barra")} for m in MODULOS},
            "mascota": {**{k: d if (n := real(mas.get(k), lo, hi)) is None else n for k, (lo, hi, d) in MASCOTA.items()},
                        "tipo": "flor" if mas.get("tipo") == "flor" else "fantasma",
                        "color": color if re.fullmatch(r"#[0-9a-fA-F]{6}", color) else "#CDE77F",
                        "extra": mas.get("extra") if mas.get("extra") in ("lazo", "gorro", "gafas") else "",
                        "rubor": mas.get("rubor") is True, "paseo": mas.get("paseo") is not False},
            # sonidos sutiles de la web (tom.js): solo si se activan a propósito
            "sonidos": v.get("sonidos") is True,
            # sin la clave, los de siempre; con ella aunque esté vacía (es que no quiere ninguno)
            "limites": {" ".join(str(k).split())[:30]: int(n) for k, x in list(dct(v.get("limites")).items())[:30]
                        if (n := real(x, 1, 600)) is not None} if isinstance(v.get("limites"), dict) else dict(LIMITES),
            "apariencia": limpia_apariencia(v.get("apariencia")),
            "disposicion": limpia_disposicion(v.get("disposicion"))}


# ---------- apariencia (Ajustes → Apariencia) y orden de las secciones de cada pantalla ----------
# El catálogo (paletas, acentos, fuentes…) es ~/estilo/apariencia.json, copiado a static/ por aplica.sh; lo leen
# calma.js y Tom. Aquí solo se guarda qué eligió y se comprueba que exista. Gastos y limpieza lo leen de
# GET /api/apariencia de cada una (que mira este mismo ajustes.json), así todo se ve igual.
CATALOGO = HERE / "static" / "apariencia.json"
ID = re.compile(r"[a-z0-9-]{1,40}")


def catalogo():
    try:
        return json.loads(CATALOGO.read_text("utf-8"))
    except Exception:
        return {"defecto": {"modo": "sistema", "paleta": "hormigon", "acento": "salvia", "fuente": "instrument",
                            "esquinas": "suaves", "fondo": "sutil"}}


HEX = re.compile(r"#[0-9a-fA-F]{6}")


def limpia_apariencia(v):
    """{tema, modo, base, acento, fuente, titulos, esquinas, fondo, aparato}: base y acento son colores libres (#RRGGBB);
    el tema es solo de dónde salió (si luego cambias algo, se queda en «propio» en la web y en Tom). El aparato
    (calma | hardware) es la carcasa entera y va aparte del tema."""
    v, c = dct(v), catalogo()
    d = dict(c["defecto"])
    d.pop("paleta", None)
    ids = lambda lista: {x["id"] for x in c.get(lista, [])}
    if v.get("tema") in ids("temas") | {"propio"}:
        d["tema"] = v["tema"]
    for k in ("base", "acento"):
        if HEX.fullmatch(str(v.get(k) or "")):
            d[k] = v[k].upper()
    # oficinista: el personaje de arriba a la derecha con el aparato Oficina (gato, técnico, fontanero o inversor)
    for k, lista in (("fuente", "fuentes"), ("titulos", "fuentes"), ("esquinas", "esquinas"), ("fondo", "fondos"), ("aparato", "aparatos"),
                     ("oficinista", "oficinistas")):
        if v.get(k) in ids(lista):
            d[k] = v[k]
    if v.get("modo") in ("sistema", "claro", "oscuro"):
        d["modo"] = v["modo"]
    # los colores del personaje de la oficina (de la lista del catálogo; "" = los suyos de siempre)
    colores = c.get("oficina_colores", {})
    for k, lista in (("of_piel", "piel"), ("of_pelo", "pelo"), ("of_ropa", "ropa")):
        x = str(v.get(k) or "").upper()
        d[k] = x if x in colores.get(lista, []) else ""
    # una página vieja (de la copia del service worker) no manda aparato: que lo ponga el tema
    if "aparato" not in v:
        d["aparato"] = next((x.get("aparato", "calma") for x in c.get("temas", []) if x["id"] == d["tema"]), d["aparato"])
    return d


def limpia_disposicion(v):
    """{pantalla: {orden: [id…], ocultos: [id…]}}: el orden y lo escondido de las secciones de cada pantalla."""
    fuera = {}
    for pantalla, x in list(dct(v).items())[:40]:
        if not ID.fullmatch(str(pantalla)):
            continue
        x = dct(x)
        ids = lambda l: list(dict.fromkeys(str(i) for i in (l if isinstance(l, list) else []) if ID.fullmatch(str(i))))[:60]
        fuera[pantalla] = {"orden": ids(x.get("orden")), "ocultos": ids(x.get("ocultos"))}
    return fuera


def lee_ajustes():
    return limpia_ajustes(json.loads(AJUSTES.read_text("utf-8")) if AJUSTES.exists() else {})


@app.get("/api/ajustes")
def get_ajustes(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return {**lee_ajustes(), "sin_app": [m for m in MODULOS if not conectada(m)]}


@app.get("/api/apariencia")
def get_apariencia(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Lo que necesita calma.js en cada página: la apariencia y el orden de las secciones."""
    exige(todo_sesion, authorization)
    a = lee_ajustes()
    return {"apariencia": a["apariencia"], "disposicion": a["disposicion"]}


@app.post("/api/apariencia")
def post_apariencia(x: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Cambia solo apariencia y/o disposición (lo que no venga se queda como estaba)."""
    exige(todo_sesion, authorization)
    a = lee_ajustes()
    if "apariencia" in x:
        a["apariencia"] = x["apariencia"]
    if "disposicion" in x:
        a["disposicion"] = x["disposicion"]
    limpio = limpia_ajustes(a)
    guarda(AJUSTES, json.dumps(limpio, ensure_ascii=False))
    return {"apariencia": limpio["apariencia"], "disposicion": limpio["disposicion"]}


@app.post("/api/ajustes")
def post_ajustes(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    viejo = lee_ajustes()
    # quien no mande apariencia o disposición (una versión vieja de ajustes.html, Tom) no las borra
    a = {**a, **{k: viejo[k] for k in ("apariencia", "disposicion") if k not in dct(a)}}
    limpio = limpia_ajustes(a)
    guarda(AJUSTES, json.dumps(limpio, ensure_ascii=False))
    return limpio


def version():
    """Cambia con cada escritura de data.json. No es ETag: Cloudflare debilita los ETag al comprimir."""
    return str(DB.stat().st_mtime_ns) if DB.exists() else "0"


@app.get("/api/state")
def get_state(response: Response, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    response.headers["X-Version"] = version()
    return clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else EMPTY


@app.put("/api/state")
def put_state(state: dict, response: Response, todo_sesion: str = Cookie(None), authorization: str = Header(None),
              x_version: str = Header(None)):
    exige(todo_sesion, authorization)
    # una pestaña abierta desde antes guardaba su copia vieja encima de lo hecho en otro sitio (pasó el 28/10).
    # Sin cabecera (el bot, los scripts: leen y escriben en el acto) se guarda como siempre.
    if x_version and x_version != version():
        raise HTTPException(409, "El estado ha cambiado en otro sitio")
    # un cliente que aún no conoce los descansos (una pestaña vieja, una app sin actualizar) no los borra
    if DB.exists() and (falta := [k for k in ("descansos", "vacaciones", "comodines") if k not in dct(state)]):
        viejo = dct(json.loads(DB.read_text("utf-8")))
        state = {**state, **{k: viejo[k] for k in falta if k in viejo}}
    state = clean(state)
    guarda(DB, json.dumps(state, ensure_ascii=False))
    response.headers["X-Version"] = version()
    return state


# ---------- marcar un hábito sin el estado entero ----------
# Dice cómo queda el hábito ese día, no «cámbialo»: una marca hecha sin red puede llegar tarde o dos
# veces sin estropear nada, y no lleva X-Version porque no pisa nada más (static/sinred.js).
@app.post("/api/marca")
def marca_habito(a: dict, response: Response, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    dia, h = day(a.get("dia")), str(a.get("id") or "")
    if not dia:
        raise HTTPException(400, "Falta el día")
    antes = version()
    estado = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    l = set(estado["log"].get(dia, [])) - {h}
    estado["log"][dia] = sorted(l | {h} if a.get("hecho") else l)
    estado = clean(estado)   # un hábito borrado mientras esperaba se cae aquí
    guarda(DB, json.dumps(estado, ensure_ascii=False))
    # con «antes» la página sabe si nadie más escribió entre medias y puede quedarse la versión nueva
    response.headers["X-Version"] = version()
    return {"dia": dia, "hechos": estado["log"].get(dia, []), "antes": antes, "version": version()}


# ---------- rutinas guiadas a medias (guias.py) ----------
# Como /api/marca: dice cómo queda (se queda la vez que más del día), sin X-Version; la web y Tom lo mandan al salir
# del reproductor a medias y al acabar.
@app.post("/api/guia")
def apunta_guia(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    dia, rid = day(a.get("dia")), str(a.get("rutina") or "")[:24]
    if not dia or not rid:
        raise HTTPException(400, "Falta el día o la rutina")
    out = {}

    def pon(s):
        if not any(r["id"] == rid for r in s["rutinas"]):
            raise HTTPException(404, "No existe esa rutina")
        total = max(1, entero(a.get("total"), 1, 7200, 1))
        out["pct"] = guias.apunta(s, dia, rid, entero(a.get("hecho"), 0, total, 0), total,
                                  entero(a.get("pasos"), 0, 30, 0), entero(a.get("de"), 0, 30, 0))
    cambia_estado(pon)
    s = clean(dct(json.loads(DB.read_text("utf-8"))))
    return {"dia": dia, "rutina": rid, "pct": out.get("pct", 0), "guia": s["guias"].get(dia, {}).get(rid)}


# ---------- rachas: descansos, vacaciones y comodines sin el estado entero ----------
# Como /api/marca: dicen cómo queda (idempotentes), sin X-Version, así que Tom los manda desde la cola sin red.
cerrojo_estado = threading.Lock()


def cambia_estado(fn):
    with cerrojo_estado:
        s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
        fn(s)
        s = clean(s)
        guarda(DB, json.dumps(s, ensure_ascii=False))
    return rachas(s, date.today().isoformat())


@app.get("/api/rachas")
def get_rachas(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Las rachas de hoy (racha, en juego, libre, hito siguiente, días de las últimas 6 semanas), comodines y vacaciones."""
    exige(todo_sesion, authorization)
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    return rachas(s, date.today().isoformat())


@app.post("/api/descanso")
def post_descanso(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{id? (sin id o "*" = todos), dia? (hoy), quita?}: ese día el hábito descansa y su racha no se rompe."""
    exige(todo_sesion, authorization)
    dia, hid = day(a.get("dia")) or date.today().isoformat(), str(a.get("id") or "*")

    def aplica(s):
        if hid != "*" and hid not in {h["id"] for h in s["habits"]}:
            raise HTTPException(404, "Ese hábito ya no existe")
        l = set(s["descansos"].get(dia, [])) - {hid}
        s["descansos"][dia] = sorted(l if a.get("quita") else l | {hid})
    return cambia_estado(aplica)


@app.post("/api/comodin")
def post_comodin(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{dia? (hoy), quita?}: gasta (o devuelve) un comodín ese día, que congela todas las rachas. {al_mes}: cuántos hay al mes."""
    exige(todo_sesion, authorization)
    hoy = date.today().isoformat()
    dia = day(a.get("dia")) or hoy

    def aplica(s):
        if "al_mes" in a:
            s["comodines"]["al_mes"] = entero(a.get("al_mes"), 0, 10, s["comodines"]["al_mes"])
            if "dia" not in a:
                return
        usados = set(s["comodines"]["usados"])
        if a.get("quita"):
            usados.discard(dia)
        elif dia not in usados:
            if dia > hoy or dia[:7] != hoy[:7]:
                raise HTTPException(400, "Solo se puede gastar un comodín en un día de este mes que ya haya llegado")
            if rachas(s, hoy)["comodines"]["quedan"] <= 0:
                raise HTTPException(409, "No te quedan comodines este mes")
            usados.add(dia)
        s["comodines"]["usados"] = sorted(usados)
    return cambia_estado(aplica)


@app.post("/api/vacaciones")
def post_vacaciones(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{desde, hasta, habitos? ([] = todos), motivo? (vacaciones|enfermedad|descanso), id?}: crea o cambia un periodo
    en el que no se exige nada y las rachas se congelan. {id, quita: true}: lo borra."""
    exige(todo_sesion, authorization)
    pid = str(a.get("id") or "")[:24]

    def aplica(s):
        otros = [p for p in s["vacaciones"] if p["id"] != pid]
        if a.get("quita"):
            s["vacaciones"] = otros
            return
        nuevo = periodos([{**a, "id": pid or f"v{int(time.time() * 1000) % 10**10}"}], {h["id"] for h in s["habits"]})
        if not nuevo:
            raise HTTPException(400, "Faltan las fechas (desde ≤ hasta, como mucho un año) o los hábitos no existen")
        s["vacaciones"] = otros + nuevo
    return cambia_estado(aplica)


# ---------- el móvil: cuánto rato en cada app ----------
# Atajos avisa al abrir y al cerrar cada app que quieres vigilar (Instagram, YouTube, TikTok...): de un aviso al
# otro es el rato dentro, porque Tiempo de uso no se puede leer desde Atajos. Va en su propio fichero, junto a
# data.json: son muchos avisos al día y no deben chocar (409) con lo que guardes en la web. Si se abre una app con
# otra aún abierta (se perdió su cierre), la otra se cierra ahí; y un rato se corta a las 2 h, por si falla un cierre.
PANTALLA = DB.with_name("pantalla.json")
MAX_RATO = 2 * 3600
PAREJA = 3   # s entre el «abre» y el «cierra» de una misma apertura (en los avisos reales, 0 o 1)
cerrojo_pantalla = threading.Lock()


def lee_pantalla():
    try:
        p = dct(json.loads(PANTALLA.read_text("utf-8")))
    except (OSError, ValueError):
        p = {}
    return {"dias": dct(p.get("dias")), "abierta": p.get("abierta") if isinstance(p.get("abierta"), dict) else None,
            "calla": p.get("calla") if isinstance(p.get("calla"), dict) else None,
            "eventos": p.get("eventos") if isinstance(p.get("eventos"), list) else [],
            "ladrillo": p.get("ladrillo") if isinstance(p.get("ladrillo"), list) else []}


# ---------- Ladrillo: ratos con las distracciones bloqueadas ----------
# En Tom, acercar el móvil a la pegatina NFC (automatización de Atajos → acción «Ladrillo») activa el modo: el Freno no
# deja entrar en ninguna app frenada hasta volver a la pegatina. Al desactivarlo, Tom manda el rato: {inicio, fin, intentos}
# (epoch en s; intentos = aperturas de apps frenadas que se toparon con el ladrillo; apps = {app: intentos}, opcional).
# Se guarda en pantalla.json.
LADRILLO_MAX = 24 * 3600


def junta_ladrillo(lista, nuevas, hoy):
    """Añade los ratos nuevos sin duplicar (la clave es el inicio: Tom reintenta hasta que el servidor contesta) y
    se queda con el último año, por orden."""
    por_inicio = {int(x["inicio"]): x for x in lista if isinstance(x, dict) and isinstance(x.get("inicio"), (int, float))}
    for x in nuevas if isinstance(nuevas, list) else []:
        x = dct(x)
        try:
            ini, fin, n = int(x.get("inicio")), int(x.get("fin")), int(x.get("intentos") or 0)
        except (TypeError, ValueError):
            continue
        apps = {" ".join(str(k).split())[:30]: int(v) for k, v in list(dct(x.get("apps")).items())[:30]
                if isinstance(v, int) and not isinstance(v, bool) and v > 0}
        if 0 < fin - ini <= LADRILLO_MAX and n >= 0:
            por_inicio[ini] = {"inicio": ini, "fin": fin, "intentos": n, **({"apps": apps} if apps else {})}
    desde = datetime.combine(date.fromisoformat(hoy) - timedelta(days=365), datetime.min.time()).timestamp()
    return sorted((x for x in por_inicio.values() if x["inicio"] >= desde), key=lambda x: x["inicio"])


def resumen_ladrillo(lista, hoy):
    """Segundos por día (cada rato cuenta en el día en que empezó): hoy, los últimos 7 días y la serie de 30."""
    por_dia = {}
    for x in lista:
        d = datetime.fromtimestamp(x["inicio"]).date().isoformat()
        por_dia[d] = por_dia.get(d, 0) + x["fin"] - x["inicio"]
    d0 = date.fromisoformat(hoy)
    d30 = [(d0 - timedelta(days=i)).isoformat() for i in range(29, -1, -1)]
    return {"hoy": por_dia.get(hoy, 0), "semana": sum(por_dia.get(d, 0) for d in d30[-7:]),
            "veces_hoy": sum(1 for x in lista if datetime.fromtimestamp(x["inicio"]).date().isoformat() == hoy),
            "dias30": [{"dia": d, "s": por_dia.get(d, 0)} for d in d30],
            "ultimo": lista[-1] if lista else None}


def apunta_pantalla(p, app_, evento, ahora):
    """abre / cierra / vuelve (la abrió y eligió no entrar). ahora: segundos, como time.time().
    Con la pregunta «¿Entrar?» en el atajo, cada apertura llega como una pareja «abre» + «cierra» en el mismo
    segundo, en cualquier orden (la pregunta tapa la app y salta su automatización de cerrar). Así que:
    - una visita solo empieza con «abre»; su pareja «cierra» (justo antes o justo después, PAREJA s) no cuenta;
    - cualquier otro «cierra» de la app abierta la cierra, aunque sea al segundo (abrir y cerrar al momento);
    - un «cierra» sin nada abierto (iOS repite el cierre al bloquear o al pasar por la multitarea) o de otra app (al
      pasar de A a B, el de A llega tarde) no es nada. Antes empezaban visitas que contaban hasta el siguiente aviso.
    Los últimos avisos quedan en p["eventos"], para ver qué ha mandado el iPhone si algo no cuadra."""
    p["eventos"] = (p.get("eventos") or [])[-199:] + [[round(ahora), app_, evento]]
    def suma(dia, app__, k, v):
        x = p["dias"].setdefault(dia, {}).setdefault(app__, {"n": 0, "s": 0, "no": 0})
        x[k] += v

    def cierra(hasta):
        ab = p["abierta"]
        suma(date.fromtimestamp(ab["desde"]).isoformat(), ab["app"], "s", round(min(max(0, hasta - ab["desde"]), MAX_RATO)))
        p["abierta"] = None

    hoy, ab, cerro = date.fromtimestamp(ahora).isoformat(), p["abierta"], p.get("cerro") or {}
    p.pop("calla", None)   # de la regla de antes
    misma = bool(ab) and ab["app"] == app_
    if evento == "vuelve":   # eligió no entrar: la visita que acababa de empezar no cuenta
        if misma and ahora - ab["desde"] < 120:
            p["abierta"] = None
            suma(date.fromtimestamp(ab["desde"]).isoformat(), app_, "n", -1)
        suma(hoy, app_, "no", 1)
    elif evento == "cierra":
        if misma and not ab.get("par") and ahora - ab["desde"] <= PAREJA:
            ab["par"] = True   # la pareja del «abre» que acaba de llegar
        elif misma:
            cierra(ahora)
        p["cerro"] = {"app": app_, "t": ahora}
    elif misma and ahora - ab["desde"] <= MAX_RATO:
        pass   # un «abre» con ella abierta: la misma visita
    else:
        if ab:
            cierra(ahora)
        par = cerro.get("app") == app_ and 0 <= ahora - cerro.get("t", 0) <= PAREJA   # su «cierra» llegó antes
        p["abierta"] = {"app": app_, "desde": cerro["t"] if par else ahora, "par": par}
        suma(hoy, app_, "n", 1)
    for d in sorted(p["dias"])[:-90]:   # tres meses bastan
        del p["dias"][d]


def resumen_pantalla(p, hoy):
    """Hoy, ayer y los últimos 7 días: segundos en total y por app (de más a menos), y la serie diaria."""
    dias = [(date.fromisoformat(hoy) - timedelta(days=i)).isoformat() for i in range(6, -1, -1)]

    def por_app(ds):
        apps = {}
        for d in ds:
            for a, x in dct(p["dias"].get(d)).items():
                y = apps.setdefault(a, {"app": a, "s": 0, "n": 0, "no": 0})
                for k in ("s", "n", "no"):
                    y[k] += x.get(k, 0)
        return sorted(apps.values(), key=lambda y: (-y["s"], -y["n"]))

    def total(ds):
        apps = por_app(ds)
        return {"s": sum(a["s"] for a in apps), "n": sum(a["n"] for a in apps), "no": sum(a["no"] for a in apps), "apps": apps}
    pasada = [(date.fromisoformat(hoy) - timedelta(days=i)).isoformat() for i in range(13, 6, -1)]
    return {"hoy": total([hoy]), "ayer": total([dias[-2]]), "semana": total(dias), "pasada": total(pasada),
            "serie": [total([d])["s"] for d in dias]}


def rato(s):
    m = round(s / 60)
    return f"{m} min" if m < 60 else f"{m // 60} h {m % 60:02d} min"


@app.post("/api/pantalla")
def pantalla(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    # el iPhone pone mayúscula al escribir («Abre») y a veces un espacio tras la barra: da igual
    app_, evento = " ".join(str(a.get("app") or "").split())[:30], str(a.get("evento") or "").strip().lower()
    if not app_ or evento not in ("abre", "cierra", "vuelve"):
        raise HTTPException(400, "Falta la app, o el evento no es abre, cierra o vuelve")
    hoy = date.today().isoformat()
    with cerrojo_pantalla:
        p = lee_pantalla()
        antes, antes_total = dct(dct(p["dias"].get(hoy)).get(app_)).get("s", 0), segundos_dia(p, hoy)
        apunta_pantalla(p, app_, evento, time.time())
        guarda(PANTALLA, json.dumps(p, ensure_ascii=False))
    try:   # el hábito del móvil: si hoy se acaba de pasar, se pierde y avisa; los días cerrados se marcan
        for h, lim in aplica_movil(p, hoy)["pasado"].items():
            if antes_total <= lim < segundos_dia(p, hoy):
                telegram_todo(f"📵 Hoy ya llevas {rato(segundos_dia(p, hoy))} de móvil inútil: «{h}» de hoy no sale.")
    except Exception as e:
        print("hábito del móvil:", e, flush=True)
    x = next((y for y in resumen_pantalla(p, hoy)["hoy"]["apps"] if y["app"] == app_), None)
    lim = limite(app_)
    if lim and x and antes < lim * 60 <= x["s"]:   # se acaba de pasar (al cerrar la app): una vez al día
        telegram_todo(f"⛔ Hoy ya llevas {rato(x['s'])} de {app_}: tu límite es de {lim} min.")
    return {"texto": texto_pantalla(app_, x, lim)}


# ---------- el hábito del móvil, solo ----------
# Un hábito con «móvil» y un tiempo en el nombre («> 2 horas de móvil inútil») se marca con lo que cuenta
# pantalla.json, que son las apps que vigila el atajo: hecho el día que no se pasó de ese tiempo. Hoy solo se puede
# perder (al pasarse); los días ya cerrados se marcan o desmarcan según lo que hubo, aunque se tocaran a mano. Sin
# ningún aviso del atajo ese día ni el siguiente no se toca: puede que el atajo no funcionara, y no se da por bueno.
def habitos_movil(habits):
    """id -> (nombre, segundos) de los hábitos del móvil."""
    out = {}
    for h in habits:
        n = h["n"].lower()
        m = re.search(r"(\d+(?:[.,]\d+)?)\s*(h\b|horas?|min)", n)
        if m and re.search(r"m[oó]vil", n):
            out[h["id"]] = (h["n"], float(m[1].replace(",", ".")) * (60 if m[2] == "min" else 3600))
    return out


def segundos_dia(p, d):
    return sum(x.get("s", 0) for x in dct(p["dias"].get(d)).values())


def revisa_movil(s, p, hoy, dias=8):
    """Lo que hay que cambiar en el log: [(día, id, hecho)], de hoy hacia atrás."""
    cambios = []
    for i in range(dias):
        d = (date.fromisoformat(hoy) - timedelta(days=i)).isoformat()
        ant, sig = ((date.fromisoformat(d) + timedelta(days=k)).isoformat() for k in (-1, 1))
        # medido: con avisos ese día, o sin ninguno pero con el atajo funcionando el día antes y el siguiente
        medido = d in p["dias"] or (ant in p["dias"] and sig in p["dias"])
        for hid, (_, lim) in habitos_movil(s["habits"]).items():
            if segundos_dia(p, d) > lim:
                hecho = False
            elif i == 0 or not medido:
                continue
            else:
                hecho = True
            if (hid in s["log"].get(d, [])) != hecho:
                cambios.append((d, hid, hecho))
    return cambios


cerrojo_movil = threading.Lock()


def aplica_movil(p, hoy):
    """Revisa y guarda. Devuelve los cambios y, de cada hábito del móvil, su límite en segundos."""
    with cerrojo_movil:
        if not DB.exists():
            return {"cambios": [], "pasado": {}}
        s = clean(dct(json.loads(DB.read_text("utf-8"))))
        cambios = revisa_movil(s, p, hoy)
        for d, hid, hecho in cambios:
            l = set(s["log"].get(d, [])) - {hid}
            s["log"][d] = sorted(l | {hid} if hecho else l)
        if cambios:
            guarda(DB, json.dumps(clean(s), ensure_ascii=False))
    return {"cambios": cambios, "pasado": {n: lim for n, lim in habitos_movil(s["habits"]).values()}}


@app.post("/api/movil/revisa")
def revisa_habito_movil(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Para el resumen de la mañana: cierra el día de ayer aunque hoy aún no haya llegado ningún aviso del atajo."""
    exige(todo_sesion, authorization)
    p, hoy = lee_pantalla(), date.today().isoformat()
    r = aplica_movil(p, hoy)
    ayer = (date.fromisoformat(hoy) - timedelta(days=1)).isoformat()
    return {"cambios": r["cambios"], "ayer": {"s": segundos_dia(p, ayer), "medido": ayer in p["dias"] or hoy in p["dias"],
                                              "habitos": [{"n": n, "lim": lim} for n, lim in r["pasado"].items()]}}


def limite(app_):
    return {k.lower(): n for k, n in lee_ajustes()["limites"].items()}.get(app_.lower())


def texto_pantalla(app_, x, lim):
    """El aviso al abrir una app (lo enseña el atajo): cuánto lleva hoy y, si tiene límite, cuánto le queda."""
    if not x:
        return app_
    t = f"{app_} hoy: {x['n']} {'vez' if x['n'] == 1 else 'veces'}, {rato(x['s'])}"
    if not lim:
        return t
    queda = lim * 60 - x["s"]
    if queda >= 60:
        return f"{t}. Te quedan {rato(queda)} de {lim} min"
    if queda > 0:
        return f"{t}. Te queda menos de 1 min de {lim}"
    return f"⛔ {t}: " + ("has llegado a tu límite" if -queda < 60 else f"te has pasado {rato(-queda)} de tu límite") + f" ({lim} min)"


TELEGRAM_ENV = os.getenv("TODO_TELEGRAM_ENV")   # el .env del bot de Telegram (solo en la app de Yago)


def telegram_todo(texto):
    """Un aviso por el bot, en un hilo para no frenar la respuesta. Sin TODO_TELEGRAM_ENV, nada."""
    if not TELEGRAM_ENV:
        return

    def manda():
        try:
            e = {k.strip(): v.strip().strip('"') for k, v in
                 (l.split("=", 1) for l in Path(TELEGRAM_ENV).read_text().splitlines() if "=" in l)}
            req = urllib.request.Request(f"https://api.telegram.org/bot{e['TELEGRAM_TOKEN']}/sendMessage",
                                         json.dumps({"chat_id": e["TELEGRAM_USER_ID"], "text": texto}).encode(),
                                         {"Content-Type": "application/json"})
            urllib.request.urlopen(req, timeout=20).close()
        except Exception as ex:
            print("telegram:", ex, flush=True)
    threading.Thread(target=manda, daemon=True).start()


# ---------- uso (uso.py): qué usas, qué no y cuándo ----------
VERSIONADO = re.compile(r"\d+\.\d+\.\d+")


@app.middleware("http")
async def cache_estaticos(request: Request, call_next):
    """Lo que lleva versión en la URL (?v= de aplica.sh, o anime-4.5.0.min.js) no cambia nunca: que el navegador no
    vuelva a preguntar (la misma regla que «fijo» en sw.js). Sirve donde no hay service worker: la vista web de Tom."""
    r = await call_next(request)
    p = request.url.path
    if r.status_code == 200 and not p.startswith("/api/") and ("v" in request.query_params or VERSIONADO.search(p)):
        r.headers["Cache-Control"] = "public, max-age=31536000, immutable"
    return r


@app.middleware("http")
async def apunta_uso(request: Request, call_next):
    r = await call_next(request)
    try:
        uso.de_peticion(request.method, request.url.path, request.headers.get("user-agent"),
                        request.client.host if request.client else "", r.status_code)
    except Exception:
        pass
    return r


@app.on_event("startup")
def poda_uso():
    uso.poda()


@app.post("/api/uso")
def apunta_uso_tom(a: dict, request: Request, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Tom: {que} al abrir una pantalla (pinta su copia sin pedir nada al servidor): la ruta de la sección
    («/inversiones.html», con el mismo nombre que en la web) o un nombre («inversiones:explorar»)."""
    exige(todo_sesion, authorization)
    que = " ".join(str(a.get("que") or "").split())[:60]
    if que.startswith("/"):
        que = uso.funcion(que.split("?")[0]) or que
    if que:
        uso.apunta(que, uso.cliente(request.headers.get("user-agent"), request.client.host if request.client else ""))
    return {"ok": True}


@app.get("/api/uso")
def informe_uso(dias: int = 30, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return uso.informe(max(1, min(dias, 365)))


@app.post("/api/pantalla/dias")
def pantalla_dias(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """El Freno de Tom manda lo que lleva contado en el iPhone: {dias: {día: {app: {n, s}}}}. Desde el 12/11 los
    ratos los cuenta Tom (automatizaciones «Frenar app» y «App cerrada»), no el atajo de abre/cierra. Lo de Tom
    manda en las apps que trae; un día sin apps es un día medido sin uso. Luego se revisa el hábito del móvil."""
    exige(todo_sesion, authorization)
    hoy = date.today().isoformat()
    desde = (date.fromisoformat(hoy) - timedelta(days=30)).isoformat()
    with cerrojo_pantalla:
        p = lee_pantalla()
        for d, apps in dct(a.get("dias")).items():
            if not (isinstance(d, str) and len(d) == 10 and desde <= d <= hoy):
                continue
            dia = dct(p["dias"].get(d))
            claves = {re.sub(r"\W", "", k.lower()): k for k in lee_ajustes()["limites"]}
            for nombre, x in dct(apps).items():
                x = dct(x)
                nombre = claves.get(re.sub(r"\W", "", str(nombre).lower()), nombre)   # «Brawl Stars» de Tom = «BrawlStars» del límite
                s = int(x.get("s") or 0)
                if 0 <= s < 24 * 3600:
                    dia[" ".join(str(nombre).split())[:30]] = {"n": int(x.get("n") or 0), "s": s, "no": int(x.get("no") or 0)}
            p["dias"][d] = dia
        guarda(PANTALLA, json.dumps(p, ensure_ascii=False))
    r = aplica_movil(p, hoy)
    return {"cambios": r["cambios"]}


@app.post("/api/ladrillo")
def ladrillo(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Tom manda los ratos de Ladrillo que aún no ha entregado: {sesiones: [{inicio, fin, intentos}]}."""
    exige(todo_sesion, authorization)
    hoy = date.today().isoformat()
    with cerrojo_pantalla:
        p = lee_pantalla()
        p["ladrillo"] = junta_ladrillo(p["ladrillo"], a.get("sesiones"), hoy)
        guarda(PANTALLA, json.dumps(p, ensure_ascii=False))
    return resumen_ladrillo(p["ladrillo"], hoy)


@app.get("/api/pantalla")
def get_pantalla(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    p, hoy = lee_pantalla(), date.today().isoformat()
    r, lims = resumen_pantalla(p, hoy), lee_ajustes()["limites"]
    dias = [(date.fromisoformat(hoy) - timedelta(days=i)).isoformat() for i in range(1, 8)]   # sin hoy: está a medias
    # cuántos de los últimos 7 días se pasó de cada límite
    r["excesos"] = {a: sum(dct(dct(p["dias"].get(d)).get(a)).get("s", 0) > n * 60 for d in dias) for a, n in lims.items()}
    r["limites"] = lims
    # para Salud → Móvil: los últimos 30 días (None si ese día no llegó nada) y el límite del hábito del móvil
    d30 = [(date.fromisoformat(hoy) - timedelta(days=i)).isoformat() for i in range(29, -1, -1)]
    r["dias30"] = [{"dia": d, "s": segundos_dia(p, d) if d in p["dias"] else None} for d in d30]
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    r["limite_habito"] = next((lim for _, lim in habitos_movil(s["habits"]).values()), None)
    r["ladrillo"] = resumen_ladrillo(p["ladrillo"], hoy)
    return r


# ---------- escalada: los vídeos que se analizan ----------
# El atajo «Analizar escalada» (Compartir desde Fotos) sube aquí cada vídeo, en crudo, con lo demás en la URL: no es
# nada sensible y en Atajos es lo más fácil de montar. Va a ~/escalada/entrada/<intento>/ y lo coge escalada.service
# (~/escalada/worker.py), que lo analiza y manda el resultado por Telegram. Solo la instancia con TODO_ESCALADA.
ESCALADA = Path(os.getenv("TODO_ESCALADA") or "/no/existe")
# en orden: así salen en la app y en la web
COLORES_PRESA = ("amarillo", "naranja", "rojo", "rosa", "morado", "azul", "verde", "blanco", "negro")
# el atajo puede ir en inglés (el iPhone lo está): se aceptan los dos
EN_INGLES = {"yellow": "amarillo", "orange": "naranja", "red": "rojo", "pink": "rosa", "purple": "morado",
             "blue": "azul", "green": "verde", "white": "blanco", "black": "negro"}
COMO_FUE = {"hecho": "hecho", "me cai": "caida", "caida": "caida", "probando": "probando",
            "sent": "hecho", "topped": "hecho", "fell": "caida", "trying": "probando", "projecting": "probando"}


def llano(s):
    return unicodedata.normalize("NFD", str(s or "").lower()).encode("ascii", "ignore").decode().strip()


def id_subida(intento):
    """El intento tal como llega en la URL, sin nada que pueda salirse de su carpeta."""
    intento = re.sub(r"[^\w-]", "", str(intento or ""))[:40]
    if len(intento) < 6:
        raise HTTPException(400, "Falta el intento: en el atajo, la fecha y hora (por ejemplo 20261105-111356)")
    return intento


@app.post("/api/escalada")
async def sube_escalada(request: Request, intento: str = "", angulo: int = 1, quien: str = "Yago", color: str = "",
                        nombre: str = "", resultado: str = "probando", nivel: str = "", todo_sesion: str = Cookie(None),
                        authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    if not ESCALADA.exists():
        raise HTTPException(503, "Esta app no analiza vídeos de escalada")
    intento, color = id_subida(intento), EN_INGLES.get(llano(color), llano(color))
    if color not in COLORES_PRESA:
        raise HTTPException(400, f"«{color}» no es un color de presa: {', '.join(sorted(COLORES_PRESA))}")
    tipo = request.headers.get("content-type", "")
    ext = ".mov" if "quicktime" in tipo else ".m4v" if "m4v" in tipo else ".mp4"
    d = ESCALADA / "entrada" / intento
    d.mkdir(parents=True, exist_ok=True)
    destino, tmp, total = d / f"{max(1, min(angulo, 4))}{ext}", d / f".{angulo}.tmp", 0
    with open(tmp, "wb") as f:   # a disco según llega: un vídeo de 100 MB no pasa entero por la memoria
        async for trozo in request.stream():
            total += len(trozo)
            if total > 300 * 2**20:
                f.close()
                tmp.unlink()
                raise HTTPException(413, "Más de 300 MB: en el atajo, codifícalo a 1080p")
            f.write(trozo)
    if not total:
        tmp.unlink()
        raise HTTPException(400, "Falta el vídeo: en el atajo, el cuerpo de la petición tiene que ser el archivo")
    os.replace(tmp, destino)
    guarda(d / "intento.json", json.dumps({"intento": intento, "quien": " ".join(quien.split())[:30] or "Yago", "color": color,
                                           "nombre": " ".join(nombre.split())[:60],
                                           "resultado": COMO_FUE.get(llano(resultado), "probando"),
                                           "dificultad": dificultad(nivel)}, ensure_ascii=False))
    return {"texto": f"Recibido ({total // 2**20} MB). Te aviso por Telegram cuando esté analizado, en unos minutos."}


# ---------- escalada: la sección de la app ----------
# Lee lo que guarda escalada.service de cada intento (historial/<intento>/, archiva en ~/escalada/worker.py). Los
# fantasmas se piden aquí (fantasmas/<yo>__<otro>.pide) y los monta el servicio, que también los manda por Telegram.
ID_INTENTO = re.compile(r"\d{8}-\d{6}")
FICHEROS_ESCALADA = {"anotado": ("1-anotado-sub.mp4", "1-anotado.mp4"), "beta": ("1-beta.mp4",), "pared": ("1-pared-numerada.jpg",)}


def dificultad(v):
    """El nivel de la ruta, del 1 al 10, o None."""
    n = real(str(v or "").replace(",", "."), 1, 10)
    return None if n is None else round(n)


def dir_intento(i):
    d = ESCALADA / "historial" / i
    if not ID_INTENTO.fullmatch(i) or not (d / "intento.json").exists():
        raise HTTPException(404, "No hay ese intento")
    return d


def ficha_intento(d):
    m = json.loads((d / "intento.json").read_text("utf-8"))
    c, cifras = dct(m.get("coach")), dct((m.get("angulos") or [{}])[0].get("cifras"))
    fantasmas = {f.stem.removeprefix("fantasma-"): "listo" for f in d.glob("fantasma-*.mp4")}
    for f in (ESCALADA / "fantasmas").glob(f"{d.name}__*"):
        otro = f.stem.split("__")[1]
        if f.suffix == ".pide":
            fantasmas[otro] = "preparando"
        elif f.suffix == ".error" and otro not in fantasmas:
            fantasmas[otro] = f.read_text("utf-8")[:200]
    return {"intento": d.name, **{k: m.get(k) or "" for k in ("quien", "color", "nombre", "resultado")},
            "dificultad": m.get("dificultad"), "resumen": c.get("resumen") or "", "caida": c.get("caida") or "",
            **{k: [str(x) for x in c.get(k) or []] for k in ("bien", "mal", "consejos")},
            "cifras": {k: cifras.get(k) for k in ("duracion_s", "movimientos_mano", "brazo_estirado_colgado_pct", "apoyos_pie")},
            "hay": [k for k, fs in FICHEROS_ESCALADA.items() if any((d / f).exists() for f in fs)],
            "fantasma": (d / "1-pared.jpg").exists(), "fantasmas": fantasmas}


@app.get("/api/escalada")
def lista_escalada(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    h = ESCALADA / "historial"
    ds = sorted((d for d in h.iterdir() if (d / "intento.json").exists()), reverse=True) if h.exists() else []
    return {"activa": ESCALADA.exists(), "intentos": [ficha_intento(d) for d in ds], "pendientes": pendientes_escalada(ds),
            "colores": list(COLORES_PRESA), "quien": "Yago"}   # no el nombre de Ajustes («Yago!»): el worker compara con «yago»


# ---------- escalada: la vista previa del iPhone ----------
# Mientras el vídeo sube, la app de iPhone (Tom) saca el esqueleto con Vision y lo manda aquí: unos cientos de KB que
# la web dibuja hasta que llega el análisis bueno (RTMPose en el PC o MediaPipe en la Pi). Va aparte, en previas/, y
# no en entrada/<intento>/: el worker mira las horas de esa carpeta para saber si ha acabado de llegar y la borra a las 4.
MAX_PREVIA = 2 * 2**20
PUNTOS_PREVIA = 19   # los de VNHumanBodyPoseObservation, en el orden de Escalada.swift


def dir_previas():
    return ESCALADA / "previas"


def cifra(v):
    """Un número JSON de verdad (no bool, no NaN), redondeado, o None."""
    if isinstance(v, bool) or not isinstance(v, (int, float)) or v != v or abs(v) > 1e6:
        return None
    return round(float(v), 4)


def limpia_previa(d):
    """La previa con su forma fija: {fps, ancho, alto, fotogramas: [[t, cx, cy, [[x, y, c] × 19]]], meta, primero?}.
    Coordenadas normalizadas (0-1, y hacia abajo); cx, cy None si no se vio el cuerpo."""
    mal = HTTPException(400, "La vista previa no tiene la forma esperada")
    if not isinstance(d, dict):
        raise mal
    fps, ancho, alto, fs = real(d.get("fps"), 0.1, 60), real(d.get("ancho"), 1, 10000), real(d.get("alto"), 1, 10000), d.get("fotogramas")
    if None in (fps, ancho, alto) or not isinstance(fs, list) or not 0 < len(fs) <= 600:
        raise mal
    fotos = []
    for f in fs:
        if not isinstance(f, list) or len(f) != 4 or not isinstance(f[3], list) or len(f[3]) != PUNTOS_PREVIA:
            raise mal
        if cifra(f[0]) is None or any(not isinstance(p, list) or len(p) != 3 for p in f[3]):
            raise mal
        fotos.append([max(0, cifra(f[0])), cifra(f[1]), cifra(f[2]), [[cifra(x) or 0 for x in p] for p in f[3]]])
    m = dct(d.get("meta"))
    color = EN_INGLES.get(llano(m.get("color")), llano(m.get("color")))
    r = {"fps": fps, "ancho": round(ancho), "alto": round(alto), "fotogramas": fotos,
         "meta": {"color": color if color in COLORES_PRESA else "", "nombre": " ".join(str(m.get("nombre") or "").split())[:60],
                  "quien": " ".join(str(m.get("quien") or "").split())[:30],
                  "resultado": COMO_FUE.get(llano(m.get("resultado")), "probando")}}
    primero = d.get("primero")   # el primer fotograma, pequeño, para dibujar encima
    if isinstance(primero, str) and primero.startswith("data:image/jpeg;base64,") and len(primero) < 400_000:
        r["primero"] = primero
    return r


def pendientes_escalada(hechos):
    """Lo que aún no está en historial/: subiendo (solo ha llegado la vista previa), analizando o con error."""
    hechos, r = {d.name for d in hechos}, {}
    e = ESCALADA / "entrada"
    for d in e.iterdir() if e.exists() else []:
        if d.name in hechos or not ID_INTENTO.fullmatch(d.name) or not (d / "intento.json").exists():
            continue
        try:
            m = json.loads((d / "intento.json").read_text("utf-8"))
        except ValueError:
            continue
        error = (d / "error").read_text("utf-8")[:200] if (d / "error").exists() else ""
        r[d.name] = {"intento": d.name, **{k: m.get(k) or "" for k in ("quien", "color", "nombre", "resultado")},
                     "dificultad": m.get("dificultad"), "estado": "error" if error else "analizando", "error": error}
    for p in dir_previas().glob("*.json") if dir_previas().exists() else []:
        if p.stem in hechos or not ID_INTENTO.fullmatch(p.stem):
            continue
        if p.stem not in r:
            if time.time() - p.stat().st_mtime > 6 * 3600:   # el vídeo nunca llegó
                continue
            try:
                m = dct(json.loads(p.read_text("utf-8")).get("meta"))
            except ValueError:
                continue
            r[p.stem] = {"intento": p.stem, **{k: m.get(k) or "" for k in ("quien", "color", "nombre", "resultado")},
                         "dificultad": None, "estado": "subiendo", "error": ""}
        r[p.stem]["previa"] = True
    return [{"previa": False, **x} for _, x in sorted(r.items(), reverse=True)]


@app.post("/api/escalada/{intento}/previa")
async def sube_previa(intento: str, request: Request, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    if not ESCALADA.exists():
        raise HTTPException(503, "Esta app no analiza vídeos de escalada")
    intento = id_subida(intento)
    if int(request.headers.get("content-length") or 0) > MAX_PREVIA:
        raise HTTPException(413, "La vista previa pasa de 2 MB")
    cuerpo = b""
    async for trozo in request.stream():
        cuerpo += trozo
        if len(cuerpo) > MAX_PREVIA:
            raise HTTPException(413, "La vista previa pasa de 2 MB")
    try:
        d = json.loads(cuerpo)
    except ValueError:
        raise HTTPException(400, "La vista previa no es JSON")
    previa = limpia_previa(d)
    dir_previas().mkdir(exist_ok=True)
    for p in dir_previas().glob("*.json"):   # las viejas sobran: para entonces ya está el análisis bueno
        if time.time() - p.stat().st_mtime > 60 * 86400:
            p.unlink(missing_ok=True)
    guarda(dir_previas() / f"{intento}.json", json.dumps(previa, ensure_ascii=False, separators=(",", ":")))
    return {"texto": f"Vista previa guardada ({len(previa['fotogramas'])} fotogramas)"}


@app.get("/api/escalada/{intento}/previa")
def lee_previa(intento: str, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Antes que /api/escalada/{intento}/{que}: si no, «previa» acabaría allí como un fichero que no existe."""
    exige(todo_sesion, authorization)
    p = dir_previas() / f"{id_subida(intento)}.json"
    if not p.exists():
        raise HTTPException(404, "No hay vista previa de ese intento")
    return FileResponse(p, media_type="application/json")


@app.get("/api/escalada/{intento}/{que}")
def fichero_escalada(intento: str, que: str, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Un vídeo o la pared de un intento. FileResponse sirve por trozos (Range): Safari lo necesita para el vídeo."""
    exige(todo_sesion, authorization)
    d = dir_intento(intento)
    fs = (f"{que}.mp4",) if que.startswith("fantasma-") and ID_INTENTO.fullmatch(que[9:]) else FICHEROS_ESCALADA.get(que, ())
    f = next((d / x for x in fs if (d / x).exists()), None)
    if not f:
        raise HTTPException(404, "No está")
    return FileResponse(f)


@app.post("/api/escalada/{intento}/bloque")
def bloque_escalada(intento: str, a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Cómo se llama el bloque (los intentos con el mismo nombre van juntos) y su nivel."""
    exige(todo_sesion, authorization)
    d = dir_intento(intento)
    m = json.loads((d / "intento.json").read_text("utf-8"))
    m["nombre"] = " ".join(str(a.get("nombre") or "").split())[:60]
    if "nivel" in a:
        m["dificultad"] = dificultad(a["nivel"])
    guarda(d / "intento.json", json.dumps(m, ensure_ascii=False))
    return ficha_intento(d)


@app.post("/api/escalada/fantasma")
def pide_fantasma(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    yo, otro = dir_intento(str(a.get("yo") or "")), dir_intento(str(a.get("otro") or ""))
    if yo == otro:
        raise HTTPException(400, "Elige otro intento")
    if not (yo / "1-pared.jpg").exists() or not (otro / "1-pared.jpg").exists():
        raise HTTPException(400, "Ese intento es de antes del fantasma: no tiene la pared guardada")
    nombre = lambda d: " ".join(str(json.loads((d / "intento.json").read_text("utf-8")).get("nombre") or "").lower().split())
    if not nombre(yo) or nombre(yo) != nombre(otro):
        raise HTTPException(400, "Solo se compite en el mismo bloque: ponle el mismo nombre a los dos intentos")
    cola = ESCALADA / "fantasmas"
    cola.mkdir(exist_ok=True)
    (cola / f"{yo.name}__{otro.name}.error").unlink(missing_ok=True)
    (cola / f"{yo.name}__{otro.name}.pide").touch()
    return ficha_intento(yo)


# ---------- documentos ----------
# DNI, pasaporte, seguros, contratos, títulos, garantías: el fichero y lo que importa de él, sobre todo hasta
# cuándo vale. Fuera de data.json (el PUT del estado entero no los toca) y del repo; la copia del pendrive se
# lleva la carpeta. Nunca se guarda el número de un documento: solo qué es, de quién y hasta cuándo vale.
DOCS = Path(os.getenv("TODO_DOCS") or DB.with_name("documentos"))
CATS_DOC = {"identidad": "Identidad", "coche": "Coche", "casa": "Casa", "trabajo": "Trabajo", "estudios": "Títulos",
            "salud": "Salud", "seguros": "Seguros", "garantias": "Garantías", "otros": "Otros"}
TIPOS_DOC = {".pdf", ".jpg", ".jpeg", ".png", ".heic", ".webp"}
AVISO_DOC = 30   # días antes de caducar: la tarea de renovarlo
cerrojo_docs = threading.Lock()


def limpia_doc(d):
    d = dct(d)
    return {"id": str(d.get("id") or "")[:24], "n": " ".join(str(d.get("n") or "").split())[:80] or "Documento",
            "cat": c if (c := str(d.get("cat") or "")) in CATS_DOC else "otros",
            "titular": " ".join(str(d.get("titular") or "").split())[:60],
            "caduca": day(d.get("caduca")), "notas": str(d.get("notas") or "").strip()[:300],
            "fichero": f if re.fullmatch(r"[\w-]+\.[a-z0-9]{2,5}", f := str(d.get("fichero") or "")) else "",
            "subido": day(d.get("subido")) or date.today().isoformat()}


def lee_docs(carpeta=None):
    try:
        l = json.loads(((carpeta or DOCS) / "indice.json").read_text("utf-8"))
    except (OSError, ValueError):
        l = []
    return [x for x in map(limpia_doc, lst(l)) if x["id"] and x["fichero"]]


def guarda_docs(l, carpeta=None):
    (carpeta or DOCS).mkdir(parents=True, exist_ok=True)
    guarda((carpeta or DOCS) / "indice.json", json.dumps(l, ensure_ascii=False))


def tarea_doc(d):
    """La tarea de renovarlo en Pendientes, AVISO_DOC días antes (hoy, si queda menos): así sale en Hoy y en el
    resumen de la mañana sin inventar otro aviso. Las garantías no se renuevan: esas no."""
    if not d["caduca"] or d["cat"] == "garantias":
        return ""
    aviso = max(date.fromisoformat(d["caduca"]) - timedelta(days=AVISO_DOC), date.today()).isoformat()
    try:
        vault.nueva_tarea(f"Renovar {d['n']} (caduca el {d['caduca'][8:]}/{d['caduca'][5:7]}/{d['caduca'][:4]})", aviso)
    except Exception as e:   # sin vault el documento se guarda igual
        print("documentos: sin tarea:", e, flush=True)
        return ""
    return aviso


def doc_de(i):
    x = next((d for d in lee_docs() if d["id"] == i), None)
    if not x:
        raise HTTPException(404, "No existe ese documento")
    return x


@app.get("/api/documentos")
def documentos(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return {"docs": lee_docs(), "cats": CATS_DOC}


@app.post("/api/documentos")
async def sube_documento(request: Request, x_doc: str = Header(""), todo_sesion: str = Cookie(None),
                         authorization: str = Header(None)):
    """El fichero va tal cual en el cuerpo y lo demás en la cabecera X-Doc (JSON con encodeURIComponent):
    sin formularios multipart, y sin que el nombre del titular acabe en la URL ni en los registros."""
    exige(todo_sesion, authorization)
    try:
        meta = dct(json.loads(urllib.parse.unquote(x_doc) or "{}"))
    except ValueError:
        raise HTTPException(400, "X-Doc no es JSON")
    datos = await request.body()
    if not datos:
        raise HTTPException(400, "Falta el fichero")
    if len(datos) > 25 * 2**20:
        raise HTTPException(413, "Más de 25 MB: mándalo en PDF o una foto más pequeña")
    ext = Path(str(meta.get("nombre") or "")).suffix.lower() or ".jpg"
    if ext not in TIPOS_DOC:
        raise HTTPException(400, f"«{ext}» no: PDF o foto (jpg, png, heic, webp)")
    i = f"d{time.time_ns() % 10**10}"
    d = limpia_doc({**meta, "id": i, "fichero": i + ext, "n": meta.get("n") or Path(str(meta.get("nombre") or "")).stem})
    with cerrojo_docs:
        DOCS.mkdir(parents=True, exist_ok=True)
        tmp = DOCS / (d["fichero"] + ".tmp")
        tmp.write_bytes(datos)
        os.replace(tmp, DOCS / d["fichero"])
        guarda_docs(lee_docs() + [d])
    return {**d, "aviso": tarea_doc(d)}


@app.post("/api/documentos/{i}")
def edita_documento(i: str, cambios: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    with cerrojo_docs:
        l, x = lee_docs(), doc_de(i)
        nuevo = limpia_doc({**x, **{k: cambios[k] for k in ("n", "cat", "titular", "caduca", "notas") if k in cambios}})
        guarda_docs([nuevo if d["id"] == i else d for d in l])
    # ponytail: cambiar la fecha apunta otra tarea y la vieja se queda en Pendientes; borrarla a mano
    return {**nuevo, "aviso": tarea_doc(nuevo) if nuevo["caduca"] != x["caduca"] else ""}


@app.post("/api/documentos/{i}/borra")
def borra_documento(i: str, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """A la papelera (documentos/papelera), no fuera: el «Deshacer» lo devuelve."""
    exige(todo_sesion, authorization)
    with cerrojo_docs:
        x, papelera = doc_de(i), DOCS / "papelera"
        papelera.mkdir(exist_ok=True)
        if (DOCS / x["fichero"]).exists():
            os.replace(DOCS / x["fichero"], papelera / x["fichero"])
        guarda_docs(lee_docs(papelera) + [x], papelera)
        guarda_docs([d for d in lee_docs() if d["id"] != i])
    return {"ok": True}


@app.post("/api/documentos/{i}/restaura")
def restaura_documento(i: str, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    with cerrojo_docs:
        papelera = DOCS / "papelera"
        x = next((d for d in lee_docs(papelera) if d["id"] == i), None)
        if not x:
            raise HTTPException(404, "No está en la papelera")
        if (papelera / x["fichero"]).exists():
            os.replace(papelera / x["fichero"], DOCS / x["fichero"])
        guarda_docs([d for d in lee_docs(papelera) if d["id"] != i], papelera)
        guarda_docs(lee_docs() + [x])
    return x


@app.get("/api/documentos/{i}/fichero")
def fichero_documento(i: str, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    x = doc_de(i)
    return FileResponse(DOCS / x["fichero"], filename=x["n"] + Path(x["fichero"]).suffix, content_disposition_type="inline",
                        headers={"Cache-Control": "private, no-store"})


# ---------- registrar un entreno de una sola llamada ----------
# Un atajo de iOS no puede hacer el leer-modificar-escribir del PUT entero, así
# que esto hace todo el trabajo y devuelve ya el texto de la notificación.
DEPORTE = (
    ("correr", carrera.CORRE),
    ("gimnasio", ("strength", "gym", "weight", "pesas", "gimnasio", "funcional", "crossfit")),
    ("escalar", ("climb", "escalad", "escalar", "boulder")),
)


def que_habito(pista, habitos):
    p = str(pista or "").lower()
    for h in habitos:
        if h["id"] == p:  # por si algún día se manda el id directo
            return h
    for clave, palabras in DEPORTE:
        if any(w in p for w in palabras):
            return next((h for h in habitos if h["n"].lower().startswith(clave)), None)
    return None


@app.post("/api/entreno")
def registra_entreno(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    estado = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    h = que_habito(a.get("tipo"), estado["habits"])
    if not h:
        # el mensaje se lee en la notificación del móvil: que diga qué hacer
        if not str(a.get("tipo") or "").strip():
            raise HTTPException(400, "El campo «tipo» llega vacío: en el atajo, el valor de "
                                     "«tipo» tiene que ser la variable Elemento elegido")
        raise HTTPException(400, f"«{a.get('tipo')}» no es correr, gimnasio ni escalar")

    dia = day(a.get("dia")) or date.today().isoformat()
    # Atajos de iOS manda las unidades de Salud y no siempre en lo que esperas,
    # así que se deducen por magnitud en vez de guardar un disparate en silencio.
    km = real(a.get("km"), 0, 100000) or 0
    if km > 500:  # nadie corre 500 km: son metros
        km = round(km / 1000, 2)
    crudo = real(a.get("min"), 0, 86400) or 0   # "23,5" min también vale
    seg = entero(a.get("seg"), 0, 86400, 0) or round(crudo if crudo > 600 else crudo * 60)  # >600 "min" son segundos
    mins = round(seg / 60)
    ritmo = ""
    if km >= 0.4 and seg:
        s = seg / km
        ritmo = f"{int(s // 60)}:{int(s % 60):02d} /km"

    acto = {
        "id": str(a.get("id") or f"{dia}-{h['id']}-{mins}")[:20],
        "t": str(a.get("tipo") or "")[:24], "n": str(a.get("n") or "").strip()[:60],
        "km": km, "min": mins, "seg": seg, "ritmo": ritmo, "src": str(a.get("src") or "ios")[:8],
    }
    # mismo id dos veces = el atajo se disparó repetido: se reemplaza, no se duplica
    estado["actividad"][dia] = [x for x in estado["actividad"].get(dia, [])
                                if x["id"] != acto["id"]] + [acto]
    if h["id"] not in estado["log"].get(dia, []):
        estado["log"][dia] = sorted(set(estado["log"].get(dia, []) + [h["id"]]))

    estado = clean(estado)
    guarda(DB, json.dumps(estado, ensure_ascii=False))
    trozos = [h["n"]] + [t for t in (f"{km:g} km" if km else "", f"{mins} min" if mins else "", ritmo) if t]
    if h["id"] == carrera.habito_correr(estado) and km and seg:
        # lo que se lee en la notificación al acabar de correr: cómo queda tu 5k
        trozos.append(f"5k estimado {carrera.mmss(carrera.informe(estado)['estimacion']['seg'])}")
    return {"texto": "Apuntado · " + " · ".join(trozos), "habito": h["id"], "dia": dia}


# ---------- carreras del COROS (.fit) ----------
# La app del COROS exporta el .fit (Compartir → Telegram al bot, o subirlo en Carrera / Tom). Se guarda el resumen en
# `actividad` como cualquier entreno (marca el hábito igual que el atajo) y los puntos en actividades/<id>.json.
TRAZAS = HERE / "actividades"


def apunta_fit(datos: bytes):
    from zoneinfo import ZoneInfo
    try:
        r = fit.resume(fit.lee(datos), ZoneInfo("Europe/Madrid"))
    except (fit.ErrorFit, struct_error, IndexError, ValueError) as e:
        raise HTTPException(400, f"No he podido leer el .fit: {e}")
    estado = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    act, dia = r["actividad"], r["dia"]
    h = que_habito(act["t"], estado["habits"])
    if not h:
        raise HTTPException(400, f"Es «{act['t']}» y no tengo un hábito para eso (correr, gimnasio, escalar)")
    # Si el atajo de iOS ya la apuntó ese día (mismo deporte, km parecidos), la del reloj la sustituye: trae más.
    antes = estado["actividad"].get(dia, [])
    repetida = [x for x in antes if x["id"] != act["id"] and x.get("src") != "coros"
                and que_habito(x.get("t"), estado["habits"]) == h
                and (not x.get("km") or abs(x["km"] - act["km"]) <= max(0.5, act["km"] * 0.15))]
    nueva = act["id"] not in {x["id"] for x in antes}
    estado["actividad"][dia] = [x for x in antes if x["id"] != act["id"] and x not in repetida] + [act]
    if h["id"] not in estado["log"].get(dia, []):
        estado["log"][dia] = sorted(set(estado["log"].get(dia, []) + [h["id"]]))
    TRAZAS.mkdir(exist_ok=True)
    traza = {"dia": dia, **r["traza"]}
    # carrera contra tu fantasma: si ya hiciste esta ruta, cuánto ibas por delante o por detrás (se calcula al subirla)
    try:
        traza["fantasma"] = rutas.busca(act["id"], traza, list(_otras_trazas(act["id"])))
    except Exception as e:   # el fantasma es un extra: si falla, la carrera se guarda igual
        print("fantasma:", repr(e), flush=True)
    tmp = TRAZAS / (act["id"] + ".tmp")
    tmp.write_text(json.dumps(traza, separators=(",", ":")), "utf-8")
    os.replace(tmp, TRAZAS / (act["id"] + ".json"))
    extras = []
    try:   # su ruta en la biblioteca y sus segmentos: extras, como el fantasma
        extras = rutas_y_segmentos(act["id"], traza)
    except Exception as e:
        print("rutas/segmentos:", repr(e), flush=True)
    estado = clean(estado)
    guarda(DB, json.dumps(estado, ensure_ascii=False))
    trozos = [f"{act['km']:g} km", act["ritmo"], f"FC {act['fc']}" if act.get("fc") else "",
              f"+{act['sube']:g} m" if act.get("sube") else ""]
    texto = ("Apuntada" if nueva else "Actualizada") + f" · {h['n']} {dia[8:]}/{dia[5:7]} · " + " · ".join(x for x in trozos if x)
    if repetida:
        texto += " (sustituye a la del atajo)"
    if traza.get("fantasma"):
        texto += " · " + rutas.frase(traza["fantasma"])
    if extras:
        texto += " · " + " · ".join(extras)
    if h["id"] == carrera.habito_correr(estado) and act["km"]:
        texto += f" · 5k estimado {carrera.mmss(carrera.informe(estado)['estimacion']['seg'])}"
    return {"texto": texto, "dia": dia, "id": act["id"], "habito": h["id"], "nueva": nueva}


# ---------- biblioteca de rutas y segmentos (actividades/rutas.json y segmentos.json) ----------
cerrojo_rutas = threading.Lock()


def _lee_json(f, vacio):
    try:
        return json.loads(f.read_text("utf-8"))
    except (OSError, ValueError):
        return vacio


def _escribe_json(f, datos):
    TRAZAS.mkdir(exist_ok=True)
    tmp = f.with_suffix(".tmp")
    tmp.write_text(json.dumps(datos, ensure_ascii=False, separators=(",", ":")), "utf-8")
    os.replace(tmp, f)


def _traza(fid):
    f = TRAZAS / (fid + ".json") if re.fullmatch(r"[\w-]{1,20}", fid or "") else None
    return _lee_json(f, None) if f and f.exists() else None


def _dia_de(fid):
    return f"{fid[4:8]}-{fid[8:10]}-{fid[10:12]}" if fid.startswith("fit-") else ""


def rutas_y_segmentos(fid, traza):
    """Al subir un fit: lo mete en su ruta y apunta sus pasos por los segmentos. Devuelve frases para el texto."""
    frases = []
    with cerrojo_rutas:
        biblio = _lee_json(TRAZAS / "rutas.json", [])
        ruta, nueva = rutas.clasifica(biblio, fid, traza, _traza)
        _escribe_json(TRAZAS / "rutas.json", biblio)
        if nueva and len(biblio) > 1:
            frases.append(f"ruta nueva: «{ruta['nombre']}»")
        segs = _lee_json(TRAZAS / "segmentos.json", [])
        for s in segs:
            s["intentos"] = [x for x in s["intentos"] if x["fit"] != fid]
            s["intentos"] += [{"fit": fid, "dia": _dia_de(fid), **x} for x in rutas.pasos(s, traza)]
            n = rutas.puesto(s, fid)
            if n == 1 and len({x["fit"] for x in s["intentos"]}) > 1:
                frases.append(f"mejor marca en «{s['nombre']}» ({carrera.mmss(min(x['seg'] for x in s['intentos'] if x['fit'] == fid))})")
        _escribe_json(TRAZAS / "segmentos.json", segs)
    return frases


def _seg_con_marcas(s):
    ints = sorted(s["intentos"], key=lambda x: x["seg"])
    return {"id": s["id"], "nombre": s["nombre"], "m": s["m"], "veces": len(ints),
            "mejor": ints[0] if ints else None, "intentos": sorted(s["intentos"], key=lambda x: (x["dia"], x["m"]), reverse=True)}


def _km_sesion(estado):
    """La próxima carrera del plan sin hacer (hoy o después) y cuántos km son, con tu ritmo suave."""
    try:
        inf = carrera.informe(estado)
    except Exception:
        return None
    hoy = date.today().isoformat()
    a = next((x for x in inf["agenda"] if x["dia"] >= hoy and not x["hecho"]), None)
    if not a:
        return None
    mins = next((x["min"] for w in inf["semanas"] for x in w["sesiones"]
                 if x["rutina"] == a["rutina"] and w["lunes"] <= a["dia"] <= (date.fromisoformat(w["lunes"]) + timedelta(days=6)).isoformat()), None)
    if not mins:
        return None
    suave = sum(inf["ritmos"]["suave"]) / 2
    est = inf["estimacion"]["seg"]
    # el test: 5 km a tope más calentamiento y vuelta a la calma suaves; lo demás, todo a ritmo suave (aproximado)
    km = 5 + max(0, mins * 60 - est) / suave if a["tipo"] == "test" else mins * 60 / suave
    return {"dia": a["dia"], "n": a["n"], "min": mins, "km": round(km, 1)}


@app.get("/api/rutas")
def lista_rutas(km: float = 0, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Tu biblioteca de rutas con lo que has hecho en cada una, y las 2 que mejor encajan con la próxima carrera
    del plan (o con `km` si lo pasas)."""
    exige(todo_sesion, authorization)
    estado = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    acts = {a["id"]: {"dia": d, **a} for d, l in estado["actividad"].items() for a in l}
    biblio = _lee_json(TRAZAS / "rutas.json", [])
    out = []
    for r in biblio:
        hechas = [acts[f] for f in r["fits"] if f in acts]
        mejor = min(hechas, key=lambda a: a.get("seg") or 1e9, default=None)
        out.append({**r, "veces": len(hechas), "ultima": max((a["dia"] for a in hechas), default=None),
                    "mejor": {"id": mejor["id"], "dia": mejor["dia"], "seg": mejor.get("seg"), "ritmo": mejor.get("ritmo")} if mejor else None})
    sesion = None if km else _km_sesion(estado)
    objetivo = km or (sesion or {}).get("km")
    return {"rutas": sorted(out, key=lambda r: (-r["veces"], r["km"])), "sesion": sesion,
            "sugeridas": [r["id"] for r in rutas.sugeridas(biblio, objetivo)] if objetivo else []}


@app.patch("/api/rutas/{i}")
def renombra_ruta(i: str, d: dict = Body(...), todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    nombre = str(d.get("nombre") or "").strip()[:60]
    if not nombre:
        raise HTTPException(400, "Falta el nombre")
    with cerrojo_rutas:
        biblio = _lee_json(TRAZAS / "rutas.json", [])
        r = next((x for x in biblio if x["id"] == i), None)
        if not r:
            raise HTTPException(404, "No existe esa ruta")
        r["nombre"] = nombre
        _escribe_json(TRAZAS / "rutas.json", biblio)
    return r


@app.get("/api/rutas/{i}/gpx")
def gpx_ruta(i: str, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    r = next((x for x in _lee_json(TRAZAS / "rutas.json", []) if x["id"] == i), None)
    traza = _traza(r["ref"]) if r else None
    if not traza:
        raise HTTPException(404, "No existe esa ruta")
    return Response(rutas.gpx(traza, r["nombre"]), media_type="application/gpx+xml",
                    headers={"Content-Disposition": f'attachment; filename="ruta-{i}.gpx"'})


@app.get("/api/segmentos")
def lista_segmentos(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return [_seg_con_marcas(s) for s in _lee_json(TRAZAS / "segmentos.json", [])]


@app.post("/api/segmentos")
def crea_segmento(d: dict = Body(...), todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{fit, desde, hasta (metros de esa carrera), nombre}: crea el segmento y lo busca en todas tus carreras."""
    exige(todo_sesion, authorization)
    traza = _traza(str(d.get("fit") or ""))
    if not traza:
        raise HTTPException(404, "Esa carrera no tiene ruta")
    try:
        s = rutas.segmento(traza, float(d.get("desde", 0)), float(d.get("hasta", 0)), str(d.get("nombre") or ""))
    except (TypeError, ValueError) as e:
        raise HTTPException(400, str(e))
    with cerrojo_rutas:
        segs = _lee_json(TRAZAS / "segmentos.json", [])
        usados = {x["id"] for x in segs}
        n = len(segs) + 1
        while f"s{n}" in usados:
            n += 1
        s["id"] = f"s{n}"
        for fid, t in _otras_trazas(""):
            s["intentos"] += [{"fit": fid, "dia": t.get("dia") or _dia_de(fid), **x} for x in rutas.pasos(s, t)]
        segs.append(s)
        _escribe_json(TRAZAS / "segmentos.json", segs)
    return _seg_con_marcas(s)


@app.patch("/api/segmentos/{i}")
def cambia_segmento(i: str, d: dict = Body(...), todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{nombre} lo renombra; {borrar: true} lo quita."""
    exige(todo_sesion, authorization)
    with cerrojo_rutas:
        segs = _lee_json(TRAZAS / "segmentos.json", [])
        s = next((x for x in segs if x["id"] == i), None)
        if not s:
            raise HTTPException(404, "No existe ese segmento")
        if d.get("borrar"):
            segs.remove(s)
        elif str(d.get("nombre") or "").strip():
            s["nombre"] = str(d["nombre"]).strip()[:60]
        _escribe_json(TRAZAS / "segmentos.json", segs)
    return {"ok": True}


def _otras_trazas(sin):
    for f in sorted(TRAZAS.glob("fit-*.json")):
        if f.stem != sin and f.stem.startswith("fit-"):
            try:
                yield f.stem, json.loads(f.read_text("utf-8"))
            except (OSError, ValueError):
                continue


@app.post("/api/actividad/fit")
async def sube_fit(request: Request, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """El .fit va tal cual en el cuerpo (como /api/documentos: sin multipart)."""
    exige(todo_sesion, authorization)
    datos = await request.body()
    if not datos:
        raise HTTPException(400, "Falta el fichero")
    if len(datos) > 20 * 2**20:
        raise HTTPException(413, "Más de 20 MB no es un .fit de una carrera")
    return await run_in_threadpool(apunta_fit, datos)


@app.get("/api/actividad/{i}")
def una_actividad(i: str, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Una actividad con su traza (si vino del reloj): para el detalle con mapa y gráficas."""
    exige(todo_sesion, authorization)
    estado = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    for dia, acts in estado["actividad"].items():
        for a in acts:
            if a["id"] == i:
                f = TRAZAS / (i + ".json") if re.fullmatch(r"[\w-]{1,20}", i) else None
                traza = json.loads(f.read_text("utf-8")) if f and f.exists() else None
                ruta = next(({"id": r["id"], "nombre": r["nombre"], "veces": len(r["fits"])}
                             for r in _lee_json(TRAZAS / "rutas.json", []) if i in r["fits"]), None)
                segs = [{**_seg_con_marcas(s), "aqui": [x for x in s["intentos"] if x["fit"] == i], "puesto": rutas.puesto(s, i)}
                        for s in _lee_json(TRAZAS / "segmentos.json", []) if any(x["fit"] == i for x in s["intentos"])]
                for s in segs:
                    del s["intentos"]
                return {"dia": dia, **a, "traza": traza, "ruta": ruta, "segmentos": segs}
    raise HTTPException(404, "No existe")


@app.get("/api/actividad/{i}/gpx")
def gpx_actividad(i: str, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """La ruta en GPX, para importarla en la app del COROS (Rutas → importar) y seguirla en el reloj."""
    exige(todo_sesion, authorization)
    f = TRAZAS / (i + ".json") if re.fullmatch(r"[\w-]{1,20}", i) else None
    if not f or not f.exists():
        raise HTTPException(404, "Esa actividad no tiene ruta")
    traza = json.loads(f.read_text("utf-8"))
    km = rutas._km(traza) / 1000
    nombre = f"{km:.1f} km · {traza.get('dia', '')}"
    return Response(rutas.gpx(traza, nombre), media_type="application/gpx+xml",
                    headers={"Content-Disposition": f'attachment; filename="ruta-{i}.gpx"'})


@app.get("/api/actividades")
def actividades(dias: int = 365, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Todas las actividades, la más nueva primero, sin la traza (con `mapa`: si hay traza que pintar)."""
    exige(todo_sesion, authorization)
    estado = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    desde = (date.today() - timedelta(days=max(1, min(dias, 3650)))).isoformat()
    out = [{"dia": d, **{k: v for k, v in a.items() if k != "parciales"}, "parciales": len(a.get("parciales", [])),
            "mapa": (TRAZAS / (a["id"] + ".json")).exists()}
           for d, acts in estado["actividad"].items() if d >= desde for a in acts]
    return sorted(out, key=lambda a: (a["dia"], a.get("hora", "")), reverse=True)


# ---------- sueño y pasos (atajo de Salud cada mañana) ----------
# Lo que llama Salud a cada fase, en inglés o en español. «En la cama» no es una fase: se ignora.
NOMBRES = (("awake", ("awake", "despierto")), ("rem", ("rem",)), ("deep", ("deep", "profundo")),
           ("core", ("core", "nucleo", "basico", "light", "ligero", "asleep", "dormido")))


def etapa(nombre):
    t = unicodedata.normalize("NFD", str(nombre).lower()).encode("ascii", "ignore").decode()
    if "bed" in t or "cama" in t:
        return None
    return next((e for e, palabras in NOMBRES if any(p in t for p in palabras)), None)


# la fecha como la escribe Atajos en español: «28.10.26, 00:43» o «28/10/2026 0:43» (día primero)
FECHA_ES = re.compile(r"(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})\D+(\d{1,2}):(\d{2})")
FECHA_MES = re.compile(r"(\d{1,2})\s+(?:de\s+)?([a-zé]{3})[a-zé]*\.?\s+(?:de\s+)?(\d{4})\D+(\d{1,2}):(\d{2})", re.I)
MESES_CORTOS = ("ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic")


def inicio(texto):
    if m := INICIO.search(texto):
        return f"{m[1]}T{m[2]}:{m[3]}"
    if m := FECHA_ES.search(texto):
        anio = m[3] if len(m[3]) == 4 else "20" + m[3]
        return f"{anio}-{int(m[2]):02d}-{int(m[1]):02d}T{int(m[4]):02d}:{m[5]}"
    # la fecha «media» de Atajos en español, si en el atajo no se elige el formato
    if (m := FECHA_MES.search(texto)) and m[2].lower() in MESES_CORTOS:
        return f"{m[3]}-{MESES_CORTOS.index(m[2].lower()) + 1:02d}-{int(m[1]):02d}T{int(m[4]):02d}:{m[5]}"
    return None


def lee_fases(v):
    """El atajo manda un tramo por línea (o separados por ;): «Deep|28.10.26, 00:46|1380».
    La duración va en segundos (en minutos se pierde uno por tramo); si la noche entera suma menos
    de 1440, eran minutos. Devuelve [[etapa, "AAAA-MM-DDTHH:MM", segundos]] en orden; lo ilegible, fuera."""
    trozos = v if isinstance(v, list) else re.split(r"[;\n]", str(v or ""))
    out = []
    for x in trozos[:400]:
        partes = str(x).split("|")
        if len(partes) == 3 and (e := etapa(partes[0])) and (i := inicio(partes[1])) \
                and (n := real(partes[2].strip().replace(",", "."), 0, 86400)) is not None:
            out.append([e, i, n])
    if sum(n for _, _, n in out) < 1440:
        out = [[e, i, n * 60] for e, i, n in out]
    return sorted([[e, i, round(n)] for e, i, n in out if n], key=lambda f: f[1])


def noches(fases):
    """Parte los tramos en noches: más de 3 horas sin ningún tramo es otra noche."""
    out = []
    for f in fases:
        if not out or datetime.fromisoformat(f[1]) - fin_noche(out[-1]) > timedelta(hours=3):
            out.append([])
        out[-1].append(f)
    return out


def fin_noche(tramos):
    return max(datetime.fromisoformat(i) + timedelta(seconds=n) for _, i, n in tramos)


def lee_pasos(v, ayer):
    """Un número son los de ayer (el atajo de antes). Un día por línea, «29.10.26, 00:00|9078», va cada uno
    a su día y da igual cuándo corra el atajo; varias líneas del mismo día se suman."""
    if "|" not in str(v):
        n = round(real(v, 0, 200000) or 0)
        return {ayer: n} if n else {}
    out = {}
    for x in (v if isinstance(v, list) else re.split(r"[;\n]", str(v)))[:40]:
        partes = str(x).split("|")
        if len(partes) != 2:
            continue
        dia = day((inicio(partes[0] + " 0:00") or "")[:10])   # la hora da igual, y puede no venir
        n = real(re.sub(r"[.,\s](?=\d{3}(?!\d))", "", partes[1].strip()).replace(",", "."), 0, 200000)
        if dia and n:
            out[dia] = out.get(dia, 0) + round(n)
    return out


def lee_pesos(v, hoy):
    """Un número es el peso de hoy. Un peso por línea, «03.11.26, 07:55|81,2», va a su día (el último de ese
    día): la báscula pasa el peso a Salud cuando se abre su app, a veces días después de pesarte."""
    if "|" not in str(v):
        p = real(numero(v), 20, 400)
        return {hoy: round(p, 1)} if p else {}
    out = {}
    for x in (v if isinstance(v, list) else re.split(r"[;\n]", str(v)))[:60]:
        partes = str(x).split("|")
        if len(partes) == 2 and (dia := day((inicio(partes[0] + " 0:00") or "")[:10])) and (p := real(numero(partes[1]), 20, 400)):
            out[dia] = round(p, 1)
    return out


CAMPOS_MANO = {"peso": (20, 400), "pasos": (1, 200000), "sueno": (1, 1440)}


def a_mano_ruta():
    return DB.with_name("a_mano.json")


def lee_a_mano():
    """Lo apuntado, corregido o borrado a mano: {campo: {dia: valor, o None si se borró}}. Tom y el atajo mandan
    cada vez los últimos 7 días: sin esto, un peso borrado volvería en la siguiente sincronización."""
    try:
        d = dct(json.loads(a_mano_ruta().read_text("utf-8")))
    except (OSError, ValueError):
        d = {}
    return {c: {k: v for k, v in dct(d.get(c)).items() if day(k)} for c in CAMPOS_MANO}


def apunta_recibido(texto):
    """Lo que llega a /api/salud, también en salud.log (las últimas 300 líneas): journald se vacía al reiniciar y
    es la única pista de qué manda de verdad el atajo o Tom."""
    p = DB.with_name("salud.log")
    try:
        viejas = p.read_text("utf-8").splitlines()[-299:] if p.exists() else []
        guarda(p, "\n".join(viejas + [f"{datetime.now():%Y-%m-%d %H:%M} {texto}"]) + "\n")
    except OSError:
        pass


def desde_mediodia(inicio):
    """Minutos desde el mediodía anterior: las 23:30 y las 00:30 quedan seguidas."""
    return (int(inicio[11:13]) * 60 + int(inicio[14:16]) - 720) % 1440


def nota(fases, camas):
    """Puntuación 0-100 con la misma receta que Salud: duración 50, hora de acostarse 30, interrupciones 20.
    camas: hora de acostarse (desde_mediodia) de las noches anteriores, para la regularidad."""
    dormido = sum(n for e, _, n in fases if e != "awake") / 60
    despierto = sum(n for e, _, n in fases if e == "awake") / 60
    cama = desde_mediodia(next(i for e, i, _ in fases if e != "awake"))
    duracion = round(50 * min(1, dormido / 480))
    media = sum(camas) / len(camas) if camas else cama
    hora = round(30 * max(0, min(1, (120 - abs(cama - media)) / 90)))   # media hora de margen, a las 2 h ya 0
    # ponytail: calibrado con una noche (26 min despierto = 13/20 en Salud); afinar si se separa de Salud
    interrupciones = round(20 * max(0, 1 - despierto / 75))
    return {"total": duracion + hora + interrupciones, "duracion": duracion, "hora": hora, "interrupciones": interrupciones}


def informe_sueno(s, hoy, n=30):
    """Las últimas n noches (con los pasos de cada día) y los tramos de la última noche con fases."""
    camas, filas = [], {}
    for dia in sorted(d for d in s["salud"] if d <= hoy.isoformat()):
        x = s["salud"][dia]
        fila = {"dia": dia, "sueno": x.get("sueno"), "pasos": x.get("pasos"), "fases": None, "nota": None}
        fs = x.get("fases", [])
        if dormidas := [f for f in fs if f[0] != "awake"]:
            # lo despierto antes de dormirte y después de levantarte no es una interrupción
            fs = fs[fs.index(dormidas[0]):len(fs) - fs[::-1].index(dormidas[-1])]
            fin = datetime.fromisoformat(dormidas[-1][1]) + timedelta(seconds=dormidas[-1][2])
            fila.update(fases={e: round(sum(n for ee, _, n in fs if ee == e) / 60) for e in ETAPAS},
                        acostarse=dormidas[0][1][11:], levantarse=f"{fin:%H:%M}", nota=nota(fs, camas[-14:]),
                        tramos=[[e, i, round(n / 60, 1)] for e, i, n in fs])   # la página, en minutos
            camas.append(desde_mediodia(dormidas[0][1]))
        filas[dia] = fila
    dias = [(hoy - timedelta(days=i)).isoformat() for i in range(n - 1, -1, -1)]
    noches = [filas.get(d, {"dia": d, "sueno": None, "pasos": None, "fases": None, "nota": None}) for d in dias]
    ultima = next((f for f in reversed(noches) if f["fases"]), None)
    return {"noches": [{k: v for k, v in f.items() if k != "tramos"} for f in noches],
            "anoche": ultima and {k: ultima[k] for k in ("dia", "nota", "acostarse", "levantarse", "sueno", "tramos")}}


@app.get("/api/sueno")
def sueno(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    return {**informe_sueno(s, date.today()), "cuerpo": cuerpo(s, date.today())}


def cuerpo(s, hoy, n=120):
    desde = (hoy - timedelta(days=n - 1)).isoformat()
    return {"peso": [[d, kg] for d, kg in sorted(s["peso"].items()) if desde <= d <= hoy.isoformat()],
            "comp": [[d, *(x.get(c) for c, _, _ in COMPOSICION)] for d, x in sorted(s["salud"].items())
                     if desde <= d <= hoy.isoformat() and any(c in x for c, _, _ in COMPOSICION)]}


@app.post("/api/salud")
def registra_salud(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{"fases": los tramos de sueño, "pasos": por día o los de ayer, "peso": kilos de hoy}, cualquiera de ellos.
    Cada noche va al día en que acabó, por sus fechas y no por cuándo corra el atajo; el peso, a hoy (o a "dia"),
    o cada uno a su día si llegan como «fecha|kilos» por línea (ver lee_pesos)."""
    exige(todo_sesion, authorization)
    # lo que manda el atajo, tal cual (journalctl -u todo): para afinarlo sin adivinar
    recibido = json.dumps({k: str(a.get(k))[:200] for k in ("sueno", "pasos", "fases", "peso", "grasa", "magra", "imc", "dia") if k in a},
                          ensure_ascii=False)
    print("salud recibido:", recibido, flush=True)
    apunta_recibido(recibido)
    estado = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    mano = lee_a_mano()
    hoy = day(a.get("dia")) or date.today().isoformat()
    ayer = (date.fromisoformat(hoy) - timedelta(days=1)).isoformat()
    trozos = []
    # con los tramos, lo dormido sale de ellos (sin lo despierto) y cada noche va al día en que acabó; si
    # no, del total que mande, a hoy. [(día, minutos, tramos)]
    if fases := lee_fases(a.get("fases")):
        camas = [(f"{fin_noche(n):%Y-%m-%d}", round(sum(s for e, _, s in n if e != "awake") / 60), n) for n in noches(fases)]
    elif crudo := real(a.get("sueno"), 0, 10 ** 6):
        # como en los entrenos: Salud suma en horas, minutos o segundos según el atajo; por magnitud
        camas = [(hoy, round(crudo * 60 if crudo <= 24 else crudo if crudo <= 1440 else crudo / 60), [])]
    else:
        camas = []
    camas = [c for c in camas if c[1]]
    if camas and (mas := max(c[1] for c in camas)) > 16 * 60:
        raise HTTPException(400, f"{mas // 60} h de sueño: Salud está sumando dos fuentes (iPhone y COROS) o el "
                                 "tiempo en la cama. En el atajo, una sola fuente y «Value is not In Bed»")
    for dia, m, tramos in camas:
        if dia in mano["sueno"]:
            continue
        noche = estado["salud"].setdefault(dia, {})
        if not tramos or m >= noche.get("sueno", 0):   # el filtro del atajo puede cortar una noche: no pisa a la entera
            noche["sueno"] = m
            if tramos:
                noche["fases"] = tramos
    mins = camas[-1][1] if camas else 0
    if mins:
        trozos.append(f"dormido {mins // 60} h {mins % 60:02d}" + (f" en {len(camas[-1][2])} tramos" if camas[-1][2] else "")
                      + (f" ({len(camas)} noches)" if len(camas) > 1 else ""))
    # la báscula: Salud lo da en kg con coma decimal y a veces con la unidad («70,4 kg»)
    leidos = lee_pesos(a.get("peso"), hoy)
    pesos = {d: kg for d, kg in leidos.items() if d not in mano["peso"]}
    estado["peso"].update(pesos)
    peso = bool(leidos)
    if a.get("peso") and not leidos:
        trozos.append(f"peso sin entender: «{str(a['peso'])[:60]}»")
    if pesos:
        u = max(pesos)
        trozos.append(f"{pesos[u]:.1f} kg".replace(".", ",") + ("" if u == hoy else f" del {int(u[8:])}/{int(u[5:7])}")
                      + (f" (y {len(pesos) - 1} día{'s' if len(pesos) > 2 else ''} más)" if len(pesos) > 1 else ""))
    comp = {}
    for c, lo, hi in COMPOSICION:
        n = numero(a.get(c))
        if c == "grasa" and n is not None and n <= 1:   # Salud la da a veces como fracción (0,225)
            n *= 100
        if (n := real(n, lo, hi)) is not None:
            comp[c] = round(n, 1)
    if comp:
        estado["salud"].setdefault(hoy, {}).update(comp)
        trozos += [f"{comp[c]:g}{u}".replace(".", ",") for c, u in (("grasa", " % grasa"), ("magra", " kg magra"), ("imc", " IMC")) if c in comp]
    if not mins:
        # que la notificación diga qué ha llegado: es la única pista para arreglar el atajo
        raro = a.get("fases") or a.get("sueno")
        if raro or not (peso or comp):
            trozos.append(f"sueño sin entender: «{str(raro)[:60]}»" if raro else "sin datos de sueño")
    leidos_pasos = lee_pasos(a.get("pasos"), ayer)
    pasos = {d: n for d, n in leidos_pasos.items() if d not in mano["pasos"]}
    for d, n in pasos.items():
        x = estado["salud"].setdefault(d, {})
        # un día ya acabado solo crece: la tanda puede traerlo cortado (el filtro del atajo, o el reloj sin
        # sincronizar todavía) y una mañana con 6.509 pisaba los 14.463 del día entero. Hoy, el último
        x["pasos"] = max(n, x.get("pasos", 0)) if d < hoy else n
    trozos += [f"{pasos[d]:,} pasos {q}".replace(",", ".") for d, q in ((ayer, "ayer"), (hoy, "hoy")) if d in pasos]
    if a.get("pasos") and not leidos_pasos:
        trozos.append(f"pasos sin entender: «{str(a['pasos'])[:60]}»")
    if not (leidos_pasos or mins or peso or comp):
        raise HTTPException(400, f"No llega ni sueño, ni pasos, ni peso ({trozos[0]}): revisa las variables del atajo")
    guarda(DB, json.dumps(clean(estado), ensure_ascii=False))
    return {"texto": "Apuntado · " + " · ".join(trozos)}


@app.post("/api/cuerpo")
def corrige_cuerpo(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{dia, peso?, pasos?, sueno? (minutos)}: apuntar o corregir a mano; null o "" lo borra. Se queda en a_mano.json
    y lo que manden luego Tom o el atajo para ese día y ese dato ya no lo pisa (ver lee_a_mano)."""
    exige(todo_sesion, authorization)
    hoy = date.today()
    dia = day(a.get("dia"))
    if not dia or dia > hoy.isoformat():
        raise HTTPException(400, "¿De qué día?")
    campos = [c for c in CAMPOS_MANO if c in a]
    if not campos:
        raise HTTPException(400, "Falta el peso, los pasos o el sueño")
    estado = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    mano = lee_a_mano()
    hecho = []
    for c in campos:
        lo, hi = CAMPOS_MANO[c]
        crudo = a.get(c)
        if c != "peso":   # «1.200 pasos»: el punto son miles
            crudo = crudo if crudo in (None, "") else re.sub(r"[.,\s](?=\d{3}(?!\d))", "", str(crudo))
        v = None if crudo in (None, "") else real(numero(crudo), lo, hi)
        if crudo not in (None, "") and v is None:
            raise HTTPException(400, f"«{str(crudo)[:20]}» no vale: entre {lo} y {hi}")
        v = v if v is None else round(v, 1) if c == "peso" else round(v)
        if c == "peso":
            estado["peso"].pop(dia, None) if v is None else estado["peso"].__setitem__(dia, v)
        else:
            x = estado["salud"].setdefault(dia, {})
            if v is None:
                x.pop(c, None)
                if c == "sueno":
                    x.pop("fases", None)   # si no, la noche seguiría saliendo de sus tramos
            else:
                x[c] = v
        mano[c][dia] = v
        hecho.append(f"{c} borrado" if v is None else f"{v:g} kg".replace(".", ",") if c == "peso"
                     else f"{v:,} pasos".replace(",", ".") if c == "pasos" else f"dormido {v // 60} h {v % 60:02d}")
    estado = clean(estado)
    guarda(DB, json.dumps(estado, ensure_ascii=False))
    guarda(a_mano_ruta(), json.dumps(mano, ensure_ascii=False))
    return {"texto": f"{int(dia[8:])}/{int(dia[5:7])}: " + " · ".join(hecho), "cuerpo": cuerpo(estado, hoy),
            "version": version()}


# ---------- plan de carrera (carrera.py) ----------
@app.get("/api/carrera")
def plan_carrera(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    estado = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    return {k: v for k, v in carrera.informe(estado).items() if not k.startswith("_")}


# ---------- portada (hoy.html): lo de hoy de cada app en una sola llamada ----------
# ---------- rachas: UNA definición (la usan /api/hoy, /api/rachas, /api/semana, hoy.html, index.html y Tom) ----------
# Ver «Rachas» en CLAUDE.md. Un día de un hábito es: hecho (suma 1), libre (descanso, vacaciones, enfermedad o
# comodín: ni suma ni rompe), no exigido (no cuenta) o exigido sin hacer (rompe, salvo que se gaste un comodín).
HITOS = (7, 14, 30, 50, 100, 200, 365, 500, 1000)
HISTORIA = 400   # días hacia atrás que se vuelven a jugar en cada cálculo


def ventana(h):
    """Un hábito sin plan esa semana: cada cuántos días como mucho hay que hacerlo (7/sem → 1, 3/sem → 3, 1 cada 2 sem → 14)."""
    return -(-7 * h["cada"] // h["goal"])


def libre(s, hid, d, comodin=False):
    """Por qué el día d no cuenta para la racha de hid (descanso, vacaciones, enfermedad, comodin), o None si cuenta."""
    if {hid, "*"} & set(s["descansos"].get(d, [])):
        return "descanso"
    for p in s["vacaciones"]:
        if p["desde"] <= d <= p["hasta"] and (not p["habitos"] or hid in p["habitos"]):
            return p["motivo"]
    return "comodin" if comodin else None


def lunes_de(d):
    x = date.fromisoformat(d)
    return (x - timedelta(days=x.weekday())).isoformat()


def nombres(xs):
    return xs[0] if len(xs) == 1 else ", ".join(xs[:-1]) + " y " + xs[-1] if xs else ""


def rachas(s, hoy, con_libres=False):
    """Juega los días desde el primero con algo (como mucho HISTORIA atrás) hasta ayer y mira cómo está hoy. Los comodines
    se gastan solos, por orden, el primer día del mes en que una racha viva se rompería (uno cubre todo ese día).
    Con `con_libres`, cada hábito trae `libres`: los días que no le tocaban (ya hecho en su semana o su mes, fuera del
    plan, descanso, vacaciones o comodín); el calendario de calor del hub los pinta en verde claro."""
    planificadas = {(hid, lunes_de(d)) for d, ids in s["plan"].items() for hid in ids}
    manual, al_mes = set(s["comodines"]["usados"]), s["comodines"]["al_mes"]
    h0 = date.fromisoformat(hoy)
    con_algo = [d for d in (*s["log"], *s["descansos"], *manual) if d < hoy]
    d = date.fromisoformat(max(min(con_algo, default=hoy), (h0 - timedelta(days=HISTORIA)).isoformat()))
    est = {h["id"]: {"n": 0, "hueco": 0, "dias": {}, "rompio": None, "libres": set()} for h in s["habits"]}
    faltas = []   # (día, hábito, racha que tenía): lo que tocaba y no se hizo; lo usan las multas (multas())
    gastados = {}   # mes -> días con comodín (a mano o solo)

    def exige(h, dia, hueco):
        if (h["id"], lunes_de(dia)) in planificadas:   # una semana con plan manda el plan
            return h["id"] in s["plan"].get(dia, [])
        return hueco + 1 >= ventana(h)

    while d < h0:
        k = d.isoformat()
        hechos, usados, a_mano = set(s["log"].get(k, [])), gastados.setdefault(k[:7], []), k in manual
        if a_mano:
            usados.append(k)
        caen = []
        for h in s["habits"]:
            e = est[h["id"]]
            if h["id"] in hechos:
                e["n"], e["hueco"], e["dias"][k] = e["n"] + 1, 0, "hecho"
            elif m := libre(s, h["id"], k, a_mano):
                e["dias"][k] = m
                e["libres"].add(k)
            elif not exige(h, k, e["hueco"]):
                e["hueco"] += 1
                e["libres"].add(k)
            elif e["n"]:
                caen.append(e)
            else:
                e["hueco"] = 0   # sin racha no hay nada que romper
                faltas.append((k, h["id"], 0))
        if caen and len(usados) < al_mes:
            usados.append(k)
            for e in caen:
                e["dias"][k] = "comodin"
        else:
            for e in caen:
                faltas.append((k, next(h["id"] for h in s["habits"] if est[h["id"]] is e), e["n"]))
                e["rompio"], e["n"], e["hueco"], e["dias"][k] = (k, e["n"]), 0, 0, "fallo"
        d += timedelta(days=1)

    ayer, manana = (h0 - timedelta(days=1)).isoformat(), (h0 + timedelta(days=1)).isoformat()
    corte = (h0 - timedelta(days=41)).isoformat()   # seis semanas para el calendario
    habitos = []
    for h in s["habits"]:
        e, hid = est[h["id"]], h["id"]
        hecho = hid in s["log"].get(hoy, [])
        m = None if hecho else libre(s, hid, hoy, hoy in manual)
        exigido = not hecho and not m and exige(h, hoy, e["hueco"])
        n = e["n"] + hecho
        hueco = 0 if hecho else e["hueco"] + (not m)
        dias_h = {k: v for k, v in e["dias"].items() if k >= corte}
        if hecho or m or exigido:
            dias_h[hoy] = "hecho" if hecho else m or "pendiente"
        siguiente = next((x for x in HITOS if x > n), None)
        # hecho hace poco y aún no le toca (1 vez por semana o menos): cuenta como hecho hasta que vuelva a pedirse
        cubierto = None
        if not hecho and not m and not exigido and ventana(h) >= 7 and (hid, lunes_de(hoy)) not in planificadas:
            ultimo = next((k for k in sorted(s["log"], reverse=True) if k < hoy and hid in s["log"][k]), None)
            if ultimo:
                hasta = date.fromisoformat(ultimo) + timedelta(days=ventana(h) - 2)
                cubierto = hasta.isoformat() if hasta >= h0 else None
        habitos.append({
            "id": hid, "n": h["n"], "c": h["c"], "racha": n, "base": e["n"], "hecho": hecho,
            # la que se rompió ayer (la planta de Hoy se mustia con ella)
            "rota": e["rompio"][1] if e["rompio"] and e["rompio"][0] == ayer else 0,
            "exigido": exigido, "cubierto": cubierto, "en_juego": exigido and e["n"] > 0, "libre": m,
            "hito": n if hecho and n in HITOS else None, "siguiente": siguiente, "falta": siguiente - n if siguiente else None,
            # mañana la pide (para los avisos de mañana; si hoy está en juego, eso va antes)
            "manana": not libre(s, hid, manana, manana in manual) and exige(h, manana, hueco),
            "dias": dict(sorted(dias_h.items())),
            # un comodín que salvó la racha también cuenta como día que no tocaba
            **({"libres": e["libres"] | {k for k, v in e["dias"].items() if v == "comodin"}
                          | ({hoy} if not hecho and (m or not exigido) else set())} if con_libres else {}),
        })
    usados = gastados.get(hoy[:7], []) + ([hoy] if hoy in manual else [])
    juego = sorted((x for x in habitos if x["en_juego"]), key=lambda x: -x["base"])
    return {
        "hoy": hoy, "habitos": habitos, "hitos": list(HITOS),
        "comodines": {"al_mes": al_mes, "usados": usados, "quedan": max(0, al_mes - len(usados)), "hoy": hoy in manual},
        "vacaciones": [p for p in s["vacaciones"] if p["hasta"] >= hoy],
        "descansos": s["descansos"].get(hoy, []),
        "faltas": [{"dia": d_, "id": i_, "racha": n_} for d_, i_, n_ in faltas],
        "llamada": f"Mantén tu racha de {juego[0]['base']} {'día' if juego[0]['base'] == 1 else 'días'}: "
                   f"{nombres([x['n'] for x in juego])}" if juego else None,
    }


# ---------- multas: los hábitos que fallas (perfil.multas de inversiones). En Hoy salen como fallos del mes ----------
APORTAR = "aportar"   # el hábito «Aportar a la inversión»: lo marcan solas las compras de Inversiones (vigila_inversiones)
MULTAS = DB.with_name("multas.json")   # el resumen de la mañana y la semana del bot (Gastos ya no lo lee desde el 09/12)


def multas(s, conf, hoy):
    """[{dia, id, n, racha, euros, motivo}] desde conf.desde hasta ayer. Un comodín que salva la racha no multa."""
    if not conf.get("activo") or not conf.get("desde"):
        return []
    nombres = {h["id"]: h["n"] for h in s["habits"]}
    out = []
    for f in rachas(s, hoy)["faltas"]:
        if f["dia"] < conf["desde"] or f["id"] == APORTAR:
            continue
        if f["dia"] <= conf.get("exentos", {}).get(f["id"], "") or f"{f['dia']}|{f['id']}" in conf.get("perdonadas", []):
            continue
        rota = f["racha"] >= conf["racha_min"]
        out.append({**f, "n": nombres.get(f["id"], f["id"]), "euros": round(conf["fallo"] + (conf["racha"] if rota else 0), 2),
                    "motivo": f"rompe una racha de {f['racha']} días" if rota else "no hecho"})
    return out


def fallos_mes(s, hoy):
    """{hábito: veces que lo has fallado este mes} (hasta ayer), con la regla de las multas: exentos, perdonadas y
    comodines no cuentan; sin multas activadas, nada. Lo enseña Hoy al lado de cada hábito (Yago, 09/12)."""
    try:
        conf = inversiones.lee()["perfil"]["multas"]
    except Exception:
        return {}
    conf = {**conf, "desde": max(hoy[:8] + "01", conf.get("desde") or "")}
    out = {}
    for m in multas(s, conf, hoy):
        out[m["id"]] = out.get(m["id"], 0) + 1
    return out


def aportes_en_log(s, ops):
    """Pone «aportar» en el log los días con alguna compra y lo quita de los que ya no tienen. True si cambió algo."""
    if not any(h["id"] == APORTAR for h in s["habits"]):
        return False
    dias = {o["fecha"] for o in ops if o["tipo"] == "compra"}
    cambio = False
    for d in set(s["log"]) | dias:
        tiene = APORTAR in s["log"].get(d, [])
        if (d in dias) != tiene:
            cambio = True
            l = set(s["log"].get(d, [])) ^ {APORTAR}
            s["log"][d] = sorted(l)
    return cambio


def vigila_inversiones():
    """Hilo: si cambian data.json o inversiones.json (la web, Tom, el bot, un plan de ahorro) o cambia el día, marca los
    aportes en el log y reescribe multas.json."""
    visto = None
    while True:
        try:
            ahora = tuple(f.stat().st_mtime if f.exists() else 0 for f in (DB, inversiones.DATOS)) + (date.today().isoformat(),)
            if ahora != visto and DB.exists():
                visto = ahora
                d = inversiones.lee()
                with cerrojo_estado:
                    s = clean(dct(json.loads(DB.read_text("utf-8"))))
                    cambia = aportes_en_log(s, d["operaciones"])
                    if (aj := guias.adapta(s)):   # el lunes: el core (y las guiadas con adapta) según la semana pasada
                        print("guias:", aj, flush=True)
                        cambia = True
                    if cambia:
                        guarda(DB, json.dumps(clean(s), ensure_ascii=False))
                conf = d["perfil"]["multas"]
                guarda(MULTAS, json.dumps({"conf": conf, "multas": multas(s, conf, date.today().isoformat())}, ensure_ascii=False))
                visto = tuple(f.stat().st_mtime if f.exists() else 0 for f in (DB, inversiones.DATOS)) + (date.today().isoformat(),)
        except Exception as e:
            print("vigila_inversiones:", e, flush=True)
        time.sleep(60)


@app.post("/api/habito/aportar")
def crea_aportar(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Crea el hábito «Aportar a la inversión» (una vez cada 5 semanas como mucho: un plan mensual nunca la rompe)."""
    exige(todo_sesion, authorization)

    def pon(s):
        if not any(h["id"] == APORTAR for h in s["habits"]):
            s["habits"].append({"id": APORTAR, "n": "Aportar a la inversión", "c": "#2E7D5B", "goal": 1, "cada": 5})
            aportes_en_log(s, inversiones.lee()["operaciones"])
    cambia_estado(pon)
    return {"ok": True}


@app.get("/api/multas")
def get_multas(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Las multas desde que se activaron, el total y lo de ayer (para el resumen de la mañana)."""
    exige(todo_sesion, authorization)
    conf = inversiones.lee()["perfil"]["multas"]
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    hoy = date.today()
    l = multas(s, conf, hoy.isoformat())
    ayer = (hoy - timedelta(days=1)).isoformat()
    return {"conf": conf, "multas": l, "total": round(sum(x["euros"] for x in l), 2),
            "ayer": [x for x in l if x["dia"] == ayer], "hay_habito": any(h["id"] == APORTAR for h in s["habits"]),
            "habitos": [{"id": h["id"], "n": h["n"]} for h in s["habits"]]}


@app.post("/api/multas/ajusta")
def ajusta_multas(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{exento: {habito, hasta}} sin multas para ese hábito hasta ese día («hasta» vacío lo quita);
    {perdona: {dia, habito}} quita una multa suelta (y {devuelve: …} la vuelve a poner). Para la web y el bot."""
    exige(todo_sesion, authorization)
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    ids = {h["id"] for h in s["habits"]}
    texto = []

    def pon(d):
        m = d["perfil"]["multas"]
        m.setdefault("exentos", {}); m.setdefault("perdonadas", [])
        if isinstance(a.get("exento"), dict):
            h, hasta = str(a["exento"].get("habito") or ""), day(a["exento"].get("hasta")) or ""
            if h not in ids:
                raise HTTPException(400, f"No existe el hábito «{h}»")
            if hasta:
                m["exentos"][h] = hasta
                texto.append(f"sin multas hasta el {int(hasta[8:])}/{int(hasta[5:7])}")
            else:
                m["exentos"].pop(h, None)
                texto.append("vuelve a multar")
        for k, quita in (("perdona", False), ("devuelve", True)):
            if isinstance(a.get(k), dict):
                dia, h = day(a[k].get("dia")), str(a[k].get("habito") or "")
                if not dia or h not in ids:
                    raise HTTPException(400, "Falta el día o el hábito")
                clave = f"{dia}|{h}"
                m["perdonadas"] = [x for x in m["perdonadas"] if x != clave] + ([] if quita else [clave])
                texto.append(("multa del " if quita else "perdonada la multa del ") + f"{int(dia[8:])}/{int(dia[5:7])}" + (" otra vez en pie" if quita else ""))
        d["perfil"]["multas"] = inversiones._multas(m)
    _inv_cambia(pon)
    conf = inversiones.lee()["perfil"]["multas"]
    guarda(MULTAS, json.dumps({"conf": conf, "multas": multas(s, conf, date.today().isoformat())}, ensure_ascii=False))
    return {"texto": "; ".join(texto) or "nada que cambiar", "conf": conf}


def racha(s, hid, hoy):
    return next((x["racha"] for x in rachas(s, hoy)["habitos"] if x["id"] == hid), 0)


def trozo(fn):
    """Si una app no responde, su tarjeta lo dice y el resto de la portada sale igual."""
    try:
        return fn()
    except Exception as e:
        return {"error": str(e)[:160] or type(e).__name__}


def de_otra(nombre, ruta):
    base, _, var, _ = OTRAS[nombre]
    if not os.getenv(var):
        raise RuntimeError(f"Sin conectar: falta {var}")
    req = urllib.request.Request(f"{base}/api/{ruta}", headers={"Authorization": f"Bearer {os.getenv(var) or ''}"})
    with urllib.request.urlopen(req, timeout=8) as r:
        return json.load(r)


def hoy_habitos(s, hoy):
    plan, hecho = set(s["plan"].get(hoy, [])), set(s["log"].get(hoy, []))
    r = {x["id"]: x for x in rachas(s, hoy)["habitos"]}
    # orden: su sitio en la lista de hábitos, para que la portada reordene al marcar sin perderlo
    # base: la racha sin contar hoy (marcar suma uno); juego: hoy la pide y hay racha; libre: descansa hoy (y por qué)
    # exigido: hoy lo pide la regla de rachas. Sin hacer, sin exigir y con racha viva, los clientes lo pintan «al día»
    habitos = [{"id": h["id"], "n": h["n"], "c": h["c"], "plan": h["id"] in plan, "hecho": h["id"] in hecho,
                "racha": r[h["id"]]["racha"], "base": r[h["id"]]["base"], "rota": r[h["id"]]["rota"],
                "juego": r[h["id"]]["en_juego"], "libre": r[h["id"]]["libre"],
                "cubierto": r[h["id"]]["cubierto"], "exigido": r[h["id"]]["exigido"], "orden": i} for i, h in enumerate(s["habits"])]
    habitos.sort(key=lambda h: (not h["plan"], h["hecho"] or bool(h["cubierto"])))   # lo planificado y sin hacer, primero
    pesos = sorted(s["peso"].items())
    semana = [kg for d, kg in pesos if d > (date.fromisoformat(hoy) - timedelta(days=7)).isoformat()]
    return {"habitos": habitos,
            "peso": {"dia": pesos[-1][0], "kg": pesos[-1][1], "serie": serie(s["peso"], hoy),
                     "media": round(sum(semana) / len(semana), 1) if semana else None} if pesos else None}


def serie(por_dia, hasta, n=7):
    """Los n días que acaban en `hasta`, del más viejo al más nuevo (None donde no hay dato): las líneas de la portada."""
    d = date.fromisoformat(hasta)
    return [por_dia.get((d - timedelta(days=i)).isoformat()) for i in range(n - 1, -1, -1)]


def olvidos(s, hoy):
    """Para el fantasma de la portada: lo planificado ayer sin hacer y los días desde el último hábito marcado."""
    d = date.fromisoformat(hoy)
    ayer = (d - timedelta(days=1)).isoformat()
    con_algo = [x for x, ids in s["log"].items() if ids and x <= hoy]
    return {"ayer": [{"id": h["id"], "n": h["n"]} for h in s["habits"]
                     if h["id"] in s["plan"].get(ayer, []) and h["id"] not in s["log"].get(ayer, [])],
            "sin_venir": (d - date.fromisoformat(max(con_algo))).days if con_algo else 0}


_SP500 = {"t": 0.0, "d": None}


@app.get("/api/sp500")
def sp500(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """El S&P 500 de la última sesión (barras de 5 min de Yahoo, 5 min en memoria): la pantalla de los becarios y del
    personaje inversor del aparato Oficina (oficina.js) lo sigue (03/12, Yago). Sin Yahoo, puntos vacíos y se mueve sola."""
    exige(todo_sesion, authorization)
    if time.time() - _SP500["t"] > 300:
        try:
            r = inversiones._yahoo("https://query1.finance.yahoo.com/v8/finance/chart/%5EGSPC?range=1d&interval=5m")["chart"]["result"][0]
            cierres = [round(x, 2) for x in r["indicators"]["quote"][0]["close"] if x is not None]
            base = r["meta"].get("chartPreviousClose") or r["meta"].get("previousClose")
            _SP500["d"] = {"puntos": cierres, "anterior": base, "cambio_pct": cierres[-1] / base - 1 if cierres and base else None}
        except Exception:
            pass   # se queda lo último (o nada)
        _SP500["t"] = time.time()
    return _SP500["d"] or {"puntos": []}


@app.get("/api/fantasma")
def fantasma(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Lo justo para el fantasma de cada página; /api/hoy pregunta a todas las apps y es más lento."""
    exige(todo_sesion, authorization)
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    hoy = date.today().isoformat()
    return {"habitos": [{k: h[k] for k in ("id", "plan", "hecho")} for h in hoy_habitos(s, hoy)["habitos"]], **olvidos(s, hoy),
            "ajustes": lee_ajustes()}


def hoy_salud(s, hoy):
    """El sueño de anoche y los pasos de ayer (lo último que hay), cada uno con su media y su línea de 7 días."""
    d = date.fromisoformat(hoy)
    ultimos = [s["salud"].get((d - timedelta(days=i)).isoformat(), {}) for i in range(8)]

    def ver(k, desde):
        xs = [x[k] for x in ultimos[desde:desde + 7] if x.get(k)]
        return {"ultimo": ultimos[desde].get(k), "media": round(sum(xs) / len(xs)) if xs else None,
                "serie": [x.get(k) for x in reversed(ultimos[desde:desde + 7])]}
    return {"sueno": ver("sueno", 0), "pasos": ver("pasos", 1)}


def hoy_anio(s, hoy):
    """Un nivel 0-3 por día desde el 1 de enero: la parte de tus hábitos que hiciste. El año en puntos."""
    d, total, out = date(int(hoy[:4]), 1, 1), max(1, len(s["habits"])), []
    while (dia := d.isoformat()) <= hoy:
        out.append(min(3, -(-len(s["log"].get(dia, [])) * 3 // total)))   # techo de hechos/total en tercios
        d += timedelta(days=1)
    return out


def hoy_carrera(s, hoy):
    c = carrera.informe(s, date.fromisoformat(hoy))
    prox = next((a for a in c["agenda"] if a["dia"] >= hoy and not a["hecho"]), None)
    return {"estimacion": c["estimacion"]["seg"], "objetivo": c["objetivo"]["seg"], "semana": c["semana"],
            "n_semanas": c["n_semanas"], "fase": c["fase"], "proxima": prox,
            "hoy_hecho": any(a["dia"] == hoy and a["hecho"] for a in c["agenda"])}


def hoy_entreno(s, hoy):
    """Lo que toca entrenar hoy, para el widget del iPhone: la rutina de la sesión de cada hábito planificado
    (o la única rutina del hábito, si no tiene sesión) y si ya está hecho."""
    rutinas, sesion = {r["id"]: r for r in s["rutinas"]}, s["sesion"].get(hoy, {})
    hecho, out = set(s["log"].get(hoy, [])), []
    for h in s["habits"]:
        suyas = [r for r in s["rutinas"] if r["hab"] == h["id"]]
        r = rutinas.get(sesion.get(h["id"])) or (suyas[0] if len(suyas) == 1 else None)
        if (h["id"] in s["plan"].get(hoy, []) or h["id"] in sesion) and (r or suyas):
            out.append({"id": h["id"], "n": r["n"] if r else h["n"], "tipo": (r or suyas[0])["tipo"],
                        "rutina": r["id"] if r else "", "hecho": h["id"] in hecho})
    return out


def hoy_gastos():
    r = de_otra("gastos", "resumen")
    quedan = r["dias"] - r["hechos"] + 1 if r["actual"] else 0
    return {"total": r["total"], "presu": r["presu"], "ayer": r["ayer"], "inicio": r["inicio"], "fin": r["fin"],
            "quedan": quedan, "al_dia": round((r["presu"] - r["total"]) / quedan, 2) if r["presu"] and quedan else None}


# ---------- mañana, cierre del día y diario (diario.py, Yago 09/12: los hábitos en Tom, sin Telegram) ----------
@app.get("/api/manana")
def aviso_manana(dia: str = "", todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """El aviso de la mañana de ese día (por defecto hoy) que Tom programa en local: {dia, titulo, cuerpo, habitos}."""
    exige(todo_sesion, authorization)
    dia = dia if re.fullmatch(r"\d{4}-\d{2}-\d{2}", dia or "") else date.today().isoformat()
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    try:
        eventos = agenda.rango(dia, dia)
    except Exception:
        eventos = []
    try:
        vencen = [x["t"] for x in vault.tareas() if x["due"] == dia]
    except Exception:
        vencen = []
    return diario.manana(s, dia, eventos, vencen)


@app.post("/api/diario/mejor")
def diario_mejor(d: dict = Body(...), todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{dia, texto}: «lo mejor del día» que contestas en el cierre de Tom. Se guarda y se reescribe la nota del día."""
    exige(todo_sesion, authorization)
    dia = str(d.get("dia") or "")
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", dia):
        dia = date.today().isoformat()
    texto = diario.pon_mejor(dia, d.get("texto"))
    try:
        diario.diario(dia)
    except Exception as e:   # lo guardado no se pierde: el diario de la noche lo recoge
        print("diario:", e, flush=True)
    return {"dia": dia, "mejor": texto}


@app.get("/api/hoy")
def portada(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    hoy = date.today().isoformat()
    hh, fallos = hoy_habitos(s, hoy), fallos_mes(s, hoy)
    for h in hh["habitos"]:
        h["fallos"] = fallos.get(h["id"], 0)   # las veces que lo has fallado este mes (las multas, contadas)
    return {
        "hoy": hoy,
        "ajustes": lee_ajustes(),
        **hh,
        **olvidos(s, hoy),
        "salud": hoy_salud(s, hoy),
        "pantalla": resumen_pantalla(lee_pantalla(), hoy),
        "anio": hoy_anio(s, hoy),
        "carrera": trozo(lambda: hoy_carrera(s, hoy)),
        "entreno": hoy_entreno(s, hoy),
        # lo que vence hoy o ya venció; lo sin fecha se queda en pendientes.html
        "tareas": trozo(lambda: [t for t in vault.tareas() if t["due"] and t["due"] <= hoy]),
        "leer": trozo(lambda: len(vault.lecturas())),
        "gastos": trozo(hoy_gastos),
    }


# ---------- las series del Hoy a tu manera (series.py, rediseño de Tom: widgets que crea Yago) ----------
_cartera_cache = {"t": 0.0, "serie": []}


def serie_cartera_cacheada():
    """La serie de la cartera (inversiones.informe) pesa: se guarda 10 minutos."""
    if time.time() - _cartera_cache["t"] > 600:
        _cartera_cache["serie"] = [(p["dia"], p["valor"]) for p in inversiones.informe()["serie"]]
        _cartera_cache["t"] = time.time()
    return _cartera_cache["serie"]


@app.get("/api/series/catalogo")
def series_catalogo(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    return series.catalogo(s)


@app.get("/api/series")
def series_datos(datos: str = "", todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Cada dato pedido (datos=a,b,c), día a día del último año: lo pintan los widgets del hub."""
    exige(todo_sesion, authorization)
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    hoy = date.today().isoformat()
    ids = [x.strip() for x in datos.split(",") if x.strip()][:24]
    gastos_estado, resumen_ciclo = {}, {}

    def gastos():
        if not gastos_estado:
            gastos_estado.update(de_otra("gastos", "estado"))
        return gastos_estado

    def resumen():
        if not resumen_ciclo:
            resumen_ciclo.update(de_otra("gastos", "resumen"))
        return resumen_ciclo

    hs = rachas(s, hoy, con_libres=True)["habitos"]
    rs = {x["id"]: x["racha"] for x in hs}
    fuera = (date.today() + timedelta(days=60)).isoformat()
    otras = {"gastos": gastos, "resumen": resumen, "cartera": serie_cartera_cacheada,
             "hechas": vault.hechas, "abiertas": vault.tareas,
             "proximos": lambda: [e for e in agenda.rango(hoy, fuera) if (e.get("fin_dia") or e["dia"]) >= hoy]}
    return series.calcula(s, ids, hoy, otras, racha=rs.get, libres={x["id"]: x["libres"] for x in hs})


_mundo_cache = {"t": 0.0, "datos": None}


@app.get("/api/mundo")
def mundo_islas(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """El estado de cada isla del archipiélago con los datos de verdad (series.islas): lo piden el hub y Tom al abrirlo.
    Se guarda 5 minutos: junta la cartera, dos años de ciclos de gastos y todo el vault."""
    exige(todo_sesion, authorization)
    if _mundo_cache["datos"] is not None and time.time() - _mundo_cache["t"] < 300:
        return _mundo_cache["datos"]
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    hoy = date.today().isoformat()
    rs = {x["id"]: {"racha": x["racha"], "hecho": x["hecho"]} for x in rachas(s, hoy)["habitos"]}
    otras = {"resumen_de": lambda dia: de_otra("gastos", f"resumen?dia={dia}" if dia else "resumen"),
             "inversiones": inversiones.informe, "todas": vault.todas, "ciclo": vault.ciclo}
    islas = series.islas(s, hoy, otras, rachas=rs)
    datos = {"hoy": hoy, "islas": islas, "apunta": series.te_necesita(islas, hoy_habitos(s, hoy)["habitos"]),
             "tiempo": tiempo_mundo(hoy)}
    _mundo_cache.update(t=time.time(), datos=datos)
    return datos


def tiempo_mundo(hoy):
    """El tiempo de hoy para el archipiélago: sol, nubes, lluvia o nieve (Open-Meteo, el mismo de diario.py)."""
    try:
        diario.tiempo(hoy)
        codigo = diario._TIEMPO["d"].get(hoy, (None, None, None, None))[3]
    except Exception:
        return None
    return series.cielo(codigo)


# ---------- Claude con todo tu contexto (charla.py, la sección «Claude» de Tom) ----------
def contexto_yo():
    """Todo lo tuyo en un dict compacto para el prompt de charla.py. Cada trozo, por su cuenta: si uno falla, sale el resto."""
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    h0 = date.today()
    hoy = h0.isoformat()
    nombre = {h["id"]: h["n"] for h in s["habits"]}
    rutina = {r["id"]: r["n"] for r in s["rutinas"]}
    dias = lambda a, b: [(h0 + timedelta(days=i)).isoformat() for i in range(a, b)]

    def habitos():
        r = rachas(s, hoy)
        return [{"n": h["n"], "meta": f"{x['goal']}/sem" + (f" cada {x['cada']} sem" if x["cada"] > 1 else ""),
                 "racha": h["racha"], "hoy": "hecho" if h["hecho"] else "cubierto" if h["cubierto"] else h["libre"] or
                 ("toca" if h["exigido"] else "libre"),
                 "ultimos_28_dias": sum(h["id"] in s["log"].get(d, []) for d in dias(-27, 1))}
                for h, x in zip(r["habitos"], s["habits"])]

    def plan():
        return {d: [rutina.get(s["sesion"].get(d, {}).get(h)) or nombre.get(h, h) for h in s["plan"].get(d, [])]
                for d in dias(-7, 8) if s["plan"].get(d)}

    def hecho():
        return {d: [nombre.get(h, h) for h in s["log"][d]] for d in dias(-14, 1) if s["log"].get(d)}

    def semanas():
        lunes = h0 - timedelta(days=h0.weekday())
        return [{k: v for k, v in semana_de(s, l, hoy).items() if k != "habitos"} for l in (lunes - timedelta(days=7), lunes)]

    def proximos():
        return [{"dia": e["dia"], "hora": e.get("inicio") or "", "t": e["t"], "cal": e.get("cal")}
                for e in agenda.rango(hoy, (h0 + timedelta(days=21)).isoformat())][:40]

    def tareas():
        ts = vault.tareas()
        corte = (h0 + timedelta(days=21)).isoformat()
        con = [{"t": x["t"], "due": x["due"], "grupo": x.get("grupo")} for x in ts if x["due"] and x["due"] <= corte]
        return {"con_fecha": sorted(con, key=lambda x: x["due"])[:40], "sin_fecha": len([x for x in ts if not x["due"]])}

    def cartera():
        inf = inversiones.informe(h0)
        return {"posiciones": [{"n": x["nombre"], "tipo": x["tipo"], "peso": x["peso"],
                                **({"rent": x.get("rent")} if inf["mirar"] else {})} for x in inf["posiciones"] if x["cantidad"] > 0],
                "planes": inf["planes"], "perfil": {k: inf["perfil"].get(k) for k in ("horizonte", "objetivo", "aportacion", "tolerancia")},
                "no_mires": not inf["mirar"]}

    return {
        "habitos": trozo(habitos), "plan_y_sesiones": trozo(plan), "hecho_14_dias": trozo(hecho), "semanas": trozo(semanas),
        "entreno_hoy": trozo(lambda: hoy_entreno(s, hoy)), "carrera": trozo(lambda: hoy_carrera(s, hoy)),
        "peso": dict(sorted(s["peso"].items())[-20:]), "salud_14_dias": {d: {k: v for k, v in s["salud"][d].items() if k != "fases"} for d in dias(-13, 1) if d in s["salud"]},
        "movil": trozo(lambda: resumen_pantalla(lee_pantalla(), hoy)), "gastos_ciclo": trozo(lambda: de_otra("gastos", "resumen")),
        "cartera": trozo(cartera), "calendario_21_dias": trozo(proximos), "pendientes": trozo(tareas),
        "lo_que_usa_30_dias": trozo(lambda: uso.lineas(30)), "comodines": s["comodines"],
    }


# ---------- tu año en números (anio.py) ----------
def datos_anio(n):
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    try:
        g = de_otra("gastos", "estado")
    except Exception:
        g = {}
    return anio.calcula(s, g, lee_pantalla(), inversiones.informe(), uso.informe(365), n)


@app.get("/api/anio")
def tu_anio(anio_: int = Query(None, alias="anio"), todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    n = anio_ or date.today().year
    return {"datos": datos_anio(n), "lectura": anio.lectura_guardada(n), "puntos": hoy_anio(
        clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({}), min(f"{n}-12-31", date.today().isoformat()))}


@app.post("/api/anio/lectura")
def tu_anio_lectura(d: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Pide (o rehace) el titular y las tres frases de Claude. Tarda unos 20 s."""
    exige(todo_sesion, authorization)
    n = int(d.get("anio") or date.today().year)
    try:
        return anio.lectura(datos_anio(n), forzar=bool(d.get("forzar")))
    except Exception as e:
        raise HTTPException(502, f"Claude no ha contestado: {str(e)[:200]}")


@app.get("/api/charla")
def charla_lista(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return {"hilos": charla.hilos()}


@app.post("/api/charla")
def charla_pregunta(d: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{q, hilo?}: sin hilo empieza una conversación nueva."""
    exige(todo_sesion, authorization)
    try:
        return charla.pregunta(d.get("q"), d.get("hilo"), contexto_yo)
    except ValueError as e:
        raise HTTPException(400, str(e))


@app.post("/api/charla/borra")
def charla_borra(d: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{id} un mensaje o {hilo} la conversación entera."""
    exige(todo_sesion, authorization)
    charla.borra(str(d.get("id") or ""), str(d.get("hilo") or ""))
    return {"ok": True}


# ---------- resumen semanal (GET /api/semana) ----------
def media_dias(por_dia, clave, dias):
    xs = [por_dia[d][clave] for d in dias if por_dia.get(d, {}).get(clave)]
    return (round(sum(xs) / len(xs)), len(xs)) if xs else (None, 0)


def semana_de(s, lunes, hoy):
    """Una semana de lunes a domingo (los días que aún no han llegado no cuentan): hábitos, entrenos, sueño, pasos y peso."""
    dias = [d.isoformat() for d in (lunes + timedelta(days=i) for i in range(7)) if d.isoformat() <= hoy]
    habitos, r = [], {x["id"]: x["racha"] for x in rachas(s, dias[-1])["habitos"]} if dias else {}
    for h in s["habits"]:
        hechos = sum(h["id"] in s["log"].get(d, []) for d in dias)
        # un hábito quincenal no cuenta como meta fallida en su semana de descanso
        objetivo = h["goal"] if h["cada"] == 1 or hechos else 0
        habitos.append({"id": h["id"], "n": h["n"], "c": h["c"], "hechos": hechos, "objetivo": objetivo,
                        "racha": r.get(h["id"], 0)})
    entrenos = [(d, h) for d in dias for h in s["plan"].get(d, []) if es_entreno(s, h)]
    sueno, noches = media_dias(s["salud"], "sueno", dias)
    pasos, con_pasos = media_dias(s["salud"], "pasos", dias)
    pesos = [(d, s["peso"][d]) for d in dias if d in s["peso"]]
    return {"desde": lunes.isoformat(), "hasta": (lunes + timedelta(days=6)).isoformat(), "habitos": habitos,
            "hechos": sum(min(h["hechos"], h["objetivo"]) for h in habitos), "objetivo": sum(h["objetivo"] for h in habitos),
            "entrenos": {"hechos": sum(h in s["log"].get(d, []) for d, h in entrenos), "planificados": len(entrenos)},
            "sueno": {"media": sueno, "noches": noches}, "pasos": {"media": pasos, "dias": con_pasos},
            "peso": {"inicio": pesos[0][1] if pesos else None, "fin": pesos[-1][1] if pesos else None}}


def frases_semana(actual, pasada, gastos, hoy):
    """Dos o tres frases del resumen, sin LLM: lo hecho, el sueño y el dinero."""
    frases = []
    prev = pasada["hechos"] if pasada["objetivo"] else None
    if actual["objetivo"]:
        f = f"Esta semana llevas {actual['hechos']} de {actual['objetivo']} hábitos"
        if prev is not None:
            f += f" (la pasada, {prev} de {pasada['objetivo']})"
        e = actual["entrenos"]
        if e["planificados"]:
            f += f" y {e['hechos']} de {e['planificados']} entrenos"
        frases.append(f + ".")
    partes = []
    if (m := actual["sueno"]["media"]) is not None:
        t = f"duermes {m // 60} h {m % 60:02d} de media"
        if (p := pasada["sueno"]["media"]) is not None and abs(m - p) >= 10:
            t += f", {abs(m - p)} min {'más' if m > p else 'menos'} que la semana pasada"
        partes.append(t)
    if (n := actual["pasos"]["media"]) is not None:
        partes.append(f"das {n:,} pasos al día".replace(",", "."))
    if partes:
        frases.append(("Esta semana " + partes[0] if not frases else partes[0][:1].upper() + partes[0][1:]) +
                      (" y " + partes[1] if len(partes) > 1 else "") + ".")
    extra = []
    pi, pf = actual["peso"]["inicio"], actual["peso"]["fin"]
    if pi is not None and pf is not None and abs(pf - pi) >= 0.1:
        extra.append(f"El peso ha {'bajado' if pf < pi else 'subido'} {abs(pf - pi):.1f}".replace(".", ",") + " kg esta semana.")
    if isinstance(gastos, dict) and gastos.get("presu") and "error" not in gastos:
        queda = round(gastos["presu"] - gastos["total"])
        extra.insert(0, f"Del ciclo te quedan {queda} € de {round(gastos['presu'])} €." if queda >= 0
                     else f"Te has pasado {-queda} € del presupuesto del ciclo.")   # el dinero antes que el peso si no caben las dos
    frases += extra
    return frases[:3] or ["Aún no hay datos para resumir la semana."]


def resumen_semana(s, hoy, gastos):
    d = date.fromisoformat(hoy)
    lunes = d - timedelta(days=d.weekday())
    actual, pasada = semana_de(s, lunes, hoy), semana_de(s, lunes - timedelta(days=7), hoy)
    cambio = {k: (actual[k]["media"] - pasada[k]["media"]) if actual[k]["media"] is not None and pasada[k]["media"] is not None else None
              for k in ("sueno", "pasos")}
    return {"hoy": hoy, "actual": actual, "pasada": pasada, "cambio": cambio, "gastos": gastos,
            "resumen": frases_semana(actual, pasada, gastos, hoy)}


@app.get("/api/semana")
def semana(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """La semana pasada y la actual (lunes a domingo) y 2-3 frases de resumen. La app las enseña en Hoy y avisa el domingo."""
    exige(todo_sesion, authorization)
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    return resumen_semana(s, date.today().isoformat(), trozo(hoy_gastos))


# ---------- Tom: Siri y el modo voz de la app de iPhone ----------
# Las frases rápidas de Siri (sin Claude) van a /api/mueve, /api/toca y /api/presupuesto, que devuelven el texto ya
# listo para leerlo en voz alta. Lo dicho en libre («Dile a Tom…») va a /api/tom, que lo reenvía al bot de Telegram
# por 127.0.0.1: allí está la interpretación con Claude de los mensajes libres, y así hay una sola.
TOM = os.getenv("TOM_URL", "http://127.0.0.1:8091/tom")
SEMANA_ES = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]


def cuando(dia, hoy):
    """Un día dicho como se dice: hoy, mañana, el jueves, el jueves 20."""
    n = (date.fromisoformat(dia) - date.fromisoformat(hoy)).days
    if -1 <= n <= 2:
        return {-1: "ayer", 0: "hoy", 1: "mañana", 2: "pasado mañana"}[n]
    nombre = SEMANA_ES[date.fromisoformat(dia).weekday()]
    return f"el {nombre}" if 0 < n < 7 else f"el {nombre} {int(dia[8:])}"


def a_dia(dia, hoy):
    """«a mañana», «al jueves»."""
    t = cuando(dia, hoy)
    return "al" + t[2:] if t.startswith("el ") else "a " + t


def lista_es(xs):
    xs = [x for x in xs if x]
    return " y ".join([", ".join(xs[:-1]), xs[-1]]) if len(xs) > 1 else (xs[0] if xs else "")


def resumido(xs, n=4):
    """Hasta n en voz alta; del resto, cuántos."""
    return lista_es(xs) if len(xs) <= n else ", ".join(xs[:n]) + f" y {len(xs) - n} más"


def es_entreno(s, hid):
    """Gimnasio, correr o escalar: lo que tiene rutinas que no son de movilidad (la activación y el core se quedan)."""
    return any(r["hab"] == hid and r["tipo"] != "movilidad" for r in s["rutinas"])


def nombre_sesion(s, hid, rid):
    r = next((r for r in s["rutinas"] if r["id"] == rid), None)
    if r:
        return r["n"].split(" · ")[0]   # «Push A · Pecho hombro tríceps» -> «Push A»: se lee en voz alta
    return next((h["n"] for h in s["habits"] if h["id"] == hid), hid)


def mueve_entreno(s, de, a, hoy, hid=None):
    """Pasa el entreno sin hacer de `de` a `a`, con su sesión. Si `a` ya tiene ese mismo hábito, se cambian los
    dos días (nunca se pierde una sesión). Devuelve el texto para Siri; ValueError si no hay nada que mover."""
    if de == a:
        raise ValueError(f"El entreno ya es {cuando(a, hoy)}")
    plan_de, hecho_de = s["plan"].get(de, []), set(s["log"].get(de, []))
    candidatos = [h for h in plan_de if es_entreno(s, h) and h not in hecho_de and (not hid or h == hid)]
    if not candidatos:
        if any(es_entreno(s, h) and (not hid or h == hid) for h in hecho_de):
            raise ValueError(f"El entreno de {cuando(de, hoy)} ya está hecho")
        raise ValueError(f"No tienes entreno {cuando(de, hoy)}")
    ses_de, ses_a = dict(s["sesion"].get(de, {})), dict(s["sesion"].get(a, {}))
    plan_de, plan_a = list(plan_de), list(s["plan"].get(a, []))
    trozos = []
    for h in candidatos:
        uno, otro = ses_de.pop(h, None), ses_a.pop(h, None)
        if h in plan_a:
            if otro:
                ses_de[h] = otro
            if uno:
                ses_a[h] = uno
            trozos.append(f"{nombre_sesion(s, h, uno)} pasa {a_dia(a, hoy)} y {nombre_sesion(s, h, otro)} {a_dia(de, hoy)}")
        else:
            plan_de.remove(h)
            plan_a.append(h)
            if uno:
                ses_a[h] = uno
            trozos.append(f"{nombre_sesion(s, h, uno)} pasa {a_dia(a, hoy)}")
    s["plan"][de], s["plan"][a] = plan_de, plan_a
    s["sesion"][de], s["sesion"][a] = ses_de, ses_a
    texto = lista_es(trozos)
    return clean(s), texto[:1].upper() + texto[1:]


def texto_toca(s, dia, hoy, tareas):
    """Qué toca un día, para leerlo en voz alta: el entreno, lo que falta por marcar (si es hoy) y lo que vence."""
    dicho = cuando(dia, hoy).capitalize()
    items = hoy_entreno(s, dia)
    por_hacer = [x["n"].split(" · ")[0] for x in items if not x["hecho"]]
    hechos = [x["n"].split(" · ")[0] for x in items if x["hecho"]]
    frases = [f"{dicho} toca {lista_es(por_hacer)}." if por_hacer else
              f"{dicho} ya has hecho {lista_es(hechos)}." if hechos else f"{dicho} no tienes entreno."]
    if dia == hoy:
        hecho, plan, ya = set(s["log"].get(dia, [])), set(s["plan"].get(dia, [])), {x["id"] for x in items}
        faltan = [h["n"] for h in s["habits"] if h["id"] not in hecho | ya and (h["goal"] == 7 or h["id"] in plan)]
        if faltan:
            frases.append(f"Te falta {resumido(faltan)}.")
    suyas = [t for t in tareas if t.get("due") == dia]
    vencidas = [t for t in tareas if dia == hoy and t.get("due") and t["due"] < hoy]
    if suyas:
        frases.append("Pendiente: " + resumido([t["t"] + (f" a las {t['hora']}" if t.get("hora") else "") for t in suyas]) + ".")
    if vencidas:
        frases.append(f"Y {len(vencidas)} {'tarea vencida' if len(vencidas) == 1 else 'tareas vencidas'}.")
    return " ".join(frases)


def texto_presupuesto(g):
    """g es hoy_gastos(): lo que llevas en el ciclo de cobro y lo que te queda al día."""
    if not g["presu"]:
        return f"Llevas {round(g['total'])} € este ciclo."
    queda = round(g["presu"] - g["total"])
    if queda < 0:
        return f"Te has pasado {-queda} € del presupuesto de {round(g['presu'])} €."
    texto = f"Te quedan {queda} € de {round(g['presu'])} €"
    if g["quedan"]:
        texto += f" para {g['quedan']} {'día' if g['quedan'] == 1 else 'días'}, unos {round(g['al_dia'])} € al día"
    return texto + "."


@app.post("/api/mueve")
def mueve(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{a, de?, id?}: «mueve el entreno a mañana». de = hoy si no viene; id, un hábito concreto."""
    exige(todo_sesion, authorization)
    hoy = date.today().isoformat()
    destino, de = day(a.get("a")), day(a.get("de")) or hoy
    if not destino:
        raise HTTPException(400, "¿A qué día lo muevo?")
    estado = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    try:
        estado, texto = mueve_entreno(estado, de, destino, hoy, str(a.get("id") or "") or None)
    except ValueError as e:
        raise HTTPException(400, str(e))
    guarda(DB, json.dumps(estado, ensure_ascii=False))
    return {"texto": texto}


@app.get("/api/toca")
def toca(dia: str = "", todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    hoy = date.today().isoformat()
    s = clean(dct(json.loads(DB.read_text("utf-8")))) if DB.exists() else clean({})
    try:
        tareas = vault.tareas()
    except Exception:
        tareas = []   # sin el vault, lo de hábitos sale igual
    return {"texto": texto_toca(s, day(dia) or hoy, hoy, tareas)}


@app.get("/api/presupuesto")
def presupuesto(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    try:
        g = hoy_gastos()
    except Exception as e:
        raise HTTPException(502, f"Gastos no responde: {str(e)[:100]}")
    return {"texto": texto_presupuesto(g), **g}


@app.post("/api/tom")
async def tom(a: dict, request: Request, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{texto, conv?}: lo que le dices a Tom. El bot recuerda los últimos turnos de cada conv 10 minutos.
    Si el iPhone ya no espera (saliste de la app y iOS cortó), lo pedido se hace igual y la respuesta va por Telegram."""
    exige(todo_sesion, authorization)
    texto = str(a.get("texto") or "").strip()[:1000]
    if not texto:
        raise HTTPException(400, "¿Qué le digo a Tom?")
    cuerpo = json.dumps({"texto": texto, "conv": str(a.get("conv") or "iphone")[:64]}).encode()
    try:
        estado, r = await run_in_threadpool(reenvia, TOM, "POST", cuerpo, PASS)
    except Exception:
        raise HTTPException(502, "Tom no responde: el bot de Telegram está parado")
    if estado == 401:
        raise HTTPException(502, "El bot no acepta la clave de todo (TODO_PASS distinta)")
    if estado == 200 and await request.is_disconnected():
        try:
            telegram_todo("🎙️ Tom (lo que le dijiste al salir de la app):\n«" + texto[:200] + "»\n\n" + json.loads(r)["texto"])
        except (ValueError, KeyError, TypeError):
            pass
    return Response(r, status_code=estado, media_type="application/json")


# ---------- el panel del sistema (observa.py + metricas.py → /sistema.html) ----------
_cache_sistema = {}


@app.get("/api/sistema")
def sistema(dias: int = 7, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Accesos, consumo, fallos, servicios y timers de la Pi. Con 60 s de caché: pregunta mucho a systemd."""
    exige(todo_sesion, authorization)
    dias = max(1, min(int(dias), 90))
    c = _cache_sistema.get(dias)
    if c and time.time() - c[0] < 60:
        return c[1]
    import observa
    d = observa.panel(dias)
    _cache_sistema[dias] = (time.time(), d)
    return d


# ---------- capturas compartidas desde Tom ----------
# La hoja de compartir de iOS (HoyCompartir) manda la foto tal cual; el bot la lee como las de Telegram (ticket,
# captura del banco o de Trade Republic, documento) y contesta por Telegram. Aquí solo se reenvía.
FOTO_BOT = TOM.rsplit("/", 1)[0] + "/foto"


@app.post("/api/foto")
async def comparte_foto(request: Request, todo_sesion: str = Cookie(None), authorization: str = Header(None),
                        x_pista: str = Header("")):
    exige(todo_sesion, authorization)
    datos = await request.body()
    if not datos:
        raise HTTPException(400, "Falta la foto")
    if len(datos) > 15 * 2**20:
        raise HTTPException(413, "La foto tiene que pesar menos de 15 MB")
    tipo = (request.headers.get("content-type") or "image/jpeg").split(";")[0]

    def manda():
        q = urllib.request.Request(FOTO_BOT, data=datos, method="POST",
                                   headers={"Authorization": f"Bearer {PASS}", "Content-Type": tipo, "X-Pista": x_pista[:600]})
        try:
            with urllib.request.urlopen(q, timeout=30) as r:
                return r.status, r.read()
        except urllib.error.HTTPError as e:
            return e.code, e.read()
    try:
        estado, r = await run_in_threadpool(manda)
    except Exception:
        raise HTTPException(502, "El bot de Telegram no responde")
    return Response(r, status_code=estado, media_type="application/json")


# ---------- pendientes: el vault de Obsidian (vault.py) ----------
# Las tareas viven en el vault, no en data.json: así las ves en Obsidian junto a las
# que crea el cerebro, y un PUT del cliente no se las puede llevar por delante.
@app.get("/api/bandeja")
def bandeja(solo: str = "", todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    if solo == "tareas":
        return {"tareas": vault.tareas()}
    desde, hasta = vault.ciclo()
    # el board: las abiertas (nueva, activa, bloqueada) y las hechas de este ciclo de 3 semanas
    return {"tareas": vault.tareas(), "hechas": vault.hechas(desde), "ciclo": {"desde": desde.isoformat(), "hasta": hasta.isoformat()},
            "leer": vault.lecturas(), "notas": vault.recientes(), "revisar": vault.revisar(), "hoy": date.today().isoformat()}


@app.get("/api/tablero/historial")
def tablero_historial(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Lo hecho en los ciclos de 3 semanas anteriores (lo que ya salió del board), el más reciente primero."""
    exige(todo_sesion, authorization)
    return {"ciclos": vault.historial()}


@app.post("/api/tarea/estado")
def estado_tarea(t: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{id, estado: nueva|activa|bloqueada|hecha}: la mueve de columna. Devuelve la tarea con su id nuevo."""
    exige(todo_sesion, authorization)
    nueva = _valida(vault.cambia_estado, str(t.get("id") or ""), str(t.get("estado") or ""))
    if not nueva:
        raise HTTPException(404, "Esa tarea ya no está (¿la has cambiado en Obsidian?)")
    return nueva


def _valida(fn, *args):
    try:
        return fn(*args)
    except ValueError as e:
        raise HTTPException(400, str(e))


@app.post("/api/tarea")
def nueva_tarea(t: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    hora = str(t.get("hora") or "")[:5]
    tags = t.get("tags") if isinstance(t.get("tags"), list) else []
    return _valida(vault.nueva_tarea, t.get("t"), day(t.get("due")), hora if len(hora) == 5 and hora[2] == ":" else "",
                   tags, t.get("historia") is True, str(t.get("padre") or ""), t.get("avisar") is True)


# Notas rápidas (vault.RAPIDAS): ideas que no son tareas. «A tarea» la pasa a Pendientes.md.
@app.get("/api/notas")
def notas_rapidas(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return {"notas": vault.notas_rapidas()}


@app.post("/api/nota")
def nueva_nota(n: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _valida(vault.nueva_nota, n.get("t"))


@app.post("/api/nota/edita")
def edita_nota(n: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _valida(vault.edita_nota, str(n.get("id") or ""), n.get("t"))


@app.post("/api/nota/borra")
def borra_nota(n: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _valida(vault.borra_nota, str(n.get("id") or ""))


@app.post("/api/nota/restaura")
def restaura_nota(n: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _valida(vault.restaura_nota, n.get("i"), n.get("linea"))


@app.post("/api/nota/tarea")
def nota_a_tarea(n: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    hora = str(n.get("hora") or "")[:5]
    tags = n.get("tags") if isinstance(n.get("tags"), list) else []
    return _valida(vault.nota_a_tarea, str(n.get("id") or ""), day(n.get("due")),
                   hora if len(hora) == 5 and hora[2] == ":" else "", tags)


@app.post("/api/tarea/orden")
def ordena_tareas(o: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    ids = o.get("ids") if isinstance(o.get("ids"), list) else []
    return _valida(vault.reordena, ids)


# ---------- calendario (agenda.py): eventos propios que se copian a Google e iCloud; las tareas con fecha, del vault ----------
@app.get("/api/calendario")
def calendario(desde: str = "", hasta: str = "", todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    hoy = date.today()
    desde = day(desde) or (hoy - timedelta(days=hoy.day + 7)).isoformat()
    hasta = day(hasta) or (date.fromisoformat(desde) + timedelta(days=50)).isoformat()
    if hasta < desde or (date.fromisoformat(hasta) - date.fromisoformat(desde)).days > 400:
        raise HTTPException(400, "rango de fechas raro")
    tareas = trozo(lambda: [{k: t[k] for k in ("id", "t", "due", "hora", "hecha", "estado", "nota")}
                            for t in vault.todas() if t["t"] and t["due"] and desde <= t["due"] <= hasta])
    # «Mercados» (BCE, Fed, resultados: mercado.py) va aparte: no es un calendario tuyo, no se copia fuera y se ve con un interruptor
    return {"hoy": hoy.isoformat(), "calendarios": agenda.calendarios(), "eventos": agenda.rango(desde, hasta),
            "mercado": mercado.eventos_en(desde, hasta),
            "tareas": tareas if isinstance(tareas, list) else [], "desde": desde, "hasta": hasta}


@app.post("/api/evento")
def evento_nuevo(e: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _valida(agenda.nuevo, e)


@app.post("/api/evento/edita")
def evento_edita(e: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _valida(agenda.edita, str(e.get("id") or ""), e)


@app.post("/api/evento/borra")
def evento_borra(e: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _valida(agenda.borra, str(e.get("id") or ""), day(e.get("dia")) or "")


@app.post("/api/evento/restaura")
def evento_restaura(e: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _valida(agenda.restaura, e.get("evento"))


@app.post("/api/tarea/edita")
def edita_tarea(t: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    hora = str(t.get("hora") or "")[:5]
    nueva = _valida(vault.edita, str(t.get("id") or ""), t.get("t"), day(t.get("due")),
                    hora if len(hora) == 5 and hora[2] == ":" else "",
                    t.get("tags") if isinstance(t.get("tags"), list) else None,   # sin tags, se quedan los que tenía
                    t.get("avisar") if isinstance(t.get("avisar"), bool) else None)   # sin avisar, igual
    if not nueva:
        raise HTTPException(404, "Esa tarea ya no está (¿la has cambiado en Obsidian?)")
    return nueva


@app.post("/api/tarea/borra")
def borra_tarea(t: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Devuelve {ruta, i, linea}: con eso /api/tarea/restaura la vuelve a poner donde estaba."""
    exige(todo_sesion, authorization)
    hecho = vault.borra(str(t.get("id") or ""))
    if not hecho:
        raise HTTPException(404, "Esa tarea ya no está (¿la has cambiado en Obsidian?)")
    return hecho


@app.post("/api/tarea/restaura")
def restaura_tarea(t: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _valida(vault.restaura, t.get("ruta"), t.get("i", 0), t.get("linea"))


@app.post("/api/tarea/hecha")
def tarea_hecha(t: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    nuevo = vault.marca(str(t.get("id") or ""), t.get("hecha", True) is not False)
    if not nuevo:
        raise HTTPException(404, "Esa tarea ya no está (¿la has cambiado en Obsidian?)")
    return {"id": nuevo}


@app.post("/api/leer")
def nueva_lectura(d: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    x = _valida(vault.nueva_lectura, d)
    if d.get("reemplaza"):
        quita_de_cola(str(d["reemplaza"]))
    return x


# Lo que se comparte desde el iPhone (hoja de compartir de Safari): la nota se guarda al momento con lo mínimo, para
# que no se pierda aunque el bot esté parado, y queda en cola. El bot la resume con Claude en su siguiente vuelta
# (igual que un enlace por Telegram) y la nota buena sustituye a la provisional (`reemplaza` en /api/leer).
LEER_COLA = DB.parent / "leer_cola.json"
cerrojo_leer = threading.Lock()


def cola_leer():
    try:
        return [x for x in json.loads(LEER_COLA.read_text("utf-8")) if isinstance(x, dict)]
    except (OSError, json.JSONDecodeError):
        return []


def leer_pendiente(d):
    url = str(d.get("url") or "").strip()
    titulo = " ".join(str(d.get("titulo") or "").split())[:200]
    if titulo.startswith(("http://", "https://")):
        titulo = ""
    nota = " ".join(str(d.get("nota") or "").split())[:500]
    x = vault.nueva_lectura({"url": url, "titulo": titulo or urllib.parse.urlsplit(url).netloc or url, "nota": nota,
                             "source": "iphone", "resumen": "Sin resumir todavía: guardado desde el iPhone."})
    with cerrojo_leer:
        guarda(LEER_COLA, json.dumps([*cola_leer(), {"url": url, "titulo": titulo, "nota": nota, "ruta": x["ruta"],
                                                    "t": datetime.now().isoformat(timespec="seconds")}][-50:],
                                     ensure_ascii=False, indent=1))
    return {**x, "texto": "Guardado en Leer luego"}


def quita_de_cola(ruta):
    with cerrojo_leer:
        cola = cola_leer()
        if any(x.get("ruta") == ruta for x in cola):
            guarda(LEER_COLA, json.dumps([x for x in cola if x.get("ruta") != ruta], ensure_ascii=False, indent=1))


@app.post("/api/leer/pendiente")
def nueva_lectura_pendiente(d: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _valida(leer_pendiente, d)


@app.get("/api/leer/pendiente")
def lecturas_pendientes(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Para el bot: lo compartido que falta por resumir (la nota provisional sigue en el vault)."""
    exige(todo_sesion, authorization)
    return {"cola": [x for x in cola_leer() if vault.de_leer(x.get("ruta"))]}


@app.post("/api/leido")
def marca_leido(d: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    _valida(vault.leido, str(d.get("ruta") or ""))
    return {"ok": True}


# ---------- avisos push ----------
def suscripciones():
    try:
        return [s for s in json.loads(SUBS.read_text("utf-8")) if isinstance(s, dict)]
    except (OSError, json.JSONDecodeError):
        return []


@app.get("/api/push/clave")
def clave_push(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return {"clave": os.getenv("VAPID_PUB") or ""}


@app.post("/api/push/sub")
def alta_push(sub: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    url = str(sub.get("endpoint") or "")
    claves = dct(sub.get("keys"))
    if not url.startswith("https://") or len(url) > 600:
        raise HTTPException(400, "endpoint no válido")
    if not all(isinstance(claves.get(k), str) for k in ("p256dh", "auth")):
        raise HTTPException(400, "faltan las claves de cifrado")
    limpia = {
        "endpoint": url,
        "keys": {"p256dh": claves["p256dh"][:120], "auth": claves["auth"][:60]},
    }
    # un navegador que se resuscribe trae el mismo endpoint: se reemplaza, no se duplica
    otras = [s for s in suscripciones() if s.get("endpoint") != url]
    guarda(SUBS, json.dumps(otras[-19:] + [limpia], ensure_ascii=False))
    return {"ok": True, "total": len(otras[-19:]) + 1}


@app.post("/api/push/baja")
def baja_push(sub: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    url = str(sub.get("endpoint") or "")
    guarda(SUBS, json.dumps([s for s in suscripciones() if s.get("endpoint") != url], ensure_ascii=False))
    return {"ok": True}


# ---------- gastos dentro de todo ----------
# Su frontal se sirve también aquí, el mismo index.html leído de su carpeta, con "/api/"
# cambiado a "/api/<app>/": un solo login (el de todo) y una sola PWA. Las llamadas se reenvían
# por 127.0.0.1 con el bearer de cada app. Sus webs propias siguen igual.
# Los gastos de Aitana son otra instancia de gastos (~/gastos-aitana, :8086): datos aparte, mismo frontal.
GASTOS = Path("/home/pi/gastos/static/index.html")
# La copia de todo de Aitana (~/todo-aitana) apunta GASTOS_URL a :8086 con su propia clave: no tiene la de Yago.
OTRAS = {"gastos": (os.getenv("GASTOS_URL", "http://127.0.0.1:8085"), GASTOS, "GASTOS_PASS", ""),
         "gastos-aitana": ("http://127.0.0.1:8086", GASTOS, "GASTOS_AITANA_PASS", "Aitana")}


def boton(href, texto, actual=False):
    return (f'<a class="c-btn mini" href="{href}" style="text-decoration:none;margin-left:8px"'
            + (' aria-current="true"' if actual else "") + f">{texto}</a>")


# el mismo menú de arriba a la derecha que en las páginas de todo (en la app del iPhone no hay botón
# de atrás). Si la cabecera ya tiene algo empujado a la derecha (.ciclo de gastos), va pegado a eso.
MENU = [("/", "Hoy"), ("/habitos.html", "Hábitos"), ("/pendientes.html", "Pendientes"), ("/entreno.html", "Entreno"),
        ("/salud.html", "Salud"), ("/gastos.html", "Gastos")]
ESTILO_MENU = ("<style>.menu-todo{margin-left:auto;display:flex;gap:6px;max-width:100%;overflow-x:auto;"
               "scrollbar-width:none}.menu-todo a{text-decoration:none}"
               "@media(min-width:920px){.ciclo~.menu-todo{margin-left:0}}</style>")   # en móvil va en su línea


def frontal(nombre):
    # también tras coma: <meta name="calma-datos" content="/api/estado,/api/lista">
    html = OTRAS[nombre][1].read_text("utf-8").replace('"/api/', f'"/api/{nombre}/').replace(',/api/', f',/api/{nombre}/')
    # entrar y salir es el de todo: la cookie de todo es la que abre el reenvío
    html = html.replace(f'"/api/{nombre}/login', '"/api/login').replace(f'"/api/{nombre}/logout', '"/api/logout')
    if quien := OTRAS[nombre][3]:
        html = html.replace("<h1>Gastos</h1>", f"<h1>Gastos · {quien}</h1>", 1)
    # entre los dos gastos se salta con un toque, junto al título
    if nombre.startswith("gastos") and os.getenv("GASTOS_AITANA_PASS"):
        botones = boton("/gastos.html", "Yago", nombre == "gastos") + boton("/gastos-aitana.html", "Aitana", nombre != "gastos")
        html = re.sub(r"(<h1>[^<]*</h1>)", lambda m: m[1] + botones, html, count=1)
    aqui = "/" + nombre.split("-")[0] + ".html"
    menu = ESTILO_MENU + '<nav class="menu-todo">' + "".join(
        f'<a class="c-btn mini" href="{h}">{t}</a>' for h, t in MENU if h != aqui) + "</nav>"
    ancla = "</header>"
    # como las páginas de todo: barra de estado translúcida en la app instalada (los avisos salen de la isla)
    html = html.replace("</title>", '</title>\n<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">'
                        '\n<link rel="manifest" href="/manifest.json" crossorigin="use-credentials">'
                        '\n<script src="/tom.js?v=1"></script>'
                        '\n<script src="/mascota.js?v=6"></script>'
                        # y la transición entre páginas de todo (calma.css, calma.js): la cabecera vuela, la barra quieta
                        '\n<style>@view-transition{navigation:auto}'
                        '@media(prefers-reduced-motion:reduce){@view-transition{navigation:none}}</style>', 1)
    html = html.replace('<html lang="es">', '<html lang="es" data-vt>', 1)
    return HTMLResponse(html.replace(ancla, menu + ancla, 1))


@app.get("/gastos.html")
def frontal_gastos():
    return frontal("gastos")


@app.get("/gastos-aitana.html")
def frontal_gastos_aitana():
    return frontal("gastos-aitana")


def reenvia(url, metodo, cuerpo, clave):
    req = urllib.request.Request(url, data=cuerpo if metodo != "GET" else None, method=metodo,
                                 headers={"Authorization": f"Bearer {clave}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=900) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


@app.api_route("/api/gastos/{ruta:path}", methods=["GET", "POST", "PUT"])
@app.api_route("/api/gastos-aitana/{ruta:path}", methods=["GET", "POST", "PUT"])
async def otra_app(ruta: str, request: Request, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    nombre = request.url.path.split("/")[2]
    base, _, var, _ = OTRAS[nombre]
    clave = os.getenv(var)
    if not clave:
        raise HTTPException(503, f"Falta {var} en el .env de todo (~/bin/claves.sh lo copia)")
    url = f"{base}/api/{ruta}" + (f"?{request.url.query}" if request.url.query else "")
    estado, cuerpo = await run_in_threadpool(reenvia, url, request.method, await request.body(), clave)
    if estado == 401:   # que la página no pida la contraseña de todo en bucle
        raise HTTPException(502, f"{nombre} no acepta la clave que tiene todo: ~/bin/claves.sh")
    return Response(cuerpo, status_code=estado, media_type="application/json")


# ---------- inversiones (inversiones.py; fuera de data.json) ----------
cerrojo_inv = threading.Lock()


def _inv_cambia(fn):
    with cerrojo_inv:
        d = inversiones.lee()
        r = fn(d)
        inversiones.guarda(d)
    return r


@app.get("/api/inversiones")
def inv_informe(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return inversiones.informe()


@app.get("/api/inversiones/hora-tr")
def inv_hora_tr(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """¿A qué hora comprar en Trade Republic? L&S frente al precio justo por tramos de media hora (hora_tr.py)."""
    exige(todo_sesion, authorization)
    import hora_tr
    return hora_tr.analiza()


@app.post("/api/inversiones/csv")
def inv_csv(d: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """El CSV de Trade Republic ({texto}), compartido desde el iPhone a Tom: a tu cartera real de invest (04/12)."""
    exige(todo_sesion, authorization)
    try:
        return inversiones.importa_csv_tr(str(dct(d).get("texto") or ""))
    except ValueError as e:
        raise HTTPException(400, str(e))


@app.get("/api/inversiones/busca")
def inv_busca(q: str = "", todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    try:
        return {"candidatos": inversiones.busca(q)[:8]}
    except Exception as e:
        raise HTTPException(502, f"Yahoo no responde: {e}")


@app.post("/api/inversiones/activo")
def inv_activo(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    a = dct(a)
    a["id"] = inversiones._id(a.get("id") or a.get("simbolo", "").split(".")[0])
    if not a["id"] or not str(a.get("simbolo") or "").strip():
        raise HTTPException(400, "Falta el símbolo")

    def pon(d):
        d["activos"] = [x for x in d["activos"] if x["id"] != a["id"]] + [a]
    _inv_cambia(pon)
    if a["id"] not in {x["id"] for x in inversiones.lee()["activos"]}:
        raise HTTPException(400, "Activo no válido")
    ref = inversiones.lee()["perfil"]["referencia"]   # la primera vez, también la referencia: sin ella no hay comparación
    fallos = inversiones.actualiza([a["simbolo"].upper()] + ([ref] if ref not in inversiones.lee_precios() else []))
    return {"id": a["id"], "fallos": fallos}


@app.post("/api/inversiones/activo/borra")
def inv_borra_activo(a: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    i = str(dct(a).get("id") or "")

    def quita(d):
        if any(o["activo"] == i for o in d["operaciones"]):
            raise HTTPException(409, "Tiene operaciones: bórralas antes")
        d["activos"] = [x for x in d["activos"] if x["id"] != i]
    _inv_cambia(quita)
    return {"ok": True}


@app.post("/api/inversiones/operacion")
def inv_operacion(o: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    o = dct(o)
    o["id"] = inversiones._id(o.get("id")) or f"op{int(time.time() * 1000)}"
    if o["id"].startswith("inv-"):
        raise HTTPException(400, "Esa operación es de invest: cámbiala allí")

    def pon(d):
        d["operaciones"] = [x for x in d["operaciones"] if x["id"] != o["id"]] + [o]
    _inv_cambia(pon)
    if o["id"] not in {x["id"] for x in inversiones.lee()["operaciones"]}:
        raise HTTPException(400, "Operación no válida: revisa fecha, cantidad y precio")
    return {"id": o["id"]}


@app.post("/api/inversiones/operacion/borra")
def inv_borra_operacion(o: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    i = str(dct(o).get("id") or "")
    if i.startswith("inv-"):
        raise HTTPException(400, "Esa operación es de invest: bórrala allí")

    def quita(d):
        viejas = [x for x in d["operaciones"] if x["id"] == i]
        d["operaciones"] = [x for x in d["operaciones"] if x["id"] != i]
        return viejas[0] if viejas else None
    vieja = _inv_cambia(quita)
    if not vieja:
        raise HTTPException(404, "No existe")
    return vieja   # para deshacer: se vuelve a mandar a /api/inversiones/operacion


def _inv_lista(clave, x, nombre):
    """Pone (o cambia, conservando lo que el cliente no manda: `hechos`, `armada`…) un plan o una alerta."""
    x = dct(x)
    x["id"] = inversiones._id(x.get("id")) or f"{clave[0]}{int(time.time() * 1000)}"

    def pon(d):
        viejo = next((y for y in d[clave] if y["id"] == x["id"]), {})
        nuevo = {**viejo, **x}
        if clave == "alertas" and (viejo.get("tipo"), viejo.get("valor")) != (nuevo.get("tipo"), inversiones._num(nuevo.get("valor"))):
            nuevo["armada"], nuevo["ultima"] = True, ""   # otra alerta: vuelve a estar lista
        d[clave] = [y for y in d[clave] if y["id"] != x["id"]] + [nuevo]
    _inv_cambia(pon)
    hecho = next((y for y in inversiones.lee()[clave] if y["id"] == x["id"]), None)
    if not hecho:
        raise HTTPException(400, f"{nombre} no válido: revisa activo e importe")
    return hecho


def _inv_quita(clave, x):
    i = str(dct(x).get("id") or "")

    def quita(d):
        viejo = next((y for y in d[clave] if y["id"] == i), None)
        d[clave] = [y for y in d[clave] if y["id"] != i]
        return viejo
    viejo = _inv_cambia(quita)
    if not viejo:
        raise HTTPException(404, "No existe")
    return viejo   # para deshacer


@app.post("/api/inversiones/plan")
def inv_plan(x: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Un plan de ahorro: {id?, activo, importe, dia 1-28, comision?, desde?, pausado?, nota?}. Lo ejecuta --precios."""
    exige(todo_sesion, authorization)
    return _inv_lista("planes", x, "Plan")


@app.post("/api/inversiones/plan/borra")
def inv_borra_plan(x: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _inv_quita("planes", x)


@app.post("/api/inversiones/alerta")
def inv_alerta(x: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Una alerta: {id?, activo (o "*" para la cartera, solo «cae»), tipo bajo|sobre|cae, valor, nota?}."""
    exige(todo_sesion, authorization)
    return _inv_lista("alertas", x, "Alerta")


@app.post("/api/inversiones/alerta/borra")
def inv_borra_alerta(x: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return _inv_quita("alertas", x)


@app.post("/api/inversiones/perfil")
def inv_perfil(p: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    p = dct(p)
    riesgo = p.pop("riesgo", None)
    for k in ("invest", "tolerancia", "caida"):   # el perfil de riesgo va en «riesgo»; de qué cartera, solo a mano
        p.pop(k, None)
    if riesgo is not None:
        if not isinstance(riesgo, dict):
            raise HTTPException(400, "riesgo: {nivel, horizonte, caida, max_empresa}")
        try:
            inversiones.guarda_riesgo(riesgo)
        except OSError as e:
            raise HTTPException(502, f"No he podido guardarlo en invest: {e}")

    def pon(d):
        if d["perfil"]["invest"]["usuario"]:   # la referencia y el horizonte salen de invest
            p.pop("referencia", None)
            p.pop("horizonte", None)
        d["perfil"] = {**d["perfil"], **p}
    _inv_cambia(pon)
    return inversiones.lee()["perfil"]


# ---------- bancos (bancos.py, Enable Banking): el permiso de cada banco y sus saldos ----------
@app.post("/api/bancos/conecta")
def bancos_conecta(d: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """{banco: santander|n26|tr} → {url} donde dar (o renovar) el permiso."""
    exige(todo_sesion, authorization)
    import bancos
    b = str(d.get("banco") or "")
    if b not in bancos.BANCOS:
        raise HTTPException(400, "Banco desconocido")
    try:
        return {"url": bancos.empieza(b)}
    except RuntimeError as e:
        raise HTTPException(502, str(e))


@app.post("/api/bancos/saldos")
def bancos_saldos(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    import bancos
    _, fallos = bancos.actualiza_saldos()
    return {"fallos": fallos}


@app.get("/bancos/vuelta", response_class=HTMLResponse)
def bancos_vuelta(code: str = "", state: str = "", error: str = "", error_description: str = ""):
    """Adonde manda el banco al dar el permiso. Sin login de la app (puede abrirse en otro navegador): vale el `state`,
    que solo conoce quien pidió el permiso, y Access delante."""
    import html as _h
    import bancos
    if error or not code:
        texto = f"El banco no ha dado el permiso: {_h.escape(error_description or error or 'sin código')}"
    else:
        try:
            b = bancos.termina(code, state)
            bancos.actualiza_saldos()
            texto = f"{bancos.NOMBRES.get(b, b)} conectado. Ya puedes cerrar esta pestaña."
        except (ValueError, RuntimeError) as e:
            texto = f"No se ha podido conectar: {_h.escape(str(e))}"
    return HTMLResponse(f"""<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Bancos</title><link rel="stylesheet" href="/calma.css"><body style="font-family:system-ui;padding:24px;max-width:520px;margin:auto">
<h1 style="font-size:1.3rem">{texto}</h1><p><a href="/inversiones.html#cartera">Volver a Inversiones</a></p></body>""")


@app.post("/api/inversiones/precios")
def inv_precios(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return {"fallos": inversiones.actualiza()}


@app.get("/api/mercado")
def get_mercado(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    """Las fechas de los informes de mercado del sábado y el último entero."""
    exige(todo_sesion, authorization)
    l = mercado.lista()
    return {"fechas": l, "ultimo": {"fecha": l[0], "texto": mercado.informe(l[0])} if l else None,
            "eventos": [e for e in mercado.eventos() if e["dia"] >= date.today().isoformat()][:30]}


@app.get("/api/mercado/{fecha}")
def get_mercado_dia(fecha: str, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    texto = mercado.informe(fecha)
    if texto is None:
        raise HTTPException(404, "No hay informe de ese día")
    return {"fecha": fecha, "texto": texto}


@app.get("/api/inversiones/preguntas")
def inv_preguntas(todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    return {"preguntas": inversiones.preguntas()}


@app.post("/api/inversiones/pregunta")
def inv_pregunta(d: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    try:
        return inversiones.pregunta(d.get("q"))
    except ValueError as e:
        raise HTTPException(400, str(e))


@app.post("/api/inversiones/pregunta/borra")
def inv_pregunta_borra(d: dict, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    inversiones.borra_pregunta(str(d.get("id") or ""))
    return {"ok": True}


@app.get("/api/inversiones/review/{fecha}")
def inv_review(fecha: str, todo_sesion: str = Cookie(None), authorization: str = Header(None)):
    exige(todo_sesion, authorization)
    texto = inversiones.review(fecha)
    if texto is None:
        raise HTTPException(404, "No hay review de ese día")
    return {"fecha": fecha, "texto": texto}


# La portada es el hub del rediseño de Tom (13/12, docs/rediseno.md): el archipiélago y tus widgets. La Hoy de antes
# sigue en /hoy.html (y es la que pide la contraseña). Hábitos, que era el index.html de siempre, vive en /habitos.html.
@app.get("/", include_in_schema=False)
def portada_html():
    return FileResponse(HERE / "static" / "hub.html")


@app.get("/escalada.html", include_in_schema=False)
def escalada_vieja():
    """Fue una sección aparte un día; ahora es la tarjeta Escalada de Entreno."""
    return RedirectResponse("/entreno.html#c-esc")


@app.get("/sueno.html", include_in_schema=False)
def sueno_viejo():
    return RedirectResponse("/salud.html")


@app.get("/habitos.html", include_in_schema=False)
def habitos_html():
    return FileResponse(HERE / "static" / "index.html")


# El estático queda abierto: no lleva datos, y así la PWA puede cargar y pintar
# la pantalla de contraseña cuando /api/state responde 401.
app.mount("/", StaticFiles(directory=HERE / "static", html=True), name="static")
