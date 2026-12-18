"""Las cuentas del banco por Enable Banking (PSD2): saldos para el patrimonio de Inversiones y movimientos para Gastos.

Lo pidió Yago el 01/12/2026: las capturas del banco al bot se leían mal y quería «la suma de dinero de mis cuentas, que
tenga en cuenta posibles traspasos entre ellas, y me ponga total de lo que tengo y dónde está». Cuentas: Santander
(nómina), N26 (alquiler y recibos) y Trade Republic (inversiones y colchón).

- Enable Banking es gratis en modo restringido (uso personal, solo las cuentas enlazadas en su Control Panel). App en
  producción; su id en `.env` (`ENABLEBANKING_APP_ID`) y la clave privada RSA en `~/configs/enablebanking/private.key`
  (nunca se imprime ni sale de la Pi). Cada petición lleva un JWT RS256 firmado aquí (`cryptography`, que ya trae
  pywebpush: sin dependencias nuevas).
- Permiso por banco: `empieza(banco)` pide a Enable Banking la URL de autorización (`POST /auth`); el banco devuelve a
  `https://todo.yagotg.dev/bancos/vuelta?code=…&state=…` y `termina(code, state)` crea la sesión (`POST /sessions`).
  Dura `maximum_consent_validity` del banco (~180 días): hay que renovarlo al caducar.
- `bancos.json` junto a data.json (fuera del repo): {sesiones: {banco: {id, valid_until, cuentas: [{uid, iban, nombre,
  moneda}]}}, pendientes: {state: {banco, t}}, saldos: {uid: [{dia, importe}]}}.

    python bancos.py --bancos ES       # los bancos de un país (nombre exacto para empieza)
    python bancos.py --empieza "Banco Santander" ES   # la URL para dar el permiso
    python bancos.py --saldos          # baja y apunta los saldos de hoy
"""
import base64
import json
import os
import secrets
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

API = "https://api.enablebanking.com"
CLAVE = Path(os.getenv("ENABLEBANKING_CLAVE", "/home/pi/configs/enablebanking/private.key"))
VUELTA = os.getenv("ENABLEBANKING_VUELTA", "https://todo.yagotg.dev/bancos/vuelta")
FICHERO = Path(os.getenv("TODO_DB", Path(__file__).parent / "data.json")).with_name("bancos.json")
# los tres de Yago: (nombre en Enable Banking, país). Se confirman con --bancos
BANCOS = {"santander": ("Banco Santander", "ES"), "n26": ("N26", "ES"), "tr": ("Trade Republic", "ES")}


def _b64(b):
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def _jwt():
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import padding
    app = os.environ.get("ENABLEBANKING_APP_ID", "").strip()
    if not app:
        raise RuntimeError("Falta ENABLEBANKING_APP_ID en .env")
    ahora = int(time.time())
    cab = _b64(json.dumps({"typ": "JWT", "alg": "RS256", "kid": app}).encode())
    cuerpo = _b64(json.dumps({"iss": "enablebanking.com", "aud": "api.enablebanking.com", "iat": ahora, "exp": ahora + 3600}).encode())
    clave = serialization.load_pem_private_key(CLAVE.read_bytes(), password=None)
    firma = clave.sign(f"{cab}.{cuerpo}".encode(), padding.PKCS1v15(), hashes.SHA256())
    return f"{cab}.{cuerpo}.{_b64(firma)}"


