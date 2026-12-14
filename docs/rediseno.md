# Rediseño de Tom (hub con mundo de vóxeles)

Diseño cerrado el 13/12/2026. El plan completo, con todas las decisiones y las maquetas, está en el documento
«Rediseño de Tom: lo decidido y el plan» (Claude Docs). El código de las maquetas (plantillas, motor
`bloque-vox.js`, zorro y scripts de montaje) está en `~/backups/rediseno-tom-2026-12-13/`; `monta-todo.py`
vuelve a montar todas las páginas.

## Decisiones que tocan este repo

- Un solo mundo para la web y la app: una página three.js (`mundo.html`, fase 2) que la web sirve tal cual y Tom
  mete en un `WKWebView`. El estado le llega en JSON y devuelve los toques.
- three.js r128 en `static/three-0.128.0.min.js` (dependencia aprobada el 13/12).
- Letras del hub: cifras y títulos en Big Shoulders Display 800, texto en Work Sans (OFL). En
  `static/fuentes/` (latin y latin-ext, woff2); sus `@font-face` entran con la pantalla nueva de Hoy (fase 1).
- Hub: rejilla de 4 columnas, espaciado medio (10/14/22), esquinas suaves (16/26), cifras de 52 px; blanco y
  negro con el musgo solo en lo vivo.
- Mundo: paleta «Tierra rica», cielo según la hora real y el zorro como mascota (sustituye a `mascota.js`).

## Fases

0. Preparación: three.js y las letras (hecho el 13/12).
1. El hub: Hoy a tu manera (Yago, 13/12: «tengo que poder crear gráficas nuevas de las secciones, como me apetezca»).
   Rejilla fina de 8 columnas (filas de 40 px): cada widget se arrastra y se ensancha o alarga desde la esquina, de 2×2
   a 8×10, y los demás se apartan (lo que choca baja y todo sube lo que puede). Cada widget es un dato del catálogo
   (`series.py`: hábitos, cada hábito, pasos, sueño, peso, sesiones, km, gasto, gasto por categoría, cartera, tareas,
   próximos eventos), una gráfica (cifra, línea, barras, anillo, calor o lista, según el dato) y un periodo (hoy, 7
   días, 30 días, 1 año; al agrupar, cada dato suma, hace la media o coge el último según su `agg`).
   - Servidor: `GET /api/series/catalogo` y `GET /api/series?datos=a,b` (un valor por día del último año, `ahora`,
     `meta` y `partes` para los repartos). Lo de otras apps va en su propio try: si falla, ese dato sale vacío.
   - Web: `static/hub.html` (aparte de Hoy mientras se prueba; disposición en `localStorage`, «hubWidgets»).
   - Tom: `PantallaHub` tras Configurar → «Hoy nuevo». Cuando se apruebe, sustituye a `hoy.html` y a `PantallaHoy`.
2. El mundo compartido: `static/mundo.html`, GENERADA por `mundo/monta.py` con `mundo/plantilla.html`, el motor
   `mundo/bloque-vox.js` (con el zorro) y `mundo/escena-hoy.js` (la peña con el faro, el árbol y el zorro; luz y cielo
   según la hora real). La web la mete en un iframe (`hub.html`) y Tom en un `WKWebView` (`MundoVista.swift`, copia en
   `ios/Hoy/Mundo/`). Entra `window.mundo.estado({alegre, fallo, pausa, hora})` o `postMessage({mundoEstado})`; sale
   `{listo}` y `{toque}` (canal `mundo` en Tom, `postMessage({mundo})` al padre en la web). El ánimo sale de `habitos.dia`.
3. El archipiélago: `static/archipielago.html`, GENERADA por `mundo/monta-archi.py` desde `mundo/archipielago-base.html`
   (la maqueta aprobada, ya con Tierra rica y aligerada): sin lo de maqueta, a pantalla completa y con la hora real.
   Tocar el escenario del hub la abre encima (web: capa con iframe en `hub.html`; Tom: `ArchipielagoVista.swift`, copia
   en `ios/Hoy/Mundo/`). Tocar una isla la acerca y enseña su tarjeta; tocar la tarjeta o la isla otra vez manda
   `{abrir: ruta}` y se abre su sección. Las islas aún llevan valores de ejemplo (sus datos de verdad, en la fase 4).
