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
    return {"sesiones": d.get("sesiones") or {}, "pendientes": d.get("pendientes") or {}, "saldos": d.get("saldos") or {}}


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
    else:
        print(__doc__)
