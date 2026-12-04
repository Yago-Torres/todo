"""¿A qué hora comprar en Trade Republic? (04/12, Yago: «lo de a qué hora comprar también»).

Trade Republic ejecuta en Lang & Schwarz (L&S, de 7:30 a 23:00), que pone su precio aunque la bolsa de verdad esté
cerrada. Cada noche (`hora-tr.timer`, 23:20 de lunes a viernes) se guarda, para unos cuantos valores con ISIN, la curva del
día de L&S (una petición por valor: su gráfica intradía, minuto a minuto) y la del precio justo de Yahoo cada 5
minutos: para las de EE. UU., su precio en Nueva York (con pre y after-market) pasado a euros con EURUSD=X; para los
ETF, su listado de Xetra. Se guarda en `hora-tr/<día>.json` (fuera del repo: son datos).

`analiza()` junta todos los días por tramos de media hora (hora de Madrid):
- **sobre el justo**: precio de L&S ÷ precio justo − 1, donde hay precio justo de ese tramo. Positivo = pagas de más.
- **sobre el cierre**: precio de L&S en ese tramo ÷ el de las 22:00 del mismo día − 1 («si compras a esta hora en vez
  de a las 22:00»). Con muchos días, lo que suba o baje el mercado se compensa y queda lo que se repite cada día.
La curva de L&S es su precio medio (no trae compra y venta): el diferencial que cobra L&S, más ancho fuera de hora,
no se ve aquí; se ve si su precio medio se separa del justo. Con pocos días es ruido: la respuesta dice cuántos hay.

    .venv/bin/python hora_tr.py --recoge      # lo de hoy (lo lanza el timer)
    .venv/bin/python hora_tr.py --ver         # la tabla por tramos
"""
import json
import os
import sys
import time
import urllib.parse
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from statistics import median
from zoneinfo import ZoneInfo

import inversiones

CARPETA = Path(os.getenv("HORA_TR", Path(__file__).with_name("hora-tr")))
MADRID = ZoneInfo("Europe/Madrid")
# valores líquidos de siempre (ISIN, símbolo de referencia en Yahoo, «us» = Nueva York en dólares; «de» = Xetra en euros)
FIJOS = [("US0378331005", "AAPL", "us"), ("US5949181045", "MSFT", "us"), ("US0231351067", "AMZN", "us"), ("US02079K3059", "GOOGL", "us"),
         ("US30303M1027", "META", "us"), ("US88160R1014", "TSLA", "us"), ("US67066G1040", "NVDA", "us"), ("US1255231003", "CI", "us"),
         ("IE00BK5BQT80", "VWCE.DE", "de"), ("IE00B4L5Y983", "EUNL.DE", "de"), ("IE00B5BMR087", "SXR8.DE", "de")]
TRAMO = 30   # minutos


def _hora(dt):
    """'HH:MM' del tramo de 5 minutos (hora de Madrid)."""
    return f"{dt.hour:02d}:{dt.minute - dt.minute % 5:02d}"


def ls_dia(isin, ls_id=None):
    """(id de L&S, {HH:MM: precio}) de hoy cada 5 minutos (el último de cada tramo). L&S da la hora alemana como si
    fuera UTC (Madrid y Berlín tienen la misma hora)."""
    if not ls_id:
        res = inversiones._ls_json(f"https://www.ls-tc.de/_rpc/json/.lstc/instrument/search/main?q={urllib.parse.quote(isin)}&localeId=2")
        res = [x for x in res if x.get("isin") == isin]
        if not res:
            return None, {}
        ls_id = res[0]["instrumentId"]
    j = inversiones._ls_json(f"{inversiones.LS}/chart/dataForInstrument?instrumentId={int(ls_id)}")
    out, dia = {}, None
    for ms, p in (j.get("series", {}).get("intraday") or {}).get("data") or []:
        dt = datetime.fromtimestamp(ms / 1000, timezone.utc).replace(tzinfo=None)
        dia = dt.date()
        out[_hora(dt)] = float(p)
    return ls_id, (out if dia == date.today() else {})


def yahoo_dia(simbolo):
    """{HH:MM (Madrid): cierre de 5 min} de hoy, con pre y after-market."""
    url = f"https://query1.finance.yahoo.com/v8/finance/chart/{urllib.parse.quote(simbolo)}?" + urllib.parse.urlencode(
        {"range": "1d", "interval": "5m", "includePrePost": "true"})
    r = inversiones._yahoo(url)["chart"]["result"][0]
    out = {}
    for t, c in zip(r.get("timestamp") or [], (r["indicators"]["quote"][0].get("close") or [])):
        if c is not None:
            dt = datetime.fromtimestamp(t, timezone.utc).astimezone(MADRID)
            if dt.date() == date.today():
                out[_hora(dt)] = float(c)
    return out