4. Las islas con datos reales: `GET /api/mundo` (`series.islas`, 5 min en caché) da el estado de cada isla y el
   archipiélago lo aplica con el `pon` de cada isla (`monta-archi.py`). Las cuentas, sencillas a propósito:
   - Pueblo (Hábitos): los 12 primeros hábitos con su racha y si está hecho hoy; sin racha, la casa se apaga a lo
     largo de una semana desde el último día que lo hiciste.
   - Ruina (Entreno): fuerza = veces que hiciste un hábito de rutina de pesas; carrera = km de toda la actividad;
     escalada = veces de un hábito con «escal» en el nombre; mañana = días seguidos con algún hábito; constancia =
     semanas seguidas con algún entreno. Se marchita a partir de una semana sin entrenar.
   - Árbol (Salud): semanas desde el primer dato; sueño = semanas seguidas con media ≥ 7 h; pasos = ≥ 8.000 de media;
     peso = semanas con alguna pesada; móvil, 0 (aún sin dato). Se marchita sin datos de Salud desde hace 3 días.
   - Embalse (Dinero): meses = ciclos cerrados dentro del presupuesto (desde que hay gastos); el lago, lo que queda del
     ciclo de ahora; pierde piezas con los ciclos pasados seguidos.
   - Distrito (Inversión): meses seguidos con alguna compra; las 6 posiciones más grandes con su peso y rentabilidad;
     el avión se acerca con los meses sin aportar.
   - Puerto (Pendientes): hechas en total, por hacer, en curso, atrasadas, bloqueadas y hechas este ciclo; se apaga
     con los días sin tachar nada.
   - Web (Yago, 13/12: «ves la isla y si le das a una, se pone grande y abajo los datos»): en `hub.html` la portada es
     el archipiélago entero (en vez de la peña). Tocar una isla la acerca y manda `{foco: id}`; debajo salen los datos
     de su sección, montados solos con los widgets del catálogo de esa sección (`widgetsDe`), con «Hoy» para volver a
     tus widgets y «Abrir …» para ir a la sección. Tocarla otra vez abre la sección.
   - Tom: la isla va arriba de cada sección, con el zorro (Yago eligió «Arriba de cada sección»): `static/isla-<id>.html`
     (pueblo, ruina, arbol, embalse, inversion, pendientes), GENERADAS por `mundo/monta-islas.py` desde las maquetas
     aprobadas (`mundo/islas-base/`, que ya traen el zorro): solo la escena, hora real, sin letras de fuera y el puente
     (`window.mundo.estado({isla, pausa})`; avisan `{listo}` y, en `?modo=franja`, `{toque: "isla"}`). En Tom,
     `IslaSeccion.swift`: franja de 240 pt (200 en Pendientes) con cámara más cerca; tocarla la abre a pantalla completa
     con sus zonas. Solo con «Hoy nuevo» encendido.
