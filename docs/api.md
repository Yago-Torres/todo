# API y páginas de todo

Sacado de CLAUDE.md el 16/11 para no cargarlo en cada sesión.

## Endpoints

```
POST /api/login      {pass}           cookie de sesión
POST /api/logout
GET  /api/state                       estado limpio
PUT  /api/state      estado completo  lo valida clean()
POST /api/entreno    {tipo, km?, min?|seg?, n?, id?, dia?}
POST /api/ladrillo   {sesiones: [{inicio, fin, intentos, apps?: {app: n}}]} (epoch s) → resumen {hoy, semana, veces_hoy, dias30, ultimo}; no duplica por inicio. También va en GET /api/pantalla → ladrillo
POST /api/actividad/fit   el .fit en crudo en el cuerpo → {texto, dia, id, habito, nueva} (fit.py)
GET  /api/actividad/{id}  la actividad con su traza (si vino del reloj)
GET  /api/actividad/{id}/gpx  la ruta en GPX (para importarla en la app del COROS)
GET  /api/rutas?km=       biblioteca de rutas + `sesion` (próxima carrera del plan, km) + `sugeridas` [ids]
PATCH /api/rutas/{id}     {nombre}        ·  GET /api/rutas/{id}/gpx
GET  /api/segmentos       [{id, nombre, m, veces, mejor, intentos}]
POST /api/segmentos       {fit, desde, hasta (m), nombre} → lo busca en todas las carreras
PATCH /api/segmentos/{id} {nombre} | {borrar: true}
GET  /api/actividades?dias=365  todas, la más nueva primero, sin traza; `mapa` si la tiene
POST /api/salud      {sueno?|fases?, pasos?, dia?}  sueño de anoche -> dia (hoy); pasos -> el día de antes
GET  /api/sueno                       30 noches (fases, puntuación, pasos) y los tramos de la última
POST /api/cuerpo     {dia, peso?, pasos?, sueno?}  apuntar o corregir a mano; null o "" lo borra. Devuelve {texto, cuerpo, version}
GET  /api/carrera                     el plan de 5k entero (carrera.informe), calculado al vuelo
GET  /api/bandeja    ?solo=tareas     tareas, leer luego, notas recientes y para revisar (vault)
POST /api/tarea      {t, due?, hora?} añade a Pendientes.md del vault
POST /api/tarea/hecha {id, hecha?}    marca o desmarca; devuelve el id nuevo (cambia con el texto)
POST /api/tarea      ... tags?, historia?, padre?   el board: proyectos, historia, o subtarea bajo `padre`
POST /api/tarea      ... avisar?   «Notificar» (🔔 en la línea; sin día, hoy). También en /api/tarea/edita (sin él, se queda)
POST /api/tarea/estado {id, estado}  nueva|activa|bloqueada|hecha: la mueve de columna; devuelve la tarea
GET  /api/tablero/historial          lo hecho en ciclos de 3 semanas anteriores, por ciclo
POST /api/tarea/orden {ids}       orden a mano (una columna del board o un grupo de la lista): ~/todo/orden.json
GET  /api/calendario?desde&hasta    eventos (agenda.py, con sus repeticiones ya expandidas), tareas del vault con fecha y calendarios
POST /api/evento {t, dia, fin_dia?, inicio?, fin?, cal?, nota?, lugar?, aviso?, repite?, hasta?}   se copia a Google e iCloud
POST /api/evento/edita {id, …}       cambia la serie entera
POST /api/evento/borra {id, dia?}    sin dia, entero; con dia, solo esa repetición. Devuelve {evento} para /api/evento/restaura
GET  /api/notas                      notas rápidas (Notas rápidas.md del vault), las nuevas primero: {id, t, cuando}
POST /api/nota       {t}             apunta una (sale con la hora delante)
POST /api/nota/edita {id, t}         cambia el texto; la hora se queda
POST /api/nota/borra {id}            devuelve {i, linea} para POST /api/nota/restaura (deshacer)
POST /api/nota/tarea {id, due?, hora?, tags?}  la pasa a Pendientes.md: {tarea, nota} (nota = cómo restaurarla)
POST /api/leer       {url, titulo, resumen, puntos, tags, tipo, minutos, enlaces, nota, review}
POST /api/leer       ... reemplaza?   con `reemplaza` (ruta de la nota provisional) la sustituye y la saca de la cola
POST /api/leer/pendiente {url, titulo?, nota?}  desde el iPhone (compartir): nota provisional + cola para el bot
GET  /api/leer/pendiente               la cola (leer_cola.json, junto a data.json) que el bot resume
POST /api/leido      {ruta}           solo dentro de Recursos/Leer luego/
GET  /api/push/clave                  clave pública VAPID
POST /api/push/sub   subscription
POST /api/push/baja  {endpoint}
POST /api/mueve      {a, de?, id?}     el entreno sin hacer de `de` (hoy) a `a`, con su sesión; texto para Siri
GET  /api/toca       ?dia=             qué toca ese día (entreno, lo que falta, lo que vence), en una frase para la voz
GET  /api/presupuesto                  lo que queda del ciclo de gastos, en una frase
GET  /api/rachas                       las rachas de hoy, comodines y vacaciones (ver «Rachas»)
POST /api/descanso   {id?, dia?, quita?}  descanso de un hábito (sin id, "*": todos) ese día (hoy). Idempotente
POST /api/comodin    {dia?, quita?} | {al_mes}  gasta un comodín (409 si no quedan) o cambia cuántos hay al mes
POST /api/vacaciones {desde, hasta, habitos?, motivo?, id?} | {id, quita}  crea/cambia o borra un periodo
GET  /api/semana                       la semana actual y la pasada (lun-dom) + 2-3 frases de resumen (ver «Resumen semanal»)
POST /api/tom        {texto, conv?}    «Dile a Tom»: reenvía al bot por 127.0.0.1:8091 (ver «Tom»)
POST /api/escalada   ?intento&angulo&quien&color&nombre&resultado&nivel, cuerpo = vídeo crudo (≤300 MB; Cloudflare corta a 100)
GET  /api/escalada                    intentos (historial), pendientes (subiendo/analizando/error), colores, quien
POST /api/escalada/{intento}/previa   JSON ≤2 MB de la app (Vision) → ~/escalada/previas/<intento>.json
GET  /api/escalada/{intento}/previa   la vista previa (antes que /api/escalada/{intento}/{que})
```

