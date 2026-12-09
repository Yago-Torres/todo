"""El diario que se escribe solo, el mensaje de la mañana y la revisión del domingo (Yago, 09/12: «tener mis hábitos más
presentes, usar menos el móvil y ser más feliz y presente», sin Telegram para esto).

- **Diario**: cada noche (diario.timer, 23:55, y a las 07:30 otra vez el de ayer, para lo marcado tarde y el sueño) se
  escribe en el vault `Diario/<día>.md` un bloque entre `<!-- tom:inicio -->` y `<!-- tom:fin -->`: hábitos hechos y
  saltados, entreno, sueño y pasos, peso, gastos, tareas hechas, notas nuevas, móvil y «lo mejor del día» (lo que
  contestas en el cierre del día de Tom, POST /api/diario/mejor). Lo demás de la nota (lo que escribe Cerebro o tú) no
  se toca.
- **Mañana**: GET /api/manana?dia= da el texto del aviso de la mañana que Tom programa en local (sin APNs no hay push):
  el tiempo, los hábitos del día, lo primero de la agenda y las tareas que vencen.
- **Revisión del domingo** (revision.timer, domingo 19:00): Claude lee los diarios de la semana y los fallos por día y
  escribe `Diario/Semanas/<año>-S<nn>.md`. Tom avisa a las 20:00 y el aviso abre la nota en Obsidian.

    diario.py --dia [AAAA-MM-DD] [--ver]       # el diario de ese día (por defecto hoy) y el de ayer
    diario.py --semana [AAAA-MM-DD] [--ver]    # la revisión de la semana que acaba ese domingo (por defecto, la última)
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.request
from datetime import date, timedelta
from pathlib import Path

import vault

HERE = Path(__file__).parent
MEJOR = Path(os.getenv("TODO_DIARIO", HERE / "diario.json"))   # {día: {"mejor": texto}}: fuera del vault, para que no se pierda
GASTOS = os.getenv("GASTOS_URL", "http://127.0.0.1:8085")
LAT, LON = os.getenv("TIEMPO_LAT", "41.65"), os.getenv("TIEMPO_LON", "-0.88")   # Zaragoza, como tiempo.py del bot
INICIO, FIN = "<!-- tom:inicio -->", "<!-- tom:fin -->"
DIAS = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]
MESES = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]


def lee_mejor():
    try:
        return json.loads(MEJOR.read_text("utf-8"))
    except (OSError, ValueError):
        return {}


def pon_mejor(dia, texto):
    texto = " ".join(str(texto or "").split())[:500]
    d = lee_mejor()
    if texto:
        d[dia] = {**d.get(dia, {}), "mejor": texto}
    else:
        d.pop(dia, None)
    tmp = MEJOR.with_name(MEJOR.name + ".tmp")
    tmp.write_text(json.dumps(d, ensure_ascii=False, indent=1), "utf-8")
    os.replace(tmp, MEJOR)
    return texto


def rato(seg):
    m = round(seg / 60)
    return f"{m // 60} h {m % 60:02d} min" if m >= 60 else f"{m} min"


def fecha_larga(dia):
    d = date.fromisoformat(dia)
    return f"{DIAS[d.weekday()]} {d.day} de {MESES[d.month - 1]}"


# ---------- lo que pasó un día ----------
def habitos_dia(s, dia):
    """(hechos, saltados) con nombre: saltado = lo que el día pedía (plan o regla de rachas) y no se hizo ni estaba libre."""
    import main
    hh = main.hoy_habitos(s, dia)["habitos"]
    hechos = [h for h in hh if h["hecho"]]
    saltados = [h for h in hh if not h["hecho"] and (h["plan"] or h["exigido"]) and not h["libre"] and not h["cubierto"]]
    return hechos, saltados


def gastos_dia(dia, estado=None):
    """[(importe, comercio o categoría)] de ese día en Gastos (sin red o sin clave, [])."""
    try:
        if estado is None:
            req = urllib.request.Request(GASTOS + "/api/estado", headers={"Authorization": f"Bearer {os.environ['GASTOS_PASS']}"})
            with urllib.request.urlopen(req, timeout=20) as r:
                estado = json.load(r)
        return [(g["importe"], g.get("comercio") or g.get("nota") or g.get("cat") or "") for g in estado.get("gastos") or [] if g.get("dia") == dia]
    except Exception:
        return []


def notas_del_dia(dia):
    """Las notas del vault creadas ese día (por su `created:`), sin diarios ni Curro."""
    out = []
    for p in vault.notas():
        rel = p.relative_to(vault.VAULT).as_posix()
        if rel.startswith(("Diario/", "Curro/")):
            continue
        try:
            cabeza = p.read_text("utf-8")[:400]
        except OSError:
            continue
        if re.search(rf"(?m)^created:\s*{dia}\s*$", cabeza):
            out.append(p.stem)
    return sorted(out)


def datos(s, dia, estado_gastos=None, pantalla=None):
    hechos, saltados = habitos_dia(s, dia)
    d = date.fromisoformat(dia)
    return {
        "dia": dia,
        "hechos": [h["n"] for h in hechos],
        "saltados": [h["n"] for h in saltados],
        "rachas": [(h["n"], h["racha"]) for h in hechos if h["racha"] >= 7],
        "gym": [g.get("n") or g.get("rutina") or "Gimnasio" for g in s.get("gym", {}).get(dia, [])],
        "actividad": [" ".join(x for x in (a.get("t") or "Actividad", f"{a['km']:.1f} km".replace(".", ",") if a.get("km") else "",
                                             f"{a['min']} min" if a.get("min") else "", a.get("ritmo") or "") if x)
                      for a in s.get("actividad", {}).get(dia, [])],
        "salud": s.get("salud", {}).get(dia) or {},
        "peso": s.get("peso", {}).get(dia),
        "gastos": gastos_dia(dia, estado_gastos),
        "tareas": [t["t"] for t in vault.hechas(d, d)],
        "notas": notas_del_dia(dia),
        "movil": {a: x for a, x in ((pantalla or {}).get("dias", {}).get(dia) or {}).items() if isinstance(x, dict) and x.get("s")},
        "mejor": lee_mejor().get(dia, {}).get("mejor", ""),
    }


def bloque(x):
    """El trozo de Markdown que va en la nota del día (solo lo que hay: un día sin entreno no dice «sin entreno»)."""
    l = []
    if x["mejor"]:
        l.append(f"> [!heart] Lo mejor del día\n> {x['mejor']}\n")
    if x["hechos"] or x["saltados"]:
        l.append("**Hábitos**")
        # sin casillas: vault.tareas() las tomaría por tareas pendientes
        l += [f"- ✓ {n}" for n in x["hechos"]] + [f"- ✗ {n}" for n in x["saltados"]]
        if x["rachas"]:
            l.append("- 🔥 " + ", ".join(f"{n} {r} días" for n, r in x["rachas"]))
        l.append("")
    cuerpo = []
    if x["gym"] or x["actividad"]:
        cuerpo.append("🏋️ " + " · ".join(x["gym"] + x["actividad"]))
    sal = x["salud"]
    if sal.get("sueno") or sal.get("pasos"):
        cuerpo.append("😴 " + " · ".join(p for p in (f"{rato(sal['sueno'] * 60)} de sueño" if sal.get("sueno") else "",
                                                       f"{sal['pasos']:,} pasos".replace(",", ".") if sal.get("pasos") else "") if p))
    if x["peso"]:
        cuerpo.append(f"⚖️ {x['peso']} kg".replace(".", ","))
    if x["movil"]:
        tot = sum(v["s"] for v in x["movil"].values())
        cuerpo.append(f"📱 {rato(tot)} en " + ", ".join(f"{a} ({rato(v['s'])}, {v['n']} {'vez' if v['n'] == 1 else 'veces'})"
                                                       for a, v in sorted(x["movil"].items(), key=lambda kv: -kv[1]["s"])))
    if x["gastos"]:
        tot = sum(i for i, _ in x["gastos"])
        top = ", ".join(f"{c} {i:.2f} €".replace(".", ",") for i, c in sorted(x["gastos"], key=lambda g: -g[0])[:4] if c)
        cuerpo.append(f"💶 {tot:.2f} € gastados".replace(".", ",") + (f": {top}" if top else ""))
    if cuerpo:
        l += [f"- {c}" for c in cuerpo] + [""]
    if x["tareas"]:
        l.append("**Hecho**")
        l += [f"- ✅ {t}" for t in x["tareas"]] + [""]
    if x["notas"]:
        l.append("**Notas nuevas**: " + ", ".join(f"[[{n}]]" for n in x["notas"]) + "\n")
    return "\n".join(l).strip() or "_Un día sin nada apuntado._"


def escribe(dia, texto_bloque):
    """Pone el bloque en Diario/<día>.md: lo cambia si ya estaba y, si no, lo añade (creando la nota si hace falta)."""
    p = vault.VAULT / "Diario" / f"{dia}.md"
    nuevo = f"{INICIO}\n## {fecha_larga(dia).capitalize()}\n\n{texto_bloque}\n{FIN}"
    if p.exists():
        t = p.read_text("utf-8")
        if INICIO in t and FIN in t:
            t = t[:t.index(INICIO)] + nuevo + t[t.index(FIN) + len(FIN):]
        else:
            t = t.rstrip() + "\n\n" + nuevo + "\n"
    else:
        t = f"---\ntype: diario\ntags: []\ncreated: {dia}\nsource: claude\n---\n# {dia}\n\n{nuevo}\n"
    p.parent.mkdir(parents=True, exist_ok=True)
    vault.escribe(p, t)
    return p


def estado():
    import main
    return main.clean(main.dct(json.loads(main.DB.read_text("utf-8")))) if main.DB.exists() else main.EMPTY


def diario(dia, ver=False):
    import main
    s = estado()
    x = datos(s, dia, pantalla=main.lee_pantalla())
    b = bloque(x)
    if ver:
        print(f"--- {dia}\n{b}")
        return b
    escribe(dia, b)
    return b


# ---------- el aviso de la mañana ----------
_TIEMPO = {"t": 0.0, "d": {}}
CIELO = {0: "despejado", 1: "casi despejado", 2: "algunas nubes", 3: "nublado", 45: "niebla", 48: "niebla", 51: "llovizna",
         53: "llovizna", 55: "llovizna", 61: "lluvia", 63: "lluvia", 65: "mucha lluvia", 71: "nieve", 73: "nieve", 75: "nieve",
         80: "chubascos", 81: "chubascos", 82: "chubascos fuertes", 95: "tormenta", 96: "tormenta", 99: "tormenta"}


def tiempo(dia):
    """«14° / 4°, nublado, 60 % de lluvia» para ese día (Open-Meteo, una hora en memoria). Sin red, ""."""
    if time.time() - _TIEMPO["t"] > 3600:
        try:
            url = (f"https://api.open-meteo.com/v1/forecast?latitude={LAT}&longitude={LON}&timezone=Europe%2FMadrid&forecast_days=3"
                   "&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code")
            with urllib.request.urlopen(url, timeout=10) as r:
                dd = json.load(r)["daily"]
            _TIEMPO["d"] = {f: (mx, mn, p, c) for f, mx, mn, p, c in zip(dd["time"], dd["temperature_2m_max"], dd["temperature_2m_min"],
                                                                        dd["precipitation_probability_max"], dd["weather_code"])}
            _TIEMPO["t"] = time.time()
        except Exception:
            return ""
    t = _TIEMPO["d"].get(dia)
    if not t or t[0] is None:
        return ""
    mx, mn, p, c = t
    return f"{round(mx)}° / {round(mn)}°, {CIELO.get(c, 'variable')}" + (f", {p} % de lluvia" if p and p >= 30 else "")


def manana(s, dia, agenda=(), tareas=()):
    """{dia, titulo, cuerpo, habitos: [{id, n}]}: el aviso de la mañana. `habitos` son los que el día pide, para la lista
    con botones del aviso (Tom pone como mucho cuatro y, al marcar uno, lo vuelve a sacar con los que quedan)."""
    import main
    hh = main.hoy_habitos(s, dia)["habitos"]
    pide = [h for h in hh if not h["hecho"] and (h["plan"] or h["exigido"]) and not h["libre"] and not h["cubierto"]]
    pide.sort(key=lambda h: (not h["juego"], -h["racha"], h["orden"]))   # primero lo que tiene racha en juego
    l = []
    if t := tiempo(dia):
        l.append(t.capitalize())
    if pide:
        l.append(f"Hoy: {', '.join(h['n'] for h in pide)}.")
    eventos = sorted((e for e in agenda if e.get("dia") == dia), key=lambda e: e.get("inicio") or "")
    if eventos:
        e = eventos[0]
        l.append(f"{e.get('inicio') or 'Todo el día'} {e['t']}" + (f" (y {len(eventos) - 1} más)" if len(eventos) > 1 else "") + ".")
    if tareas:
        l.append(f"{len(tareas)} {'tarea vence' if len(tareas) == 1 else 'tareas vencen'} hoy: {tareas[0]}" + ("…" if len(tareas) > 1 else "."))
    return {"dia": dia, "titulo": f"Buenos días · {fecha_larga(dia)}", "cuerpo": "\n".join(l) or "Día libre. Disfrútalo.",
            "habitos": [{"id": h["id"], "n": h["n"]} for h in pide]}


# ---------- la revisión del domingo ----------
PROMPT = """Eres quien me ayuda a revisar mi semana, como un amigo que me conoce. Esta es mi semana del {ini} al {fin}, sacada de mi
diario (lo escribe solo mi sistema: hábitos, entreno, sueño, gastos, móvil y «lo mejor del día» que contesto cada noche).