5. Remate:
   - Icono: Yago eligió «la cara del zorro» (13/12) entre seis opciones hechas con el motor. En Tom es el icono
     alternativo `Icono-zorro` (claro y oscuro, 1024 px), que se pone con «Hoy nuevo» encendido por encima del icono del
     tema (`IconoTema.aplica`). Cuando el hub sea la portada, pasa a `AppIcon` y a la web (`icon.svg`,
     `apple-touch-icon.png`, `favicon.ico`; ojo: la web es la misma para la copia de Aitana).
   - Widget «Tu mundo» (`HoyWidget/MundoWidget.swift`): la foto del escenario que hace Tom al estar listo y al salir del
     hub (`Mundo.foto()`, `Almacen.guardaFotoMundo`).
   - Copia de Aitana (`todo-aitana`, mismo código, su `.env`): `/api/series` y `/api/mundo` salen con sus datos (su
     calendario, vault y gastos; inversiones vacías). Las islas sin ningún dato quedan neutras, no marchitas.
   - **13/12, Yago: «lleva todo a main como la nueva página principal»**. El hub es la portada: en la web, `/` sirve
     `hub.html` (la Hoy de antes en `/hoy.html`, con la contraseña); en Tom, `hubPortada` (registrada a `true` en
     `Almacen.defaults`; Configurar → «Hoy nuevo» la apaga). El icono principal es la cara del zorro (`AppIcon` y la web:
     `apple-touch-icon.png`, `favicon.ico`, `icon.svg`; copias de los de antes en `~/backups/*.antes-zorro`). La mascota
     de antes (fantasma y flor) solo sale ya en la Hoy de antes.
   - 13/12, lo primero que vio Yago en el iPhone:
     - «Quiero que el zorro salga en el archipiélago»: el zorro vive ahora en Hoy, la isla del centro del archipiélago
       (`zorroHoy`, `ZORRO.acompanante`, ánimo por `window.mundo.estado({alegre, fallo})`). En Tom, el escenario del hub
       es el archipiélago (`archipielago.html?modo=escenario`: gira solo, con la cámara más cerca de Hoy, sin tarjetas);
       la peña de `mundo.html` ya no se usa. En la web, la portada también lleva al zorro.
     - Deslizar de lado para pasar de sección no iba en Pendientes. Allí (y en Documentos) las filas se deslizan
       (completar, borrar), así que antes la sección solo pasaba desde un borde de 28 pt. Ahora, fuera de la lista
       (`.conFilasDeslizables()`) se pasa en cualquier sitio, y sobre ella desde un borde de 44 pt. Gastos sale de la
       lista (sus filas no se deslizan). El escenario del hub y las franjas de las islas no reciben toques (eran
       WebViews que se quedaban el gesto); tocarlos abre el archipiélago o la isla a pantalla completa.

## 14/12 — Lo que pidió Yago después de probarlo

Eligió las cuatro ideas y una quinta:
- **El faro te avisa**: `/api/mundo` trae `apunta` (`series.te_necesita`: una racha en juego sin hacer, el presupuesto al
  10 % o menos, tareas atrasadas, una semana sin entrenar, por ese orden) y el haz se para y late sobre esa isla. Ahora
  también de día.
- **El tiempo de verdad**: `/api/mundo` trae `tiempo` (Open-Meteo de `diario.py` → `series.cielo`: sol, nubes, lluvia,
  nieve) y el archipiélago lo pinta (nubes, lluvia; con nieve, todo nevado).
- **Tocar al zorro**: salta y le sale un corazón; dormido, abre un ojo y le sale una exclamación. Quieto, mira hacia la
  cámara. Va en `ZORRO.acompanante` (`toca`, `donde`); el motor sale de `mundo/bloque-vox.js` y `monta-archi.py` y
  `monta-islas.py` meten siempre ese zorro (`zorro_al_dia`).
- **Widget en detalle**: tocar un widget (fuera de edición) abre su gráfica en grande con el periodo a elegir y el
  resumen (total, media, máximo, mínimo), y un botón a su sección. En Tom, `DetalleWidget`; en la web, el diálogo
  `#detalle` (también en los datos de una isla).
- **El archipiélago en grande**: en Tom, tocar el escenario lo agranda en su sitio (70 % de la pantalla), deja de girar
  solo y se puede tocar (`Mundo.grande`, `estado({escenario})`); tocar una isla dos veces abre su sección.

## 14/12 — Widgets a tu manera y «Tu mundo» que gira

- **A tu manera** (Yago: «quiero ver sueño la gráfica que sea así»): cada widget guarda, además de dato, gráfica y
  periodo, `titulo`, `color` (musgo, tinta, teja, cielo, ocre), `suave` (línea, área y puntos en curva), `grosor`
  (barras finas, medias o gruesas), `objetivo` (línea fija, en la unidad del dato; el sueño se escribe en horas) y
  `media` (línea con la media del periodo). Gráficas nuevas: área y puntos, donde el dato admite línea. El creador
  enseña una vista previa con los datos de verdad. Todo opcional: los widgets de antes se leen igual.