`/api/entreno` existe porque un atajo de iOS no puede hacer el
leer-modificar-escribir del PUT entero. Hace el trabajo y **devuelve el texto
ya compuesto** para la notificación del móvil. Reconoce el deporte **por
subcadena** (`DEPORTE`), en inglés y español, y **deduce las unidades por
magnitud**: `km` > 500 son metros, `min` > 600 son segundos. Se hizo así porque
Atajos manda lo que le da la gana.

### Inversiones (`inversiones.py`, 17/11)

```
GET  /api/inversiones                 informe entero: perfil, activos, operaciones, posiciones FIFO, total, serie diaria,
                                      históricos (≤1300 cierres por símbolo), proyección, stress, fiscal (impuestos) y fechas de reviews
                                      + invest {ok, id, nombre, operaciones} (de qué cartera real de invest salen; null sin sincronizar)
GET  /api/inversiones/busca?q=        candidatos de Yahoo (solo el bot: fotos de Trade Republic)
GET  /api/inversiones/hora-tr         ¿a qué hora comprar en TR? {dias, valores, tramos: [{tramo, sobre_justo, n_justo, sobre_cierre, n_cierre}], mejor, peor}
POST /api/inversiones/csv             {texto}: el CSV de Trade Republic (desde Tom) a tu cartera real de invest
POST /api/inversiones/activo          {id?, simbolo, nombre, isin, tipo, ter, papel}: crea o cambia y baja sus precios (el bot)
POST /api/inversiones/activo/borra    {id}; 409 si tiene operaciones
POST /api/inversiones/operacion       {id?, activo, tipo, fecha, cantidad, precio, comision, nota}: provisional (el bot); 400 si id «inv-…» (es de invest)
POST /api/inversiones/operacion/borra {id} → la operación borrada (para deshacer se vuelve a mandar); 400 si es de invest
POST /api/inversiones/perfil          campos sueltos del perfil (se mezclan con lo guardado); riesgo {nivel, horizonte, caida,
                                      max_empresa} se guarda en invest. Sincronizada, referencia y horizonte se ignoran
POST /api/inversiones/precios         baja todo ya → {fallos}
GET  /api/inversiones/review/{fecha}  {fecha, texto} en Markdown con bloques ```grafica
POST /api/bancos/conecta              {banco: santander|n26|tr} → {url} del banco para dar o renovar el permiso (Enable Banking)
POST /api/bancos/saldos               baja los saldos ya → {fallos}
GET  /bancos/vuelta?code&state        adonde vuelve el banco: crea la sesión (vale el state; sin login de la app)
```

## Páginas

```
/                  la app de siempre (una pantalla, sin scroll). Enlaces a las otras dos arriba
/pendientes.html   tareas del vault por fecha, leer luego, para revisar y lo último del vault
/calendario.html   mes, semana y agenda: eventos (se copian a Google e iCloud), tareas y recordatorios con fecha
/notas.html        notas rápidas: ideas que no son tareas; «→ Pendiente» la convierte (enlace desde pendientes)
/carrera.html      plan de 5k: estimación, semana, tus carreras (subir .fit), ritmos y tres gráficas (Chart.js 4.4.1)
/actividad.html?id=  una carrera: cifras, ruta, ritmo y pulso, altitud y km a km
/gastos.html       el frontal de gastos.yagotg.dev, servido desde aquí
/inversiones.html  cartera real de invest (inversiones.py): Cartera, Planes, Mercado, Impuestos, Review, Pregunta y Perfil
/gastos-aitana.html  el mismo frontal contra la instancia de Aitana (:8086, datos aparte), con su nombre
```

Mismo login (cookie) para todas; cada una pinta su propia puerta si `/api/...` da 401.

### Gastos dentro de todo (desde el 26/10)

Yago quiere todo en una sola app sin perder las webs propias. `frontal()` lee el `index.html`
**de su carpeta** (`~/gastos/static`), cambia `"/api/` por `"/api/<app>/` (menos
login y logout, que son los de todo) y mete el **mismo menú de arriba a la derecha** que las páginas
de todo (`MENU`; Yago no quiere que al entrar en gastos se pierda): cero copias, y si
cambias su frontal aquí sale igual. `/api/gastos/*` reenvía por 127.0.0.1 con
`GASTOS_PASS` del `.env` de todo. Si la cambias: `~/bin/claves.sh`.
Si la app de detrás dice 401, aquí sale 502 (para que la página no pida la contraseña en bucle).

## Series del hub (`series.py`, 13/12)

- `GET /api/series/catalogo`: los datos que se pueden elegir al crear un widget del hub: `[{id, n, sec, u, agg, tipo, ruta, graficas}]` (uno por hábito además de los fijos).
- `GET /api/series?datos=a,b` (hasta 24): `{desde, hasta, datos: {id: {v, ahora, meta?, partes?, atrasadas?, error?}}}`, `v` con un valor por día del último año (null sin dato). Los hábitos (`habito.*`) traen además `libre`, 1 o 0 por día: no le tocaba (ya hecho en su semana o su mes, fuera del plan, descanso, vacaciones o comodín); sale de `rachas(s, hoy, con_libres=True)`.
- `GET /api/mundo`: el estado de cada isla del archipiélago con los datos de verdad: `{hoy, islas: {pueblo, ruina, arbol, embalse, inversion, pendientes}}` (`series.islas`; 5 min en caché). Las cuentas, en `docs/rediseno.md`.