def api(metodo, ruta, cuerpo=None, params=None):
    url = API + ruta + ("?" + urllib.parse.urlencode(params) if params else "")
    req = urllib.request.Request(url, method=metodo, data=json.dumps(cuerpo).encode() if cuerpo is not None else None,
                                 headers={"Authorization": f"Bearer {_jwt()}", "Content-Type": "application/json", "Accept": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            return json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        detalle = e.read().decode("utf-8", "replace")[:500]
        raise RuntimeError(f"Enable Banking {e.code} en {ruta}: {detalle}") from None


# ---------- estado ----------
def lee():
    try:
        d = json.loads(FICHERO.read_text("utf-8"))
    except (OSError, ValueError):
        d = {}
    return {"sesiones": d.get("sesiones") or {}, "pendientes": d.get("pendientes") or {}, "saldos": d.get("saldos") or {},
            "avisados": d.get("avisados") or []}


def guarda(d):
    tmp = FICHERO.with_name(f".{FICHERO.name}.tmp")
    tmp.write_text(json.dumps(d, ensure_ascii=False, indent=1), "utf-8")
    os.chmod(tmp, 0o600)
    tmp.replace(FICHERO)


# ---------- permiso ----------
def bancos(pais):
    return api("GET", "/aspsps", params={"country": pais, "psu_type": "personal"}).get("aspsps") or []


def empieza(banco):
    """La URL donde dar el permiso a `banco` (clave de BANCOS). Apunta el state para reconocer la vuelta."""
    nombre, pais = BANCOS[banco]
    info = next((a for a in bancos(pais) if a.get("name") == nombre), None)
    if info is None:
        raise RuntimeError(f"Enable Banking no tiene «{nombre}» en {pais}")
    dias = max(1, int(info.get("maximum_consent_validity") or 90 * 86400) // 86400 - 1)
    state = secrets.token_urlsafe(16)
    r = api("POST", "/auth", {"access": {"valid_until": (datetime.now(timezone.utc) + timedelta(days=dias)).isoformat()},
                              "aspsp": {"name": nombre, "country": pais}, "state": state, "redirect_url": VUELTA, "psu_type": "personal"})
    d = lee()
    d["pendientes"] = {k: v for k, v in d["pendientes"].items() if v.get("t", 0) > time.time() - 3600}
    d["pendientes"][state] = {"banco": banco, "t": int(time.time())}
    guarda(d)
    return r["url"]


def termina(code, state):
    """La vuelta del banco: crea la sesión y guarda sus cuentas. Devuelve el banco."""
    d = lee()
    p = d["pendientes"].pop(state, None)
    if not p:
        raise ValueError("Ese permiso no lo he pedido yo (o ha pasado más de una hora)")
    r = api("POST", "/sessions", {"code": code})
    d["sesiones"][p["banco"]] = {
        "id": r["session_id"], "valid_until": (r.get("access") or {}).get("valid_until"), "t": int(time.time()),
        "cuentas": [{"uid": a["uid"], "iban": (a.get("account_id") or {}).get("iban") or "", "nombre": a.get("name") or "",
                     "moneda": a.get("currency") or "EUR"} for a in r.get("accounts") or []]}
    guarda(d)
    return p["banco"]


# ---------- saldos ----------
PREFERIDOS = ("ITAV", "CLAV", "ITBD", "CLBD", "XPCD", "OPAV")   # disponible o contable, de hoy, por orden


def saldo(uid):
    bs = api("GET", f"/accounts/{uid}/balances").get("balances") or []
    for tipo in PREFERIDOS:
        for b in bs:
            if b.get("balance_type") == tipo:
                return float(b["balance_amount"]["amount"])
    return float(bs[0]["balance_amount"]["amount"]) if bs else None


def actualiza_saldos(hoy=None):
    """Baja el saldo de cada cuenta y lo apunta en el día de hoy. Devuelve {uid: importe} y los fallos."""
    hoy = (hoy or date.today()).isoformat()
    d, out, fallos = lee(), {}, []
    for banco, s in d["sesiones"].items():
        for c in s["cuentas"]:
            try:
                v = saldo(c["uid"])
            except Exception as e:
                fallos.append(f"{banco}: {e}"[:300])
                continue
            if v is None:
                continue
            out[c["uid"]] = v
            serie = [x for x in d["saldos"].get(c["uid"], []) if x["dia"] != hoy] + [{"dia": hoy, "importe": round(v, 2)}]
            d["saldos"][c["uid"]] = serie[-800:]
    guarda(d)
    return out, fallos


# ---------- movimientos → Gastos (02/12, Yago: «lleva movimientos de bancos a gastos en vez de capturas») ----------
import hashlib
import calendar
import re

MOVS = FICHERO.with_name("bancos-movs.json")   # {uid: {banco, iban4, movs: [lo que da Enable Banking]}}
GASTOS = os.getenv("GASTOS_URL", "http://127.0.0.1:8085")
INVEST_CARTERAS = Path(os.getenv("INVEST_DATOS", "/home/pi/invest/datos")) / "carteras.json"
YO = re.compile(r"yago torres|torres garcia,? yago", re.I)
INTERNO = re.compile(r"de compartido|a cuenta principal", re.I)
SEMANAL = re.compile(r"regla autom[aá]tica", re.I)   # lo que entra cada semana en el espacio compartido de N26: ingreso (Yago, 02/12)
ALQUILER = re.compile(r"alquiler", re.I)            # lo que te pasa tu compañero del alquiler: se descuenta del cargo (tu mitad neta)
MARGEN = 5   # días entre el cargo del banco y lo apuntado a mano o por captura (el banco fecha cuando liquida)


def lee_movs():
    try:
        return json.loads(MOVS.read_text("utf-8"))
    except (OSError, ValueError):
        return {}


def junta(viejo, nuevos, desde):
    """Lo de antes del corte se queda; lo de después, lo que dice el banco ahora. El corte es `desde` o la fecha más
    antigua que devuelve el banco si es anterior: Trade Republic da cargos de antes de `date_from` y sin referencia,
    y cada pasada los volvía a juntar con los guardados (13/12: cada cargo de su tarjeta apuntado hasta 5 veces)."""
    corte = min([desde] + [m["booking_date"] for m in nuevos if m.get("booking_date")])
    return [m for m in viejo if (m.get("booking_date") or "") < corte] + nuevos


def actualiza_movimientos(dias=None):
    """Baja los movimientos de cada cuenta desde 5 días antes del último que hay (o `dias` atrás) y los junta."""
    d, guardado, fallos = lee(), lee_movs(), []
    for banco, s in d["sesiones"].items():
        for c in s["cuentas"]:
            viejo = guardado.get(c["uid"], {}).get("movs") or []
            ult = max((m.get("booking_date") or "" for m in viejo), default="")
            desde = (date.fromisoformat(ult) - timedelta(days=5)).isoformat() if ult and not dias else \
                (date.today() - timedelta(days=dias or 90)).isoformat()
            nuevos, key = [], None
            try:
                for _ in range(40):
                    r = api("GET", f"/accounts/{c['uid']}/transactions", params={"date_from": desde, **({"continuation_key": key} if key else {})})
                    nuevos += r.get("transactions") or []
                    if not (key := r.get("continuation_key")):
                        break
            except Exception as e:
                fallos.append(f"{banco}: {e}"[:300])
                continue
            guardado[c["uid"]] = {"banco": banco, "iban4": c["iban"][-4:], "movs": junta(viejo, nuevos, desde)}
    tmp = MOVS.with_name(f".{MOVS.name}.tmp")
    tmp.write_text(json.dumps(guardado, ensure_ascii=False, indent=1), "utf-8")
    os.chmod(tmp, 0o600)
    tmp.replace(MOVS)
    return fallos


def _concepto(banco, m, sale):
    crudo = " ".join(x for x in (m.get("remittance_information") or []) if x).strip()
    otro = ((m.get("creditor") if sale else m.get("debtor")) or {}).get("name") or ""
    if banco == "santander":
        x = re.match(r"(?:COMPRA|PAGO MOVIL EN) (?:BIZUM )?(.+?)(?:,|\s\d\d/\d\d/\d{4}|$)", crudo)
        if x:
            return x.group(1).strip().title(), crudo
        x = re.match(r"BIZUM (A FAVOR )?DE (.+?) CONCEPTO:? ?(.*)", crudo, re.I)
        if x:
            c = x.group(3).strip()
            return f"Bizum {'a' if x.group(1) else 'de'} {x.group(2).title()}" + (f" ({c})" if c and c.lower() != "sin concepto" else ""), crudo
        return crudo[:60], crudo
    if banco == "tr":
        return ("Tarjeta Trade Republic" if sale else "Trade Republic"), crudo
    return (otro or crudo)[:60].strip(), crudo


def normaliza(guardado=None):
    """Todos los movimientos con forma fija: {id, cuenta, banco, espacio, dia, imp, sale, concepto, crudo, codigo}."""
    out = []
    for uid, x in (guardado if guardado is not None else lee_movs()).items():
        vistos = {}
        for m in x["movs"]:
            if m.get("status") not in (None, "BOOK"):
                continue
            sale = m.get("credit_debit_indicator") == "DBIT"
            imp = round(abs(float((m.get("transaction_amount") or {}).get("amount") or 0)), 2)
            dia = m.get("booking_date") or m.get("value_date")
            if not imp or not dia:
                continue
            c, crudo = _concepto(x["banco"], m, sale)
            ref = m.get("entry_reference") or ""
            if not re.fullmatch(r"[0-9a-f-]{20,}", ref):   # Santander da «día.n», que cambia si entra otro ese día
                ref = crudo
            # N26 repite referencia en un cargo y su devolución, y en las dos cuentas de un traspaso: el id lleva todo
            base = f"{uid}|{ref}|{dia}|{imp}|{sale}"
            vistos[base] = vistos.get(base, 0) + 1
            out.append({"id": "eb-" + hashlib.sha1(f"{base}|{vistos[base]}".encode()).hexdigest()[:16], "cuenta": uid, "banco": x["banco"], "espacio": not x["iban4"],
                        "dia": dia, "imp": imp, "sale": sale, "concepto": c, "crudo": crudo,
                        "codigo": (m.get("bank_transaction_code") or {}).get("code") or ""})
    return sorted(out, key=lambda m: (m["dia"], m["id"]))


def _dias(a, b):
    return abs((date.fromisoformat(a) - date.fromisoformat(b)).days)


# Una compra en TR que invest aún no tiene (04/12): el banco solo da el importe, sin producto. Se compra por importe
# redondo (50 €, 100 €) más 1 € de comisión, o un plan de ahorro sin comisión: si lo que sale de TR es eso, se espera
# ESPERA_COMPRA días a que llegue el CSV a invest antes de tomarlo por un gasto con tarjeta, y se avisa una vez.
ESPERA_COMPRA = 7


def parece_compra(imp):
    """¿Un importe de compra de TR? Múltiplo de 5 (≥ 10 €), tal cual (plan de ahorro) o con 1 € de comisión, ±2 céntimos."""
    return any(x >= 10 and abs(x - round(x / 5) * 5) <= 0.02 for x in (imp, imp - 1))


def clasifica(movs, compras_tr=(), hoy=None):
    """Pone `tipo` a cada movimiento: traspaso (entre tus cuentas, también lo que mandas a Trade Republic), inversion
    (las compras de la cartera de invest en TR), posible_compra (sale de TR un importe de compra que invest aún no
    tiene, los primeros ESPERA_COMPRA días), nomina, gasto o entrada. Lo demás que sale en TR es la tarjeta."""
    hoy = (hoy or date.today()).isoformat()
    for m in movs:
        m["tipo"] = None
        if m["espacio"] and not m["sale"] and SEMANAL.search(m["crudo"]):
            m["tipo"], m["concepto"] = "ingreso", "Espacio compartido (semanal)"
        elif m["espacio"] or INTERNO.search(m["crudo"]) or YO.search(m["crudo"] + " " + m["concepto"]):
            m["tipo"] = "traspaso"
        elif m["banco"] != "tr" and "trade republic" in (m["crudo"] + m["concepto"]).lower():
            m["tipo"] = "traspaso"
        elif m["banco"] == "tr" and not m["sale"]:
            m["tipo"] = "traspaso" if m["imp"] >= 5 else "entrada"   # lo que metes; céntimos: intereses
    # parejas: sale de una cuenta tuya y entra en otra, mismo importe, ±3 días
    for m in movs:
        if not m["sale"] or (m["tipo"] and not m["espacio"]) or m.get("_par"):   # lo que sale del espacio también busca pareja
            continue
        p = next((x for x in movs if not x["sale"] and x["cuenta"] != m["cuenta"] and x["imp"] == m["imp"]
                  and _dias(x["dia"], m["dia"]) <= 3 and x["tipo"] in (None, "traspaso") and not x.get("_par")), None)
        if p:
            m["tipo"] = p["tipo"] = "traspaso"
            p["_par"] = m["_par"] = True
    libres = list(compras_tr)
    for m in movs:
        if m["tipo"]:
            continue
        if m["banco"] == "tr" and m["sale"]:
            o = next((o for o in libres if abs(o[1] - m["imp"]) < 0.05 and _dias(o[0], m["dia"]) <= 3), None)
            if o:
                libres.remove(o)
                m["tipo"] = "inversion"
                continue
            if parece_compra(m["imp"]) and _dias(m["dia"], hoy) <= ESPERA_COMPRA:
                m["tipo"] = "posible_compra"
                continue
        if not m["sale"] and (m["imp"] > 900 or re.search(r"capgemini|n[oó]mina", m["crudo"], re.I)):
            m["tipo"] = "nomina"
        else:
            m["tipo"] = "gasto" if m["sale"] else "entrada"
    # alquiler: lo que entra con «alquiler» se descuenta del cargo más grande de esos días (±10): se apunta tu mitad neta
    for e in movs:
        if e["tipo"] == "entrada" and ALQUILER.search(e["crudo"] + " " + e["concepto"]):
            g = max((m for m in movs if m["tipo"] == "gasto" and m["imp"] > e["imp"] and _dias(m["dia"], e["dia"]) <= 10),
                    key=lambda m: m["imp"], default=None)
            if g:
                g["neto"] = round(g.get("neto", g["imp"]) - e["imp"], 2)
                e["tipo"] = "neteado"
    for m in movs:
        m.pop("_par", None)
    return movs


def compras_tr():
    """[(día, importe con comisión)] de las compras y ventas de tus carteras reales de invest (lo que mueve TR)."""
    try:
        cs = json.loads(INVEST_CARTERAS.read_text("utf-8"))
    except (OSError, ValueError):
        return []
    return [(o["fecha"], o["cantidad"] * o["precio"] + (o.get("comision") or 0)) for c in cs if c.get("autor") == "yago" and c.get("tipo") == "real"
            for o in c.get("ops") or [] if o.get("tipo") == "compra" and o.get("cantidad") and o.get("precio")]


def _gastos(metodo, ruta, cuerpo=None):
    req = urllib.request.Request(GASTOS + ruta, method=metodo, data=json.dumps(cuerpo).encode() if cuerpo is not None else None,
                                 headers={"Authorization": f"Bearer {os.environ['GASTOS_PASS']}", "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read() or b"{}")


def emparejar(movs, apuntados, clave="importe"):
    """Para cada movimiento, lo ya apuntado que es él (mismo importe, a ±MARGEN días, el más cercano) o None."""
    libres, out = list(apuntados), []
    for m in movs:
        cand = [g for g in libres if g["id"] == m["id"]] or \
               [g for g in libres if abs(g[clave] - m["imp"]) < 0.005 and _dias(g["dia"], m["dia"]) <= MARGEN]
        g = min(cand, key=lambda g: _dias(g["dia"], m["dia"]), default=None)
        if g:
            libres.remove(g)
        out.append(g)
    return out, libres


DESDE = "2026-12-02"   # lo de antes lo cuadró Yago a mano el 02/12 (ver docs); de aquí en adelante, solo


def lejos_del_cobro(dia, cobro, margen=5):
    """¿Llega la nómina a más de `margen` días del día de cobro? Entonces no es el sueldo del ciclo (ese ya es
    `ajustes.ingreso` de Gastos) sino una paga extra, y se apunta como ingreso extra (18/12, Yago: «no lee ingresos»: la
    de Navidad de Capgemini llegó el 16/12 y no salía en ningún sitio)."""
    d = date.fromisoformat(dia)

    def cobro_en(k):
        y, mes = d.year + (d.month - 1 + k) // 12, (d.month - 1 + k) % 12 + 1
        return date(y, mes, min(cobro, calendar.monthrange(y, mes)[1]))
    return min(abs((cobro_en(k) - d).days) for k in (-1, 0, 1)) > margen


MESES = re.compile(r"\b(enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|setiembre|octubre|noviembre|diciembre)\b", re.I)
BANCO_DA = re.compile(r"bonificaci[oó]n|intereses|remuneraci[oó]n", re.I)
NO_DICEN = {"bizum", "concepto", "favor", "transferencia", "compra", "pago", "movil", "tarjeta", "para", "sin"}


def _palabras(s):
    return set(re.findall(r"[a-záéíóúñü]{4,}", s.lower())) - NO_DICEN - {x.lower() for x in MESES.findall(s)}


def adivina_entrada(m, ingresos, gastos):
    """Lo que entra y no es nómina ni devolución de tienda (un Bizum, la bonificación del banco). Hasta el 18/12 esperaba
    a que Yago dijera qué era y mientras no contaba (siete Bizums sin apuntar desde el 07/12). Ahora se apunta con la mejor
    suposición, que se cambia en Tom (Gastos → Ingresos):
    1. lo da el banco (bonificación, intereses; en TR, los céntimos): extra;
    2. el concepto nombra un gasto de esos días (que cueste al menos eso, a ±20 días): te devuelven tu parte, contra él;
    3. el concepto es un mes («diciembre»: lo que te da la familia cada mes): extra;
    4. quien te lo manda ya te mandó antes: lo mismo que la última vez;
    5. si no, te devuelven algo (lo normal en un Bizum de un amigo), de la categoría que adivine Gastos."""
    x = re.match(r"Bizum de (.+?)(?: \((.*)\))?$", m["concepto"])
    quien, dice = (x.group(1).lower(), x.group(2) or "") if x else ("", m["concepto"])
    if m["banco"] == "tr" or BANCO_DA.search(m["crudo"]):
        return {"tipo": "extra", "como": "extra", "nombre": "Intereses de Trade Republic" if m["banco"] == "tr" else "Bonificación del banco"}
    pal = _palabras(dice)
    cand = [g for g in gastos if not g.get("viaje") and g["importe"] >= m["imp"] and _dias(g["dia"], m["dia"]) <= 20
            and pal & _palabras(f"{g.get('comercio') or ''} {g.get('nota') or ''}")]
    if cand:
        g = min(cand, key=lambda g: _dias(g["dia"], m["dia"]))
        return {"tipo": "devuelve", "contra": g["id"], "como": f"te devuelven de {g.get('comercio') or g.get('nota') or 'un gasto'}"}
    if MESES.search(dice):
        return {"tipo": "extra", "como": "extra"}
    antes = [i for i in ingresos if quien and (i.get("comercio") or "").lower().startswith(f"bizum de {quien}")]
    if antes:
        t = max(antes, key=lambda i: i["dia"])["tipo"]
        return {"tipo": t, "como": ("extra" if t == "extra" else "te devuelven algo") + ", como la última vez"}
    return {"tipo": "devuelve", "como": "te devuelven algo"}


def a_gastos(desde=DESDE, ver=False):
    """Apunta en Gastos los cargos desde `desde` que aún no están, y lo que entra: devoluciones de tarjeta, pagas extra
    (`lejos_del_cobro`) y lo demás con la mejor suposición (`adivina_entrada`). Un ingreso que ya apuntó una vez no lo
    vuelve a apuntar aunque lo borres (`ingresos_apuntados` en bancos.json). Devuelve lo hecho (lo que entra lleva `como`)
    y las dudas: las compras en TR que invest aún no tiene."""
    movs = [m for m in clasifica(normaliza(), compras_tr()) if m["dia"] >= desde]
    estado = _gastos("GET", "/api/estado")
    cargos = [m for m in movs if m["tipo"] == "gasto"]
    ya, _ = emparejar([{**m, "imp": m.get("neto", m["imp"])} for m in cargos], [g for g in estado["gastos"] if g["dia"] >= (date.fromisoformat(desde) - timedelta(days=MARGEN)).isoformat()])
    hechos, dudas = [], [m for m in movs if m["tipo"] == "posible_compra"]
    ya_ingresos, nuevos = set(lee().get("ingresos_apuntados") or []), []

    def apunta_ingreso(m, cuerpo):
        hechos.append(m)
        nuevos.append(m["id"])
        if not ver:
            _gastos("POST", "/api/ingreso", {"id": m["id"], "importe": m["imp"], "dia": m["dia"], "src": "banco", **cuerpo})
    for m, g in zip(cargos, ya):
        imp = m.get("neto", m["imp"])
        if g and not (g["id"] == m["id"] and abs(g["importe"] - imp) > 0.005):   # ya está (y con su importe)
            continue
        hechos.append(m)
        if not ver:
            _gastos("POST", "/api/gasto", {"id": m["id"], "importe": imp, "comercio": m["concepto"], "dia": m["dia"], "src": "banco",
                                           **({"cat": g["cat"]} if g else {})})
    semanales = [m for m in movs if m["tipo"] == "ingreso"]
    yas, _ = emparejar(semanales, [i for i in estado.get("ingresos") or [] if i["dia"] >= desde])
    for m, i in zip(semanales, yas):
        if not i and m["id"] not in ya_ingresos:
            apunta_ingreso(m, {"tipo": "extra", "comercio": m["concepto"]})
    entradas = [m for m in movs if m["tipo"] == "entrada"]
    yai, _ = emparejar(entradas, [i for i in estado.get("ingresos") or [] if i["dia"] >= desde])
    for m, i in zip(entradas, yai):
        if i or m["id"] in ya_ingresos:
            continue
        if m["codigo"] in ("MCRD", "CCRD") or re.match(r"(?:DEVOLUCION|ABONO)", m["crudo"], re.I):   # devolución de una tienda
            apunta_ingreso(m, {"tipo": "devuelve", "comercio": m["concepto"]})
        else:
            a = adivina_entrada(m, estado.get("ingresos") or [], estado["gastos"])
            m["como"] = a["como"]
            apunta_ingreso(m, {"tipo": a["tipo"], "comercio": a.get("nombre") or m["concepto"], **({"contra": a["contra"]} if a.get("contra") else {})})
    cobro = (estado.get("ajustes") or {}).get("dia_cobro") or 28
    pagas = [m for m in movs if m["tipo"] == "nomina" and lejos_del_cobro(m["dia"], cobro)]
    yap, _ = emparejar(pagas, [i for i in estado.get("ingresos") or [] if i["dia"] >= desde])
    for m, i in zip(pagas, yap):
        if not i and m["id"] not in ya_ingresos:
            m["como"] = "paga extra"
            apunta_ingreso(m, {"tipo": "extra", "comercio": "Paga extra" + (" (Capgemini)" if "capgemini" in m["crudo"].lower() else "")})
    if nuevos and not ver:
        d = lee()
        d["ingresos_apuntados"] = sorted(set(d.get("ingresos_apuntados") or []) | set(nuevos))[-2000:]
        guarda(d)
    return hechos, dudas


# ---------- patrimonio (sin red: lo apuntado) ----------
NOMBRES = {"santander": "Santander", "n26": "N26", "tr": "Trade Republic"}


def resumen(cartera=None, serie_cartera=(), hoy=None):
    """Lo que tienes y dónde: el último saldo de cada cuenta conectada + la cartera de invest (en Trade Republic).
    Un traspaso entre tus cuentas no cambia el total (sale de una y entra en otra): con saldos se cuenta bien solo."""
    hoy = (hoy or date.today()).isoformat()
    d = lee()
    sitios = []
    for banco, s in d["sesiones"].items():
        for c in s["cuentas"]:
            serie = d["saldos"].get(c["uid"]) or []
            ult = serie[-1] if serie else {}
            if not c["iban"] and not c["nombre"] and not ult.get("importe"):
                continue   # un «espacio» de N26 vacío, sin IBAN ni nombre: no dice nada
            sitios.append({"banco": banco, "nombre": NOMBRES.get(banco, banco), "cuenta": c["nombre"] or "Cuenta",
                           "iban4": c["iban"][-4:], "importe": ult.get("importe"), "dia": ult.get("dia"), "tipo": "efectivo"})
    if cartera:
        sitios.append({"banco": "tr", "nombre": "Trade Republic", "cuenta": "Inversiones (cartera de invest)", "iban4": "",
                       "importe": round(cartera, 2), "dia": hoy, "tipo": "inversion"})
    total = round(sum(x["importe"] or 0 for x in sitios), 2)
    por_banco = {}
    for x in sitios:
        por_banco[x["nombre"]] = round(por_banco.get(x["nombre"], 0) + (x["importe"] or 0), 2)
    # serie: cada día con algún saldo, el último conocido de cada cuenta + lo que valía la cartera ese día
    dias = sorted({x["dia"] for v in d["saldos"].values() for x in v})
    cart = {x["dia"]: x["valor"] for x in serie_cartera or []}
    serie, ultimo, ult_cart = [], {}, 0
    cdias = sorted(cart)
    for dia in dias:
        for uid, v in d["saldos"].items():
            for x in v:
                if x["dia"] == dia:
                    ultimo[uid] = x["importe"]
        previos = [k for k in cdias if k <= dia]
        ult_cart = cart[previos[-1]] if previos else 0
        serie.append({"dia": dia, "efectivo": round(sum(ultimo.values()), 2), "total": round(sum(ultimo.values()) + ult_cart, 2)})
    caducan = {b: s["valid_until"] for b, s in d["sesiones"].items() if s.get("valid_until")}
    invertido = round(sum(x["importe"] or 0 for x in sitios if x["tipo"] == "inversion"), 2)
    # 01/12, Yago: «total guión invertido, para poder ver separado cuánto tengo en cash»
    return {"total": total, "invertido": invertido, "efectivo": round(total - invertido, 2), "sitios": sitios, "por_banco": por_banco, "serie": serie[-400:], "caducan": caducan,
            "faltan": [b for b in BANCOS if b not in d["sesiones"]], "nombres": NOMBRES}


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["--bancos"]:
        for x in bancos(a[1] if len(a) > 1 else "ES"):
            print(x.get("name"), "·", x.get("country"), "·", x.get("psu_types"), "·", (x.get("maximum_consent_validity") or 0) // 86400, "días")
    elif a[:1] == ["--empieza"]:
        print(empieza(a[1]))
    elif a[:1] == ["--saldos"]:
        print(actualiza_saldos())
    elif a[:1] == ["--diario"]:   # lo que lanza bancos.timer: saldos, movimientos y lo nuevo a Gastos
        _, f1 = actualiza_saldos()
        f2 = actualiza_movimientos()
        hechos, dudas = a_gastos(ver="--ver" in a)
        # lo que entra, con lo que se ha supuesto (un Bizum: ¿te devuelven algo o te lo regalan?), y las compras en TR
        # que invest aún no tiene, una vez cada una
        d = lee()
        avisados = set(d.get("avisados") or [])
        nuevas = [m for m in dudas + [m for m in hechos if m.get("como")] if m["id"] not in avisados]
        if nuevas and "--ver" not in a:
            import aviso
            entran = [m for m in nuevas if m.get("como")]
            compras = [m for m in nuevas if m["tipo"] == "posible_compra"]
            if entran:
                aviso.avisa("Dinero que entra", "; ".join(f"+{m['imp']:.2f} € {m['concepto']}: {m['como']}".replace(".", ",", 1) for m in entran[:5])
                            + ". Si no es eso, cámbialo en Gastos → Ingresos.", "bancos-entradas", "/gastos.html")
            if compras:
                aviso.avisa("¿Compra en Trade Republic?", "; ".join(f"−{m['imp']:.2f} € el {m['dia'][8:]}/{m['dia'][5:7]}".replace(".", ",", 1) for m in compras[:5])
                            + " no está en invest. En Trade Republic exporta las transacciones y compártelas con Tom.", "bancos-compras", "/inversiones.html")
            d["avisados"] = sorted(avisados | {m["id"] for m in nuevas})[-500:]
            guarda(d)
        print(f"gastos: {len(hechos)} apuntados, {len(dudas)} compras en TR por confirmar; fallos: {f1 + f2}")
        for m in hechos + dudas:
            print(f"  {m['tipo']:8} {m['dia']} {'-' if m['sale'] else '+'}{m['imp']:.2f} {m['concepto']}" + (f" → {m['como']}" if m.get("como") else ""))
    else:
        print(__doc__)