- **Los huecos** (captura de Yago): en Tom, una lista con más filas de las que cabían hacía crecer el widget y se
  montaba sobre los de al lado. Ahora solo enseña las que caben y cada widget va recortado a su sitio.
- **Web**: `[hidden]` ganaba al `display` de `.seccion` y `.rejilla`; asomaba la cabecera vacía «Isla / Sección».
- **«Tu mundo» gira**: iOS no deja animar un widget sin parar. Tom hace 8 fotos del archipiélago desde ángulos
  distintos al abrir el hub (`estado({angulo})`, `Almacen.guardaFotoMundo(_:angulo:)`) y el widget pasa a la siguiente
  cada 5 minutos con un fundido: una vuelta cada 40 minutos.
- **Calendario de calor como GitHub** (web, foto de Yago: barras estiradas y sin saber qué día era cada una): SVG con
  casillas cuadradas, una columna por semana y filas de lunes a domingo (L…D a la izquierda, meses arriba), hoy con
  borde y la fecha al pasar el ratón. Verde = hecho; verde claro = no tocaba (`libre` de `/api/series`); gris = sin
  hacer; muy tenue = antes de que existiera el hábito. Leyenda debajo. Tom sigue con su calor de antes.
- **El calendario llena el widget** (Yago: «sale demasiado pequeño»): 7 y 30 días son un calendario de verdad (columnas
  L…D, una fila por semana, con el número del día; sin número si el widget es bajo). Un año, como GitHub. Es una rejilla
  CSS con cada casilla colocada a mano (`grid-area`; colocadas solas se apilaban en la primera columna) y encajada con
  `position: absolute` en `.calor-caja` para que sus filas `1fr` llenen el alto.
- **Menú de secciones en el hub web** (Yago: «la navegación no puede ser solo la isla»): `nav.lado`, a la izquierda y
  fijo desde 1000 px (Hoy, Hábitos, Pendientes, Entreno, Carrera, Salud, Gastos, Inversión, Calendario, Docs y Ajustes
  abajo); en el móvil, una fila de botones que se desliza bajo el saludo.
- **Islas vecinas, la navegación de la web** (Yago la eligió frente a un menú lateral, que duró unas horas):
  `static/vecinas.js`. Arriba de cada sección, su isla (`isla-<id>.html?modo=franja`, con sus datos de `/api/mundo`;
  tocarla la abre a pantalla completa) y, a los lados, la anterior y la siguiente en foto (`static/islas/<id>.webp`,
  las saca `mundo/fotos-islas.sh`; repítelo si cambia una isla). Tocar una vecina, ← → o deslizar sobre la isla viaja;
  con View Transitions la foto se convierte en la isla de la página nueva (mismo `view-transition-name`). Debajo, un
  punto por sección y Calendario, Docs y Ajustes. Orden: Hoy (el archipiélago), Hábitos, Pendientes, Entreno, Salud,
  Gastos, Inversión, en anillo. La cargan calma.js (`vecinas()`) y `hub.html` (con su archipiélago en el centro).
  Dentro de Tom no sale. La barra de abajo de calma se oculta (`html.v-con`).
- **Aparato Tierra** (Yago: «pasa todas las páginas al nuevo formato»): `~/estilo/tierra.css`, el aspecto del hub en
  todas las páginas (paleta, letras, tarjetas lisas, botones en cápsula). Es el aparato de Yago (su `ajustes.json`;
  copia del de antes en `~/backups/ajustes.json.antes-tierra-*`, era Oficina). Aitana sigue con el suyo.
- **Tom, calendario de calor como el de la web** (`CalorHub` en `HubWidgets.swift`; `SerieDato.libre`).
- **Páginas abiertas** (Yago: «la estética de Hoy es mucho mejor… quita el fantasma, que no salgan contenidas»): en el
  aparato Tierra las secciones pierden la caja, los títulos y las cifras van grandes y Hábitos ya no es una pantalla fija
  (detalle en «Aparato Tierra» de `~/estilo/README.md`).