def instrumentos():
    """[(isin, símbolo Yahoo, us|de)]: los fijos y lo que tienes (con ISIN de EE. UU.: su ticker de invest)."""
    out = {i: (i, s, m) for i, s, m in FIJOS}
    try:
        for a in inversiones.lee()["activos"]:
            isin, s = a.get("isin") or "", a.get("invest") or a.get("simbolo") or ""
            if isin.startswith("US") and s and "." not in s and isin not in out:
                out[isin] = (isin, s, "us")
    except Exception:
        pass
    return list(out.values())


def recoge(log=print):
    """Guarda lo de hoy en hora-tr/<hoy>.json: {isin: {s, ls: {HH:MM: €}, justo: {HH:MM: €}}}."""
    hoy = date.today()
    if hoy.weekday() >= 5:
        return None
    CARPETA.mkdir(exist_ok=True)
    previo = {}
    try:
        previo = json.loads((CARPETA / "ids.json").read_text("utf-8"))
    except (OSError, ValueError):
        pass
    eurusd = yahoo_dia("EURUSD=X")
    out, ids = {}, dict(previo)
    for isin, s, mercado in instrumentos():
        try:
            ids[isin], ls = ls_dia(isin, previo.get(isin))
            ref = yahoo_dia(s)
        except Exception as e:
            log(f"{s}: {type(e).__name__}")
            continue
        if mercado == "us":   # dólares → euros con el cambio del mismo tramo (o el último conocido)
            justo, fx = {}, None
            for h in sorted(set(ref) | set(eurusd)):
                fx = eurusd.get(h, fx)
                if h in ref and fx:
                    justo[h] = round(ref[h] / fx, 4)
        else:
            justo = ref
        if ls:
            out[isin] = {"s": s, "ls": ls, "justo": justo}
        time.sleep(0.5)
    tmp = CARPETA / f".{hoy.isoformat()}.tmp"
    tmp.write_text(json.dumps(out, separators=(",", ":")), "utf-8")
    tmp.replace(CARPETA / f"{hoy.isoformat()}.json")
    (CARPETA / "ids.json").write_text(json.dumps(ids), "utf-8")
    log(f"hora-tr {hoy}: {len(out)} valores")
    return out


def _tramo(h):
    m = int(h[:2]) * 60 + int(h[3:])
    m -= m % TRAMO
    return f"{m // 60:02d}:{m % 60:02d}"


def analiza(dias=None):
    """{dias, valores, tramos: [{tramo, sobre_justo (mediana), n_justo, sobre_cierre (mediana), n_cierre}], mejor, peor}."""
    if dias is None:
        dias = {}
        for p in sorted(CARPETA.glob("20*.json"))[-120:]:
            try:
                dias[p.stem] = json.loads(p.read_text("utf-8"))
            except (OSError, ValueError):
                pass
    justo, cierre, valores = {}, {}, set()
    for dia, vals in dias.items():
        for isin, v in vals.items():
            ls, fj = v.get("ls") or {}, v.get("justo") or {}
            if not ls:
                continue
            valores.add(isin)
            c = ls.get("22:00") or ls.get("21:55")
            for h, p in ls.items():
                t = _tramo(h)
                if h in fj and fj[h]:
                    justo.setdefault(t, []).append(p / fj[h] - 1)
                if c:
                    cierre.setdefault(t, []).append(p / c - 1)
    tramos = []
    for t in sorted(set(justo) | set(cierre)):
        if not ("07:30" <= t <= "22:30"):
            continue
        tramos.append({"tramo": t, "sobre_justo": median(justo[t]) if justo.get(t) else None, "n_justo": len(justo.get(t, [])),
                       "sobre_cierre": median(cierre[t]) if cierre.get(t) else None, "n_cierre": len(cierre.get(t, []))})
    con = [x for x in tramos if x["sobre_justo"] is not None and x["n_justo"] >= 20]
    return {"dias": len(dias), "valores": len(valores), "tramos": tramos,
            "mejor": min(con, key=lambda x: x["sobre_justo"])["tramo"] if con else None,
            "peor": max(con, key=lambda x: x["sobre_justo"])["tramo"] if con else None}


if __name__ == "__main__":
    if "--recoge" in sys.argv:
        recoge()
    r = analiza()
    print(f"{r['dias']} días, {r['valores']} valores · mejor tramo {r['mejor']} · peor {r['peor']}")
    for x in r["tramos"]:
        sj = f"{x['sobre_justo'] * 100:+.2f} %" if x["sobre_justo"] is not None else "   —   "
        sc = f"{x['sobre_cierre'] * 100:+.2f} %" if x["sobre_cierre"] is not None else "   —   "
        print(f"  {x['tramo']}  sobre el justo {sj} ({x['n_justo']})  ·  sobre las 22:00 {sc} ({x['n_cierre']})")