Lo que quiero este año: tener mis hábitos presentes, usar menos el móvil, tener la vida organizada y ser más feliz y
estar más presente.

{dias}

Hábitos que más salto en las últimas 4 semanas, y qué día de la semana: {fallos}

Escribe en Markdown, de tú, en español de España, cercano y directo, sin frases de autoayuda ni emojis de adorno.
Con estos apartados (`##`), unas 250 palabras en total:
## Cómo ha ido
Dos o tres frases honestas, con datos concretos de la semana.
## Lo mejor
Lo bueno de la semana, sacado de «lo mejor del día» y de lo que hice. Si no hay nada apuntado, dilo en una línea.
## Lo que se cae
Qué hábitos fallan y si hay un día o un patrón (por ejemplo, el móvil sube los días que duermo poco). Una propuesta
pequeña y concreta para cada uno, como mucho tres.
## Para esta semana
Tres prioridades concretas para la semana que viene, en lista.
No inventes nada que no esté en los datos. No menciones nada de universidad, estudios, títulos ni exámenes."""


def fallos_por_dia(s, hasta, semanas=4):
    """«Gimnasio 3 (sobre todo los lunes), No fumar 2»: lo saltado en las últimas `semanas`, con el día que más falla."""
    cuenta = {}
    d0 = date.fromisoformat(hasta)
    for i in range(semanas * 7):
        dia = (d0 - timedelta(days=i)).isoformat()
        _, saltados = habitos_dia(s, dia)
        for h in saltados:
            c = cuenta.setdefault(h["n"], [0] * 7)
            c[date.fromisoformat(dia).weekday()] += 1
    orden = sorted(cuenta.items(), key=lambda kv: -sum(kv[1]))[:6]
    return ", ".join(f"{n} {sum(c)} (sobre todo los {DIAS[c.index(max(c))]})" if max(c) >= 2 else f"{n} {sum(c)}"
                     for n, c in orden) or "ninguno"


def claude(texto):
    c = os.environ.get("CLAUDE_BIN", str(Path.home() / ".local/bin/claude"))
    r = subprocess.run([c, "-p", "--model", os.environ.get("DIARIO_MODEL", "sonnet"), "--tools", "", "--strict-mcp-config",
                        "--no-session-persistence"], input=texto, capture_output=True, text=True, timeout=10 * 60)
    if r.returncode or not r.stdout.strip():
        raise RuntimeError((r.stderr or r.stdout or "sin respuesta")[-300:])
    t = r.stdout.strip()
    return t[t.find("## "):] if "## " in t else t


def semana_de(domingo):
    a, n, _ = date.fromisoformat(domingo).isocalendar()
    return f"{a}-S{n:02d}"


def revision(domingo, ver=False):
    import main
    s, pantalla = estado(), main.lee_pantalla()
    fin = date.fromisoformat(domingo)
    dias = [(fin - timedelta(days=6 - i)).isoformat() for i in range(7)]
    texto_dias = "\n\n".join(f"### {fecha_larga(d)}\n{bloque(datos(s, d, pantalla=pantalla))}" for d in dias)
    md = claude(PROMPT.format(ini=fecha_larga(dias[0]), fin=fecha_larga(dias[-1]), dias=texto_dias, fallos=fallos_por_dia(s, domingo)))
    sem = semana_de(domingo)
    nota = (f"---\ntype: diario\ntags: [revision]\ncreated: {date.today().isoformat()}\nsource: claude\n---\n"
            f"# Semana {sem}\n\n{md}\n\nDías: " + " · ".join(f"[[{d}]]" for d in dias) + "\n")
    if ver:
        print(nota)
        return nota
    p = vault.VAULT / "Diario" / "Semanas" / f"{sem}.md"
    p.parent.mkdir(parents=True, exist_ok=True)
    vault.escribe(p, nota)
    return nota


if __name__ == "__main__":
    a = sys.argv[1:]
    ver = "--ver" in a
    fechas = [x for x in a if re.fullmatch(r"\d{4}-\d{2}-\d{2}", x)]
    if a[:1] == ["--dia"]:
        d = date.fromisoformat(fechas[0]) if fechas else date.today()
        for x in (d - timedelta(days=1), d):   # ayer también: lo marcado tarde y el sueño que llega por la mañana
            diario(x.isoformat(), ver)
    elif a[:1] == ["--semana"]:
        d = date.fromisoformat(fechas[0]) if fechas else date.today()
        revision((d - timedelta(days=(d.weekday() + 1) % 7)).isoformat(), ver)   # el último domingo (hoy si lo es)
    else:
        print(__doc__)
